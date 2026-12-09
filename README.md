# Moonchart

## What is Moonchart?
Moonchart is a Haxelib backend tool designed to manage the chart file formats of various rhythm games at the same time.<br>
It can be used to load, parse and convert between multiple formats efficiently.

## How to use Moonchart
Here's an example in pseudo haxe code of how to convert 2 basic formats between eachother, it works about the same between all formats.
Some may need a metadata file (like the FNF (V-Slice) Format) to work.

```haxe
import moonchart.formats.fnf.legacy.FNFLegacy;
import moonchart.formats.fnf.FNFVSlice;

// Load an FNF (Legacy) chart and set the difficulty level to "hard"
var funkinLegacy = new FNFLegacy().fromFile("path/to/chart.json", null, "hard");

// Convert the FNF (Legacy) chart format to the FNF (V-Slice) format
var funkinVSlice = new FNFVSlice().fromFormat(funkinLegacy);

// Access the converted FNF (V-Slice) format data using the following variables
var vSliceData = funkinVSlice.data; // Contains the chart data
var vSliceMeta = funkinVSlice.meta; // Contains the metadata

// To save the chart in its original file format, use the stringify method to generate the file strings
var vsliceChart = funkinVSlice.stringify();
var chart:String = vsliceChart.data; // String containing the FNF (V-Slice) chart data
var meta:String = vsliceChart.meta;  // String containing the FNF (V-Slice) metadata
```

### Converting from text

`Converter` loads charts straight from their contents, detects the format and converts in one call:

```haxe
import moonchart.backend.Converter;
import moonchart.backend.ChartStats;

// Detect the format from the contents (and the file extension) and convert to V-Slice
var result = Converter.convertContent(content, FNF_VSLICE, null, null, "osu", "hard");
var chart:String = result.data;
var meta:String = result.meta;

// Load a known format and read stats about it
var chart = Converter.load(FNF_LEGACY_PSYCH, content, null, "hard");
trace(ChartStats.summary(ChartStats.analyze(chart)));
```

- `Converter.formats()` lists every format with its name, description and extension.
- `Converter.extensions()` lists the extensions that can be loaded from text.
- `Converter.detect(content, extension)` guesses the format.
- `Converter.load` and `Converter.loadBytes` read a chart from its contents.
- `Converter.convert` changes a loaded chart to another format.
- `Converter.stringify` returns its text.

`ChartStats` gives, for each difficulty:
- notes, holds and lanes
- length
- average and peak notes per second
- scroll speed

It also gives the BPM range and the event count.

### Cleaning charts

`ChartTools` fixes common chart problems while converting:

```haxe
import moonchart.backend.ChartTools;

var result = ChartTools.convert(chart, FNF_VSLICE, {minHoldLength: 20});
trace(ChartTools.summary(result.report));
```

- Stacked notes (same lane, within `stackTolerance` ms, default 1) are merged into one.
- Holds that run into the next note in the same lane are trimmed.
- Holds shorter than `minHoldLength` become taps.
- Notes before the start are removed with `removeNegative`.
- Events are sorted by time.

It also has `shift`, `mirror`, `swapSides`, `filterLanes` and `slice` for working on notes.

More editing tools:

- `quantize(notes, bpmChanges, snap)` snaps notes and hold ends to the nearest 1/snap of a measure, following BPM changes.
- `rate(chart, 1.5)` speeds a chart up or slows it down, including holds, events, BPM and offset.
- `thin(notes, minGap)` and `makeEasier(notes, bpmChanges, level)` make easier difficulties from a harder one.
- `remapKeys(notes, 4, 6)` spreads lanes onto another key count.

`Timing.getTimeAtBeat` turns a beat back into milliseconds.

### Rating difficulty

`ChartRating` estimates how hard each difficulty is:

```haxe
import moonchart.backend.ChartRating;

for (rating in ChartRating.rateChart(chart))
	trace('${rating.diff}: ${rating.rating} ${rating.label}');
```

Each rating has the burst (hardest few seconds), stamina (how long the dense parts last), a technical score, a notes per second graph and counts of jacks, trills, rolls, jumps, hands, quads and holds.

### Validating charts

`ChartValidator` lists problems without changing anything, and `fix` repairs what it can:

```haxe
import moonchart.backend.ChartValidator;

final report = ChartValidator.validate(basic, {keys: 4, songLength: 120000});
if (!ChartValidator.isValid(report))
	Sys.println(ChartValidator.summary(report));
ChartValidator.fix(basic);
```

It checks invalid numbers, negative times and lengths, lanes out of range, stacked notes, notes inside holds, unsorted notes, events and BPM changes, notes past the song end, empty difficulties, missing or invalid BPM and invalid scroll speeds.

### Comparing charts

`ChartDiff` shows what changed between two versions of a chart:

```haxe
import moonchart.backend.ChartDiff;

final result = ChartDiff.compare(oldChart, newChart, 1, 30);
Sys.println(ChartDiff.summary(result));
```

Notes are reported as added, removed, moved (within the move window) or resized. `ChartDiff.apply` replays a note diff onto another list.

### Generating patterns

`ChartPatterns` writes streams, jacks, trills, stairs, jumpstreams, chords and holds between two beats, with a seed so the result is repeatable:

```haxe
import moonchart.backend.ChartPatterns;

final notes = ChartPatterns.generate(STREAM, 16, 32, basic.meta.bpmChanges, {snap: 16, seed: 42});
ChartPatterns.fill(hardNotes, TRILL, 64, 72, basic.meta.bpmChanges, {laneOffset: 4});
final opponent = ChartPatterns.mirrorFrom(hardNotes, 4, 0, 4, 0, true);
```

### Merging charts

`ChartMerge` combines notes or whole charts, replaces a time range with notes from another chart and splits notes at a time:

```haxe
import moonchart.backend.ChartMerge;

final report = ChartMerge.mergeCharts(mainChart, extraChart, PREFER_BASE);
final patched = ChartMerge.spliceRange(oldNotes, newNotes, 30000, 45000);
```

## Available formats
| Format               | File Extension       |
|----------------------|----------------------|
| [FNF (Legacy)](https://github.com/FunkinCrew/Funkin/tree/v0.2.7.1)    | json |
| [FNF (Psych Engine)](https://github.com/ShadowMario/FNF-PsychEngine)  | json |
| [FNF (Troll Engine)](https://github.com/riconuts/FNF-Troll-Engine)    | json |
| [FNF (FPS +)](https://github.com/ThatRozebudDude/FPS-Plus-Public)     | json |
| [FNF (Kade Engine)](https://github.com/Kade-github/Kade-Engine)       | json |
| [FNF (Codename)](https://github.com/FNF-CNE-Devs/CodenameEngine)      | json |
| [FNF (Ludum Dare)](https://github.com/FunkinCrew/Funkin/tree/1.0.0)   | json / png |
| [FNF (V-Slice)](https://github.com/FunkinCrew/Funkin)                 | json |
| [Guitar Hero](https://clonehero.net/)                                 | chart |
| [Osu! Mania](https://osu.ppy.sh/)                                     | osu |
| [Quaver](https://quavergame.com/)                                     | qua |
| [StepMania](https://www.stepmania.com/)                               | sm |
| [StepManiaShark](https://www.stepmania.com/)                          | ssc |
| [Midi](https://youtu.be/2SNTJurmfD0)                                  | mid |

## Encountered a problem?
If you discover a bug or run into any other issue while using the library, please don't hesitate to open a [GitHub issue](https://github.com/MaybeMaru/moonchart/issues).<br>
You can also reach out to me directly via Discord at ``maybemaru``.
