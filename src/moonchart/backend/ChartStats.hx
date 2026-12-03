package moonchart.backend;

import moonchart.formats.BasicFormat;

typedef DiffStats =
{
	diff:String,
	notes:Int,
	holds:Int,
	lanes:Int,
	duration:Float,
	nps:Float,
	peakNps:Float,
	scrollSpeed:Null<Float>
}

typedef ChartStatsData =
{
	title:String,
	bpmMin:Float,
	bpmMax:Float,
	bpmChanges:Int,
	events:Int,
	offset:Float,
	diffs:Array<DiffStats>
}

class ChartStats
{
	public static function analyze(chart:DynamicFormat):ChartStatsData
	{
		return analyzeBasic(chart.toBasicFormat());
	}

	public static function analyzeBasic(chart:BasicChart):ChartStatsData
	{
		var bpmMin:Float = Math.POSITIVE_INFINITY;
		var bpmMax:Float = 0;
		for (change in chart.meta.bpmChanges)
		{
			if (change.bpm < bpmMin)
				bpmMin = change.bpm;
			if (change.bpm > bpmMax)
				bpmMax = change.bpm;
		}
		if (bpmMax <= 0)
			bpmMin = bpmMax = 0;

		final diffs:Array<DiffStats> = [];
		for (diff => notes in chart.data.diffs)
			diffs.push(diffStats(diff, notes, chart.meta.scrollSpeeds.get(diff)));
		diffs.sort((a, b) -> a.notes - b.notes);

		return {
			title: chart.meta.title,
			bpmMin: bpmMin,
			bpmMax: bpmMax,
			bpmChanges: chart.meta.bpmChanges.length,
			events: chart.data.events != null ? chart.data.events.length : 0,
			offset: chart.meta.offset,
			diffs: diffs
		};
	}

	public static function diffStats(diff:String, notes:Array<BasicNote>, ?scrollSpeed:Float):DiffStats
	{
		final sorted = notes.copy();
		sorted.sort((a, b) -> a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));

		var holds = 0;
		var maxLane = -1;
		var end:Float = 0;
		for (note in sorted)
		{
			if (note.length > 0)
				holds++;
			if (note.lane > maxLane)
				maxLane = note.lane;
			final noteEnd = note.time + Math.max(0, note.length);
			if (noteEnd > end)
				end = noteEnd;
		}

		var peak = 0;
		var start = 0;
		for (i in 0...sorted.length)
		{
			while (sorted[i].time - sorted[start].time > 1000)
				start++;
			final count = i - start + 1;
			if (count > peak)
				peak = count;
		}

		final first:Float = sorted.length > 0 ? sorted[0].time : 0;
		final duration = Math.max(0, end - first);

		return {
			diff: diff,
			notes: sorted.length,
			holds: holds,
			lanes: maxLane + 1,
			duration: duration,
			nps: duration > 0 ? sorted.length / (duration / 1000) : 0,
			peakNps: peak,
			scrollSpeed: scrollSpeed
		};
	}

	public static function summary(stats:ChartStatsData):String
	{
		final bpm = stats.bpmMin == stats.bpmMax ? '${round(stats.bpmMin)}' : '${round(stats.bpmMin)}-${round(stats.bpmMax)}';
		final parts = [for (d in stats.diffs) '${d.diff}: ${d.notes} notes, ${round(d.nps)} nps (peak ${d.peakNps})'];
		return '${stats.title} | BPM $bpm | ' + parts.join(" | ");
	}

	static inline function round(value:Float):Float
	{
		return Math.round(value * 100) / 100;
	}
}
