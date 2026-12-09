package moonchart.backend;

import moonchart.formats.BasicFormat;

enum abstract MergeMode(String) from String to String
{
	var KEEP_BOTH = "keep_both";
	var PREFER_BASE = "prefer_base";
	var PREFER_OTHER = "prefer_other";
}

typedef MergeReport =
{
	added:Int,
	replaced:Int,
	skipped:Int
}

class ChartMerge
{
	public static function mergeNotes(base:Array<BasicNote>, other:Array<BasicNote>, mode:MergeMode = PREFER_BASE, tolerance:Float = 1.0,
			?report:MergeReport):Array<BasicNote>
	{
		if (report == null)
			report = {added: 0, replaced: 0, skipped: 0};
		final result:Array<BasicNote> = [for (note in base) copy(note)];
		result.sort(compare);
		for (note in other)
		{
			final index:Int = find(result, note, tolerance);
			if (index < 0 || mode == KEEP_BOTH)
			{
				insert(result, copy(note));
				report.added++;
			}
			else if (mode == PREFER_OTHER)
			{
				result[index] = copy(note);
				report.replaced++;
			}
			else
				report.skipped++;
		}
		return result;
	}

	public static function spliceRange(base:Array<BasicNote>, other:Array<BasicNote>, from:Float, to:Float, ?lanes:Array<Int>):Array<BasicNote>
	{
		inline function inRange(note:BasicNote):Bool
			return note.time >= from && note.time < to && (lanes == null || lanes.indexOf(note.lane) >= 0);

		final result:Array<BasicNote> = [for (note in base) if (!inRange(note)) copy(note)];
		for (note in other)
			if (inRange(note))
				result.push(copy(note));
		result.sort(compare);
		return result;
	}

	public static function mergeCharts(base:BasicChart, other:BasicChart, mode:MergeMode = PREFER_BASE, tolerance:Float = 1.0):MergeReport
	{
		final report:MergeReport = {added: 0, replaced: 0, skipped: 0};
		for (diff => notes in other.data.diffs)
		{
			final existing = base.data.diffs.get(diff);
			if (existing == null)
			{
				base.data.diffs.set(diff, [for (note in notes) copy(note)]);
				report.added += notes.length;
			}
			else
				base.data.diffs.set(diff, mergeNotes(existing, notes, mode, tolerance, report));
		}
		final events = base.data.events ?? [];
		final keys:Map<String, Bool> = [for (event in events) key(event) => true];
		for (event in other.data.events ?? [])
		{
			if (keys.exists(key(event)))
				continue;
			events.push({time: event.time, name: event.name, data: event.data});
			keys.set(key(event), true);
		}
		events.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));
		base.data.events = events;
		if (other.meta.scrollSpeeds != null)
		{
			if (base.meta.scrollSpeeds == null)
				base.meta.scrollSpeeds = new Map();
			for (diff => speed in other.meta.scrollSpeeds)
				if (!base.meta.scrollSpeeds.exists(diff) || mode == PREFER_OTHER)
					base.meta.scrollSpeeds.set(diff, speed);
		}
		return report;
	}

	public static function splitAt(notes:Array<BasicNote>, time:Float, cutHolds:Bool = true):{before:Array<BasicNote>, after:Array<BasicNote>}
	{
		final before:Array<BasicNote> = [];
		final after:Array<BasicNote> = [];
		for (note in notes)
		{
			if (note.time < time)
			{
				final piece = copy(note);
				if (cutHolds && piece.time + piece.length > time)
					piece.length = Math.max(0, time - piece.time);
				before.push(piece);
			}
			else
				after.push(copy(note));
		}
		return {before: before, after: after};
	}

	static function find(sorted:Array<BasicNote>, note:BasicNote, tolerance:Float):Int
	{
		var low:Int = 0;
		var high:Int = sorted.length;
		while (low < high)
		{
			final mid:Int = (low + high) >> 1;
			if (sorted[mid].time < note.time - tolerance)
				low = mid + 1;
			else
				high = mid;
		}
		var i:Int = low;
		while (i < sorted.length && sorted[i].time <= note.time + tolerance)
		{
			if (sorted[i].lane == note.lane)
				return i;
			i++;
		}
		return -1;
	}

	static function insert(sorted:Array<BasicNote>, note:BasicNote):Void
	{
		var low:Int = 0;
		var high:Int = sorted.length;
		while (low < high)
		{
			final mid:Int = (low + high) >> 1;
			if (compare(sorted[mid], note) <= 0)
				low = mid + 1;
			else
				high = mid;
		}
		sorted.insert(low, note);
	}

	static function compare(a:BasicNote, b:BasicNote):Int
	{
		return a.time < b.time ? -1 : (a.time > b.time ? 1 : a.lane - b.lane);
	}

	static function copy(note:BasicNote):BasicNote
	{
		return {time: note.time, lane: note.lane, length: note.length, type: note.type};
	}

	static function key(event:BasicEvent):String
	{
		return Math.round(event.time) + "|" + event.name + "|" + haxe.Json.stringify(event.data);
	}
}
