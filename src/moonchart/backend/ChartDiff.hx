package moonchart.backend;

import moonchart.formats.BasicFormat;

typedef NoteChange =
{
	before:BasicNote,
	after:BasicNote
}

typedef NoteDiff =
{
	added:Array<BasicNote>,
	removed:Array<BasicNote>,
	moved:Array<NoteChange>,
	resized:Array<NoteChange>,
	unchanged:Int
}

typedef ChartDiffResult =
{
	diffs:Map<String, NoteDiff>,
	addedDiffs:Array<String>,
	removedDiffs:Array<String>,
	bpmChanged:Bool,
	offsetChanged:Bool,
	scrollSpeedsChanged:Array<String>,
	eventsAdded:Int,
	eventsRemoved:Int
}

class ChartDiff
{
	public static function compareNotes(before:Array<BasicNote>, after:Array<BasicNote>, tolerance:Float = 1.0, moveWindow:Float = 0.0):NoteDiff
	{
		final result:NoteDiff = {added: [], removed: [], moved: [], resized: [], unchanged: 0};
		final remaining = sortedCopy(after);
		final used:Array<Bool> = [for (_ in remaining) false];
		final unmatched:Array<BasicNote> = [];

		for (note in sortedCopy(before))
		{
			final index = findMatch(remaining, used, note, tolerance);
			if (index < 0)
			{
				unmatched.push(note);
				continue;
			}
			used[index] = true;
			final other = remaining[index];
			if (Math.abs(other.length - note.length) > tolerance)
				result.resized.push({before: note, after: other});
			else
				result.unchanged++;
		}

		for (note in unmatched)
		{
			var index = -1;
			if (moveWindow > 0)
				index = findMatch(remaining, used, note, moveWindow);
			if (index >= 0)
			{
				used[index] = true;
				result.moved.push({before: note, after: remaining[index]});
			}
			else
				result.removed.push(note);
		}

		for (i in 0...remaining.length)
			if (!used[i])
				result.added.push(remaining[i]);

		return result;
	}

	public static function compare(before:BasicChart, after:BasicChart, tolerance:Float = 1.0, moveWindow:Float = 0.0):ChartDiffResult
	{
		final result:ChartDiffResult = {
			diffs: new Map(),
			addedDiffs: [],
			removedDiffs: [],
			bpmChanged: false,
			offsetChanged: false,
			scrollSpeedsChanged: [],
			eventsAdded: 0,
			eventsRemoved: 0
		};

		final beforeDiffs = before.data.diffs;
		final afterDiffs = after.data.diffs;
		for (diff => notes in beforeDiffs)
		{
			final other = afterDiffs.get(diff);
			if (other == null)
				result.removedDiffs.push(diff);
			else
				result.diffs.set(diff, compareNotes(notes, other, tolerance, moveWindow));
		}
		for (diff in afterDiffs.keys())
			if (!beforeDiffs.exists(diff))
				result.addedDiffs.push(diff);

		result.bpmChanged = !sameBPM(before.meta.bpmChanges, after.meta.bpmChanges, tolerance);
		result.offsetChanged = Math.abs((before.meta.offset ?? 0) - (after.meta.offset ?? 0)) > 0.0001;

		if (before.meta.scrollSpeeds != null && after.meta.scrollSpeeds != null)
			for (diff => speed in before.meta.scrollSpeeds)
			{
				final other = after.meta.scrollSpeeds.get(diff);
				if (other != null && Math.abs(other - speed) > 0.0001)
					result.scrollSpeedsChanged.push(diff);
			}

		final beforeEvents = before.data.events ?? [];
		final afterEvents = after.data.events ?? [];
		final keys:Map<String, Int> = new Map();
		for (event in beforeEvents)
		{
			final key = eventKey(event);
			keys.set(key, (keys.get(key) ?? 0) + 1);
		}
		for (event in afterEvents)
		{
			final key = eventKey(event);
			final count = keys.get(key) ?? 0;
			if (count > 0)
				keys.set(key, count - 1);
			else
				result.eventsAdded++;
		}
		for (count in keys)
			result.eventsRemoved += count;

		return result;
	}

	public static function isEmpty(diff:NoteDiff):Bool
	{
		return diff.added.length == 0 && diff.removed.length == 0 && diff.moved.length == 0 && diff.resized.length == 0;
	}

	public static function apply(notes:Array<BasicNote>, diff:NoteDiff, tolerance:Float = 1.0):Array<BasicNote>
	{
		final result = notes.copy();
		for (note in diff.removed)
			removeMatch(result, note, tolerance);
		for (change in diff.moved)
		{
			removeMatch(result, change.before, tolerance);
			result.push(copyNote(change.after));
		}
		for (change in diff.resized)
		{
			removeMatch(result, change.before, tolerance);
			result.push(copyNote(change.after));
		}
		for (note in diff.added)
			result.push(copyNote(note));
		result.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : a.lane - b.lane));
		return result;
	}

	public static function summary(result:ChartDiffResult):String
	{
		final lines:Array<String> = [];
		final names = [for (diff in result.diffs.keys()) diff];
		names.sort((a, b) -> a < b ? -1 : 1);
		for (name in names)
		{
			final d = result.diffs.get(name);
			lines.push('$name: +${d.added.length} -${d.removed.length} moved ${d.moved.length} resized ${d.resized.length} same ${d.unchanged}');
		}
		if (result.addedDiffs.length > 0)
			lines.push("new difficulties: " + result.addedDiffs.join(", "));
		if (result.removedDiffs.length > 0)
			lines.push("removed difficulties: " + result.removedDiffs.join(", "));
		if (result.bpmChanged)
			lines.push("BPM changes differ");
		if (result.offsetChanged)
			lines.push("offset differs");
		if (result.scrollSpeedsChanged.length > 0)
			lines.push("scroll speed changed: " + result.scrollSpeedsChanged.join(", "));
		if (result.eventsAdded > 0 || result.eventsRemoved > 0)
			lines.push('events: +${result.eventsAdded} -${result.eventsRemoved}');
		return lines.length == 0 ? "Charts are identical" : lines.join("\n");
	}

	static function sortedCopy(notes:Array<BasicNote>):Array<BasicNote>
	{
		final copy = notes.copy();
		copy.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : a.lane - b.lane));
		return copy;
	}

	static function findMatch(notes:Array<BasicNote>, used:Array<Bool>, note:BasicNote, window:Float):Int
	{
		var low = 0;
		var high = notes.length;
		final start = note.time - window;
		while (low < high)
		{
			final mid = (low + high) >> 1;
			if (notes[mid].time < start)
				low = mid + 1;
			else
				high = mid;
		}
		var best = -1;
		var bestDistance = Math.POSITIVE_INFINITY;
		var i = low;
		while (i < notes.length && notes[i].time <= note.time + window)
		{
			if (!used[i] && notes[i].lane == note.lane)
			{
				final distance = Math.abs(notes[i].time - note.time);
				if (distance < bestDistance)
				{
					bestDistance = distance;
					best = i;
				}
			}
			i++;
		}
		return best;
	}

	static function removeMatch(notes:Array<BasicNote>, note:BasicNote, tolerance:Float):Void
	{
		for (i in 0...notes.length)
		{
			final other = notes[i];
			if (other.lane == note.lane && Math.abs(other.time - note.time) <= tolerance)
			{
				notes.splice(i, 1);
				return;
			}
		}
	}

	static function copyNote(note:BasicNote):BasicNote
	{
		return {time: note.time, lane: note.lane, length: note.length, type: note.type};
	}

	static function sameBPM(a:Array<BasicBPMChange>, b:Array<BasicBPMChange>, tolerance:Float):Bool
	{
		if (a == null || b == null)
			return a == b;
		if (a.length != b.length)
			return false;
		for (i in 0...a.length)
			if (Math.abs(a[i].time - b[i].time) > tolerance || Math.abs(a[i].bpm - b[i].bpm) > 0.0001)
				return false;
		return true;
	}

	static function eventKey(event:BasicEvent):String
	{
		return Math.round(event.time) + "|" + event.name + "|" + haxe.Json.stringify(event.data);
	}
}
