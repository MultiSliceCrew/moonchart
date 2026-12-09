package moonchart.backend;

import moonchart.backend.ChartTools.CleanupOptions;
import moonchart.backend.ChartTools.CleanupReport;
import moonchart.formats.BasicFormat;

enum abstract IssueSeverity(Int) from Int to Int
{
	var INFO = 0;
	var WARNING = 1;
	var ERROR = 2;
}

enum abstract IssueType(String) from String to String
{
	var INVALID_NUMBER = "invalid_number";
	var NEGATIVE_TIME = "negative_time";
	var NEGATIVE_LENGTH = "negative_length";
	var LANE_OUT_OF_RANGE = "lane_out_of_range";
	var STACKED = "stacked";
	var HOLD_OVERLAP = "hold_overlap";
	var UNSORTED_NOTES = "unsorted_notes";
	var UNSORTED_EVENTS = "unsorted_events";
	var PAST_END = "past_end";
	var EMPTY_DIFF = "empty_diff";
	var NO_BPM = "no_bpm";
	var INVALID_BPM = "invalid_bpm";
	var UNSORTED_BPM = "unsorted_bpm";
	var INVALID_SCROLL_SPEED = "invalid_scroll_speed";
}

typedef ChartIssue =
{
	type:IssueType,
	severity:IssueSeverity,
	?diff:String,
	?time:Float,
	?lane:Int,
	message:String
}

typedef ValidationOptions =
{
	?keys:Int,
	?sides:Int,
	?songLength:Float,
	?stackTolerance:Float,
	?maxIssuesPerType:Int
}

typedef ValidationReport =
{
	issues:Array<ChartIssue>,
	errors:Int,
	warnings:Int,
	infos:Int,
	counts:Map<String, Int>
}

class ChartValidator
{
	public static function validate(chart:BasicChart, ?options:ValidationOptions):ValidationReport
	{
		final report:ValidationReport = {issues: [], errors: 0, warnings: 0, infos: 0, counts: new Map()};
		final maxPerType:Int = options?.maxIssuesPerType ?? 50;

		validateMeta(chart.meta, report, maxPerType);

		if (chart.data.diffs != null)
			for (diff => notes in chart.data.diffs)
				validateNotes(diff, notes, report, options, maxPerType);

		final events = chart.data.events;
		if (events != null)
			for (i in 1...events.length)
				if (events[i].time < events[i - 1].time)
				{
					add(report, {type: UNSORTED_EVENTS, severity: INFO, time: events[i].time, message: "Events are not sorted by time"}, maxPerType);
					break;
				}

		return report;
	}

	public static function validateNotes(diff:String, notes:Array<BasicNote>, report:ValidationReport, ?options:ValidationOptions, maxPerType:Int = 50):Void
	{
		final keys:Int = options?.keys ?? 4;
		final sides:Int = options?.sides ?? 2;
		final tolerance:Float = options?.stackTolerance ?? 1.0;
		final songLength:Null<Float> = options?.songLength;
		final totalLanes:Int = keys * sides;

		if (notes == null || notes.length == 0)
		{
			add(report, {type: EMPTY_DIFF, severity: WARNING, diff: diff, message: 'Difficulty "$diff" has no notes'}, maxPerType);
			return;
		}

		var lastTime:Float = Math.NEGATIVE_INFINITY;
		var unsorted:Bool = false;
		for (note in notes)
		{
			if (!Math.isFinite(note.time) || !Math.isFinite(note.length))
			{
				add(report, {type: INVALID_NUMBER, severity: ERROR, diff: diff, lane: note.lane, message: "Note has an invalid time or length"}, maxPerType);
				continue;
			}
			if (note.time < 0)
				add(report, {type: NEGATIVE_TIME, severity: WARNING, diff: diff, time: note.time, lane: note.lane, message: 'Note at ${fmt(note.time)}ms is before the song starts'}, maxPerType);
			if (note.length < 0)
				add(report, {type: NEGATIVE_LENGTH, severity: WARNING, diff: diff, time: note.time, lane: note.lane, message: 'Hold at ${fmt(note.time)}ms has a negative length'}, maxPerType);
			if (note.lane < 0 || (totalLanes > 0 && note.lane >= totalLanes))
				add(report, {type: LANE_OUT_OF_RANGE, severity: ERROR, diff: diff, time: note.time, lane: note.lane, message: 'Note at ${fmt(note.time)}ms uses lane ${note.lane} (expected 0-${totalLanes - 1})'}, maxPerType);
			if (songLength != null && note.time + Math.max(0, note.length) > songLength)
				add(report, {type: PAST_END, severity: WARNING, diff: diff, time: note.time, lane: note.lane, message: 'Note at ${fmt(note.time)}ms ends after the song'}, maxPerType);
			if (note.time < lastTime)
				unsorted = true;
			lastTime = note.time;
		}

		if (unsorted)
			add(report, {type: UNSORTED_NOTES, severity: INFO, diff: diff, message: 'Notes in "$diff" are not sorted by time'}, maxPerType);

		final sorted = notes.filter(n -> Math.isFinite(n.time) && Math.isFinite(n.length));
		sorted.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : a.lane - b.lane));

		final lastInLane:Map<Int, BasicNote> = new Map();
		for (note in sorted)
		{
			final previous = lastInLane.get(note.lane);
			if (previous != null)
			{
				if (Math.abs(note.time - previous.time) <= tolerance)
					add(report, {type: STACKED, severity: WARNING, diff: diff, time: note.time, lane: note.lane, message: 'Stacked notes at ${fmt(note.time)}ms on lane ${note.lane}'}, maxPerType);
				else if (previous.length > 0 && note.time < previous.time + previous.length)
					add(report, {type: HOLD_OVERLAP, severity: WARNING, diff: diff, time: note.time, lane: note.lane, message: 'Note at ${fmt(note.time)}ms is inside the hold starting at ${fmt(previous.time)}ms'}, maxPerType);
			}
			lastInLane.set(note.lane, note);
		}
	}

	static function validateMeta(meta:BasicMetaData, report:ValidationReport, maxPerType:Int):Void
	{
		if (meta == null)
			return;

		final changes = meta.bpmChanges;
		if (changes == null || changes.length == 0)
			add(report, {type: NO_BPM, severity: ERROR, message: "Chart has no BPM"}, maxPerType);
		else
		{
			for (i in 0...changes.length)
			{
				final change = changes[i];
				if (!Math.isFinite(change.bpm) || change.bpm <= 0)
					add(report, {type: INVALID_BPM, severity: ERROR, time: change.time, message: 'Invalid BPM ${change.bpm} at ${fmt(change.time)}ms'}, maxPerType);
				if (i > 0 && change.time < changes[i - 1].time)
					add(report, {type: UNSORTED_BPM, severity: WARNING, time: change.time, message: 'BPM change at ${fmt(change.time)}ms is out of order'}, maxPerType);
			}
		}

		if (meta.scrollSpeeds != null)
			for (diff => speed in meta.scrollSpeeds)
				if (!Math.isFinite(speed) || speed <= 0)
					add(report, {type: INVALID_SCROLL_SPEED, severity: WARNING, diff: diff, message: 'Invalid scroll speed $speed for "$diff"'}, maxPerType);
	}

	public static function fix(chart:BasicChart, ?options:CleanupOptions):CleanupReport
	{
		if (chart.meta != null && chart.meta.bpmChanges != null)
		{
			chart.meta.bpmChanges = chart.meta.bpmChanges.filter(c -> Math.isFinite(c.bpm) && c.bpm > 0);
			chart.meta.bpmChanges.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));
		}
		if (chart.data.diffs != null)
			for (diff => notes in chart.data.diffs)
			{
				final valid = notes.filter(n -> Math.isFinite(n.time) && Math.isFinite(n.length));
				for (note in valid)
					if (note.length < 0)
						note.length = 0;
				chart.data.diffs.set(diff, valid);
			}
		return ChartTools.cleanup(chart, options);
	}

	public static inline function isValid(report:ValidationReport):Bool
	{
		return report.errors == 0;
	}

	public static function summary(report:ValidationReport):String
	{
		if (report.issues.length == 0)
			return "No issues found";
		final lines:Array<String> = ['${report.errors} errors, ${report.warnings} warnings, ${report.infos} notes'];
		final types = [for (type in report.counts.keys()) type];
		types.sort((a, b) -> a < b ? -1 : 1);
		for (type in types)
			lines.push('  $type: ${report.counts.get(type)}');
		return lines.join("\n");
	}

	static function add(report:ValidationReport, issue:ChartIssue, maxPerType:Int):Void
	{
		final count:Int = (report.counts.get(issue.type) ?? 0) + 1;
		report.counts.set(issue.type, count);
		switch (issue.severity)
		{
			case ERROR:
				report.errors++;
			case WARNING:
				report.warnings++;
			default:
				report.infos++;
		}
		if (maxPerType <= 0 || count <= maxPerType)
			report.issues.push(issue);
	}

	static inline function fmt(value:Float):String
	{
		return Std.string(Math.round(value * 100) / 100);
	}
}
