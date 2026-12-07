package moonchart.backend;

import moonchart.backend.FormatData.Format;
import moonchart.formats.BasicFormat;

typedef CleanupOptions =
{
	?stackTolerance:Float,
	?minHoldLength:Float,
	?trimOverlappingHolds:Bool,
	?removeNegative:Bool,
	?sortEvents:Bool
}

typedef CleanupReport =
{
	stacked:Int,
	negative:Int,
	shortHolds:Int,
	trimmedHolds:Int,
	unsortedEvents:Bool
}

class ChartTools
{
	public static function emptyReport():CleanupReport
	{
		return {
			stacked: 0,
			negative: 0,
			shortHolds: 0,
			trimmedHolds: 0,
			unsortedEvents: false
		};
	}

	public static function cleanup(chart:BasicChart, ?options:CleanupOptions):CleanupReport
	{
		final report = emptyReport();
		for (diff => notes in chart.data.diffs)
			chart.data.diffs.set(diff, cleanupNotes(notes, options, report));

		if (chart.data.events != null && (options?.sortEvents ?? true))
		{
			final events = chart.data.events;
			for (i in 1...events.length)
			{
				if (events[i].time < events[i - 1].time)
				{
					report.unsortedEvents = true;
					break;
				}
			}
			if (report.unsortedEvents)
				events.sort((a, b) -> compare(a.time, b.time));
		}
		return report;
	}

	public static function cleanupNotes(notes:Array<BasicNote>, ?options:CleanupOptions, ?report:CleanupReport):Array<BasicNote>
	{
		final tolerance:Float = options?.stackTolerance ?? 1;
		final minHold:Float = options?.minHoldLength ?? 0;
		final trim:Bool = options?.trimOverlappingHolds ?? true;
		final removeNegative:Bool = options?.removeNegative ?? false;
		if (report == null)
			report = emptyReport();

		final sorted = notes.copy();
		sorted.sort((a, b) -> a.time == b.time ? a.lane - b.lane : compare(a.time, b.time));

		final result:Array<BasicNote> = [];
		final lastByLane:Map<Int, BasicNote> = [];
		for (note in sorted)
		{
			if (removeNegative && note.time < 0)
			{
				report.negative++;
				continue;
			}

			final previous:Null<BasicNote> = lastByLane.get(note.lane);
			if (previous != null && Math.abs(note.time - previous.time) <= tolerance)
			{
				report.stacked++;
				if (note.length > previous.length)
					previous.length = note.length;
				continue;
			}

			if (note.length > 0 && note.length < minHold)
			{
				note.length = 0;
				report.shortHolds++;
			}

			if (trim && previous != null && previous.length > 0 && previous.time + previous.length >= note.time)
			{
				previous.length = Math.max(0, note.time - previous.time - tolerance);
				report.trimmedHolds++;
			}

			lastByLane.set(note.lane, note);
			result.push(note);
		}
		return result;
	}

	public static function shift(chart:BasicChart, milliseconds:Float, shiftEvents:Bool = true):Void
	{
		for (notes in chart.data.diffs)
			for (note in notes)
				note.time += milliseconds;
		if (shiftEvents && chart.data.events != null)
			for (event in chart.data.events)
				event.time += milliseconds;
	}

	public static function mirror(notes:Array<BasicNote>, keys:Int = 4):Void
	{
		if (keys <= 0)
			return;
		for (note in notes)
		{
			final side:Int = Std.int(note.lane / keys);
			final lane:Int = note.lane % keys;
			note.lane = side * keys + (keys - 1 - lane);
		}
	}

	public static function swapSides(notes:Array<BasicNote>, keys:Int = 4):Void
	{
		if (keys <= 0)
			return;
		for (note in notes)
		{
			final side:Int = Std.int(note.lane / keys);
			if (side == 0)
				note.lane += keys;
			else if (side == 1)
				note.lane -= keys;
		}
	}

	public static function filterLanes(notes:Array<BasicNote>, keep:Int->Bool):Array<BasicNote>
	{
		return notes.filter(note -> keep(note.lane));
	}

	public static function slice(notes:Array<BasicNote>, from:Float, to:Float):Array<BasicNote>
	{
		return notes.filter(note -> note.time >= from && note.time < to);
	}

	public static function quantize(notes:Array<BasicNote>, bpmChanges:Array<BasicBPMChange>, snap:Int = 16, tolerance:Float = 0):Int
	{
		if (bpmChanges.length == 0 || snap <= 0)
			return 0;
		final changes = Timing.sortBPMChanges(bpmChanges.copy());
		final step:Float = 4 / snap;
		var moved:Int = 0;
		for (note in notes)
		{
			final beat:Float = Timing.getBeatAtTime(note.time, changes);
			final snapped:Float = Math.round(beat / step) * step;
			final time:Float = Timing.getTimeAtBeat(snapped, changes);
			if (Math.abs(time - note.time) < 0.001 || (tolerance > 0 && Math.abs(time - note.time) > tolerance))
				continue;
			if (note.length > 0)
			{
				final endBeat:Float = Timing.getBeatAtTime(note.time + note.length, changes);
				final endTime:Float = Timing.getTimeAtBeat(Math.round(endBeat / step) * step, changes);
				note.length = Math.max(0, endTime - time);
			}
			note.time = time;
			moved++;
		}
		return moved;
	}

	public static function rate(chart:BasicChart, rate:Float):Void
	{
		if (rate <= 0 || rate == 1)
			return;
		for (notes in chart.data.diffs)
		{
			for (note in notes)
			{
				note.time /= rate;
				note.length /= rate;
			}
		}
		if (chart.data.events != null)
			for (event in chart.data.events)
				event.time /= rate;
		for (change in chart.meta.bpmChanges)
		{
			change.time /= rate;
			change.bpm *= rate;
		}
		chart.meta.offset /= rate;
	}

	public static function thin(notes:Array<BasicNote>, minGap:Float, maxChord:Int = 2, keys:Int = 4):Array<BasicNote>
	{
		final sorted = notes.copy();
		sorted.sort((a, b) -> a.time == b.time ? a.lane - b.lane : compare(a.time, b.time));
		final result:Array<BasicNote> = [];
		final lastBySide:Map<Int, Float> = [];
		var rowTime:Float = Math.NEGATIVE_INFINITY;
		var rowSide:Int = -1;
		var rowCount:Int = 0;
		for (note in sorted)
		{
			final side:Int = keys > 0 ? Std.int(note.lane / keys) : 0;
			if (Math.abs(note.time - rowTime) <= 1 && side == rowSide)
			{
				if (rowCount >= maxChord)
					continue;
				rowCount++;
				result.push(note);
				continue;
			}
			final last:Null<Float> = lastBySide.get(side);
			if (last != null && note.time - last < minGap)
				continue;
			lastBySide.set(side, note.time);
			rowTime = note.time;
			rowSide = side;
			rowCount = 1;
			result.push(note);
		}
		return result;
	}

	public static function makeEasier(notes:Array<BasicNote>, bpmChanges:Array<BasicBPMChange>, level:Int = 1, keys:Int = 4):Array<BasicNote>
	{
		final bpm:Float = bpmChanges.length > 0 ? bpmChanges[0].bpm : 120;
		final beat:Float = Timing.crochet(bpm);
		final gap:Float = switch (level)
		{
			case 0: beat * 0.24;
			case 1: beat * 0.49;
			case 2: beat * 0.99;
			default: beat * 1.99;
		};
		final chord:Int = level >= 2 ? 1 : 2;
		final copies = [for (note in notes) copyNote(note)];
		final result = thin(copies, gap, chord, keys);
		if (level >= 2)
		{
			for (note in result)
				if (note.length > 0 && note.length < beat)
					note.length = 0;
		}
		return result;
	}

	public static function remapKeys(notes:Array<BasicNote>, from:Int, to:Int):Void
	{
		if (from <= 0 || to <= 0 || from == to)
			return;
		for (note in notes)
		{
			final side:Int = Std.int(note.lane / from);
			final lane:Int = note.lane % from;
			final mapped:Int = from == 1 ? Std.int(to / 2) : Math.round(lane * (to - 1) / (from - 1));
			note.lane = side * to + mapped;
		}
	}

	public static function convert(input:DynamicFormat, to:Format, ?options:CleanupOptions, ?diffs:FormatDifficulty):{chart:DynamicFormat, report:CleanupReport}
	{
		final basic:BasicChart = input.toBasicFormat();
		final copy:BasicChart = {
			data: {
				diffs: [for (diff => notes in basic.data.diffs) diff => [for (note in notes) copyNote(note)]],
				events: basic.data.events != null ? basic.data.events.copy() : []
			},
			meta: {
				title: basic.meta.title,
				bpmChanges: Timing.cleanBPMChanges(basic.meta.bpmChanges),
				scrollSpeeds: basic.meta.scrollSpeeds,
				offset: basic.meta.offset,
				extraData: basic.meta.extraData,
				inputFormats: [FormatDetector.getInstanceFormat(input)],
				inputInstances: [input]
			}
		};
		final report = cleanup(copy, options);
		final output:DynamicFormat = FormatDetector.createFormatInstance(to);
		output.fromBasicFormat(copy, diffs);
		return {chart: output, report: report};
	}

	public static function summary(report:CleanupReport):String
	{
		final parts:Array<String> = [];
		if (report.stacked > 0)
			parts.push('${report.stacked} stacked notes removed');
		if (report.trimmedHolds > 0)
			parts.push('${report.trimmedHolds} overlapping holds trimmed');
		if (report.shortHolds > 0)
			parts.push('${report.shortHolds} tiny holds turned into taps');
		if (report.negative > 0)
			parts.push('${report.negative} notes before the song start removed');
		if (report.unsortedEvents)
			parts.push('events sorted');
		return parts.length == 0 ? 'Chart is clean' : parts.join(', ');
	}

	static function copyNote(note:BasicNote):BasicNote
	{
		return {
			time: note.time,
			lane: note.lane,
			length: note.length,
			type: note.type
		};
	}

	static inline function compare(a:Float, b:Float):Int
	{
		return a < b ? -1 : (a > b ? 1 : 0);
	}
}
