package moonchart.backend;

import moonchart.formats.BasicFormat;

enum abstract PatternKind(String) from String to String
{
	var STREAM = "stream";
	var JACK = "jack";
	var TRILL = "trill";
	var STAIRS = "stairs";
	var JUMPSTREAM = "jumpstream";
	var CHORDS = "chords";
	var HOLDS = "holds";
}

typedef PatternOptions =
{
	?keys:Int,
	?laneOffset:Int,
	?snap:Int,
	?seed:Int,
	?holdBeats:Float,
	?type:String
}

class ChartPatterns
{
	public static function generate(kind:PatternKind, startBeat:Float, endBeat:Float, bpmChanges:Array<BasicBPMChange>, ?options:PatternOptions):Array<BasicNote>
	{
		final keys:Int = options?.keys ?? 4;
		final offset:Int = options?.laneOffset ?? 0;
		final snap:Int = options?.snap ?? 16;
		final type:String = options?.type ?? "";
		final step:Float = 4 / snap;
		final changes = Timing.sortBPMChanges(bpmChanges.copy());
		final random = new SeededRandom(options?.seed ?? 1);
		final notes:Array<BasicNote> = [];
		var index:Int = 0;
		var last:Int = -1;
		var beat:Float = startBeat;

		inline function push(at:Float, lane:Int, length:Float = 0)
			notes.push({time: Timing.getTimeAtBeat(at, changes), lane: offset + lane, length: length, type: type});

		while (beat < endBeat - 0.0001)
		{
			switch (kind)
			{
				case JACK:
					if (index % 4 == 0)
						last = random.lane(keys, last);
					push(beat, last);
				case TRILL:
					if (last < 0)
						last = random.lane(keys, -1);
					final other:Int = (last + 1 + Std.int(keys / 2) - 1) % keys == last ? (last + 1) % keys : (last + Std.int(Math.max(1, keys / 2))) % keys;
					push(beat, index % 2 == 0 ? last : other);
				case STAIRS:
					final cycle:Int = keys * 2 - 2;
					final position:Int = cycle <= 0 ? 0 : index % cycle;
					push(beat, position < keys ? position : cycle - position);
				case JUMPSTREAM:
					final lane:Int = random.lane(keys, last);
					push(beat, lane);
					if (index % 2 == 0)
						push(beat, random.lane(keys, lane));
					last = lane;
				case CHORDS:
					if (index % 2 == 0)
					{
						final count:Int = Std.int(Math.min(keys, 2 + random.int(2)));
						for (lane in random.pick(keys, count))
							push(beat, lane);
					}
				case HOLDS:
					final hold:Float = options?.holdBeats ?? 1;
					final lane:Int = random.lane(keys, last);
					push(beat, lane, Timing.getTimeAtBeat(Math.min(endBeat, beat + hold), changes) - Timing.getTimeAtBeat(beat, changes));
					last = lane;
					beat += Math.max(step, hold) - step;
				default:
					final lane:Int = random.lane(keys, last);
					push(beat, lane);
					last = lane;
			}
			index++;
			beat += step;
		}
		return notes;
	}

	public static function fill(notes:Array<BasicNote>, kind:PatternKind, startBeat:Float, endBeat:Float, bpmChanges:Array<BasicBPMChange>,
			?options:PatternOptions):Int
	{
		final keys:Int = options?.keys ?? 4;
		final offset:Int = options?.laneOffset ?? 0;
		final changes = Timing.sortBPMChanges(bpmChanges.copy());
		final from:Float = Timing.getTimeAtBeat(startBeat, changes);
		final to:Float = Timing.getTimeAtBeat(endBeat, changes);
		var removed:Int = 0;
		var i:Int = notes.length;
		while (i-- > 0)
		{
			final note = notes[i];
			if (note.time >= from && note.time < to && note.lane >= offset && note.lane < offset + keys)
			{
				notes.splice(i, 1);
				removed++;
			}
		}
		final generated = generate(kind, startBeat, endBeat, changes, options);
		for (note in generated)
			notes.push(note);
		notes.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : a.lane - b.lane));
		return generated.length;
	}

	public static function mirrorFrom(source:Array<BasicNote>, fromOffset:Int, toOffset:Int, keys:Int = 4, delay:Float = 0, mirror:Bool = false):Array<BasicNote>
	{
		final result:Array<BasicNote> = [];
		for (note in source)
		{
			if (note.lane < fromOffset || note.lane >= fromOffset + keys)
				continue;
			var lane:Int = note.lane - fromOffset;
			if (mirror)
				lane = keys - 1 - lane;
			result.push({time: note.time + delay, lane: toOffset + lane, length: note.length, type: note.type});
		}
		return result;
	}
}

private class SeededRandom
{
	var state:Int;

	public function new(seed:Int)
	{
		state = seed == 0 ? 0x2545F491 : seed;
	}

	public function next():Int
	{
		state ^= state << 13;
		state ^= state >>> 17;
		state ^= state << 5;
		return state & 0x7FFFFFFF;
	}

	public inline function int(max:Int):Int
	{
		return max <= 0 ? 0 : next() % max;
	}

	public function lane(keys:Int, avoid:Int):Int
	{
		if (keys <= 1)
			return 0;
		var lane:Int = int(keys - 1);
		if (avoid >= 0 && lane >= avoid)
			lane++;
		return lane;
	}

	public function pick(keys:Int, count:Int):Array<Int>
	{
		final lanes:Array<Int> = [for (i in 0...keys) i];
		var i:Int = keys;
		while (i > 1)
		{
			i--;
			final j:Int = int(i + 1);
			final tmp = lanes[i];
			lanes[i] = lanes[j];
			lanes[j] = tmp;
		}
		return lanes.slice(0, count);
	}
}
