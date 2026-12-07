package moonchart.backend;

import moonchart.formats.BasicFormat;

typedef PatternCounts =
{
	jacks:Int,
	trills:Int,
	rolls:Int,
	jumps:Int,
	hands:Int,
	quads:Int,
	holds:Int
}

typedef DiffRating =
{
	diff:String,
	rating:Float,
	label:String,
	stamina:Float,
	burst:Float,
	technical:Float,
	density:Array<Float>,
	patterns:PatternCounts
}

class ChartRating
{
	public static var bucketMs:Float = 1000;

	public static var chordTolerance:Float = 4;

	public static final LABELS:Array<{max:Float, name:String}> = [
		{max: 2, name: 'Beginner'},
		{max: 4, name: 'Easy'},
		{max: 6, name: 'Normal'},
		{max: 8.5, name: 'Hard'},
		{max: 11, name: 'Insane'},
		{max: 14, name: 'Expert'},
		{max: Math.POSITIVE_INFINITY, name: 'Extreme'}
	];

	public static function rateChart(chart:DynamicFormat, keys:Int = 4, playerOnly:Bool = true):Array<DiffRating>
	{
		return rateBasic(chart.toBasicFormat(), keys, playerOnly);
	}

	public static function rateBasic(chart:BasicChart, keys:Int = 4, playerOnly:Bool = true):Array<DiffRating>
	{
		final result:Array<DiffRating> = [];
		for (diff => notes in chart.data.diffs)
		{
			final lanes = playerOnly && keys > 0 ? notes.filter(note -> note.lane < keys) : notes;
			result.push(rate(diff, lanes, keys));
		}
		result.sort((a, b) -> a.rating < b.rating ? -1 : (a.rating > b.rating ? 1 : 0));
		return result;
	}

	public static function rate(diff:String, notes:Array<BasicNote>, keys:Int = 4):DiffRating
	{
		final sorted = notes.copy();
		sorted.sort((a, b) -> a.time == b.time ? a.lane - b.lane : (a.time < b.time ? -1 : 1));
		final rows = toRows(sorted);
		final graph = density(sorted, bucketMs);
		final patterns = countPatterns(rows, keys);

		final burst = peakAverage(graph, 4);
		final stamina = sustained(graph);
		final technical = technicality(rows, keys);
		final raw = burst * 0.55 + stamina * 0.3 + technical * 0.15 * Math.max(1, burst / 4);
		final rating = Math.round(curve(raw) * 100) / 100;

		return {
			diff: diff,
			rating: rating,
			label: label(rating),
			stamina: round(stamina),
			burst: round(burst),
			technical: round(technical),
			density: graph,
			patterns: patterns
		};
	}

	public static function label(rating:Float):String
	{
		for (entry in LABELS)
			if (rating < entry.max)
				return entry.name;
		return LABELS[LABELS.length - 1].name;
	}

	public static function density(notes:Array<BasicNote>, ?bucket:Float):Array<Float>
	{
		final size:Float = bucket ?? bucketMs;
		if (notes.length == 0 || size <= 0)
			return [];
		var first:Float = Math.POSITIVE_INFINITY;
		var last:Float = Math.NEGATIVE_INFINITY;
		for (note in notes)
		{
			if (note.time < first)
				first = note.time;
			if (note.time > last)
				last = note.time;
		}
		final count:Int = Std.int((last - first) / size) + 1;
		final graph:Array<Float> = [for (_ in 0...count) 0.0];
		for (note in notes)
			graph[Std.int((note.time - first) / size)] += 1000 / size;
		return graph;
	}

	public static function toRows(sorted:Array<BasicNote>):Array<Array<BasicNote>>
	{
		final rows:Array<Array<BasicNote>> = [];
		for (note in sorted)
		{
			final row = rows.length > 0 ? rows[rows.length - 1] : null;
			if (row != null && Math.abs(row[0].time - note.time) <= chordTolerance)
			{
				var duplicate = false;
				for (other in row)
					if (other.lane == note.lane)
						duplicate = true;
				if (!duplicate)
					row.push(note);
			}
			else
				rows.push([note]);
		}
		return rows;
	}

	public static function countPatterns(rows:Array<Array<BasicNote>>, keys:Int = 4):PatternCounts
	{
		final counts:PatternCounts = {
			jacks: 0,
			trills: 0,
			rolls: 0,
			jumps: 0,
			hands: 0,
			quads: 0,
			holds: 0
		};
		for (i in 0...rows.length)
		{
			final row = rows[i];
			for (note in row)
				if (note.length > 0)
					counts.holds++;
			switch (row.length)
			{
				case 1:
				case 2:
					counts.jumps++;
				case 3:
					counts.hands++;
				default:
					counts.quads++;
			}
			if (i == 0)
				continue;
			final previous = rows[i - 1];
			if (row[0].time - previous[0].time > 400)
				continue;
			if (sharesLane(row, previous))
				counts.jacks++;
			if (row.length == 1 && previous.length == 1 && i >= 2)
			{
				final before = rows[i - 2];
				if (before.length == 1 && before[0].lane == row[0].lane && previous[0].lane != row[0].lane)
					counts.trills++;
				else if (before.length == 1 && i >= 3)
				{
					final a = rows[i - 3];
					if (a.length == 1)
					{
						final lanes = [a[0].lane, before[0].lane, previous[0].lane, row[0].lane];
						if (monotonic(lanes))
							counts.rolls++;
					}
				}
			}
		}
		return counts;
	}

	static function sharesLane(a:Array<BasicNote>, b:Array<BasicNote>):Bool
	{
		for (x in a)
			for (y in b)
				if (x.lane == y.lane)
					return true;
		return false;
	}

	static function monotonic(lanes:Array<Int>):Bool
	{
		var up = true;
		var down = true;
		for (i in 1...lanes.length)
		{
			if (lanes[i] != lanes[i - 1] + 1)
				up = false;
			if (lanes[i] != lanes[i - 1] - 1)
				down = false;
		}
		return up || down;
	}

	static function peakAverage(graph:Array<Float>, window:Int):Float
	{
		if (graph.length == 0)
			return 0;
		final size:Int = Std.int(Math.min(window, graph.length));
		var sum:Float = 0;
		for (i in 0...size)
			sum += graph[i];
		var best:Float = sum;
		for (i in size...graph.length)
		{
			sum += graph[i] - graph[i - size];
			if (sum > best)
				best = sum;
		}
		return best / size;
	}

	static function sustained(graph:Array<Float>):Float
	{
		if (graph.length == 0)
			return 0;
		final active = graph.filter(value -> value > 0);
		if (active.length == 0)
			return 0;
		active.sort((a, b) -> a < b ? 1 : (a > b ? -1 : 0));
		final take:Int = Std.int(Math.max(1, active.length * 0.6));
		var sum:Float = 0;
		for (i in 0...take)
			sum += active[i];
		final average = sum / take;
		final lengthFactor = Math.min(1.25, 0.6 + Math.sqrt(active.length / 120) * 0.65);
		return average * lengthFactor;
	}

	static function technicality(rows:Array<Array<BasicNote>>, keys:Int):Float
	{
		if (rows.length < 2)
			return 0;
		var score:Float = 0;
		for (i in 1...rows.length)
		{
			final gap:Float = Math.max(20, rows[i][0].time - rows[i - 1][0].time);
			final speed:Float = 1000 / gap;
			var weight:Float = 1;
			if (sharesLane(rows[i], rows[i - 1]))
				weight += 0.6;
			weight += (rows[i].length - 1) * 0.35;
			final keySpan:Float = keys > 1 ? Math.abs(rows[i][0].lane % keys - rows[i - 1][0].lane % keys) / (keys - 1) : 0;
			weight += keySpan * 0.2;
			score += Math.min(speed, 24) * weight;
		}
		return score / (rows.length - 1);
	}

	static function curve(raw:Float):Float
	{
		if (raw <= 0)
			return 0;
		return raw < 10 ? raw * 0.85 : 8.5 + Math.pow(raw - 10, 0.85) * 0.75;
	}

	public static function summary(ratings:Array<DiffRating>):String
	{
		return [for (r in ratings) '${r.diff}: ${r.rating} ${r.label} (burst ${r.burst}, stamina ${r.stamina}, jacks ${r.patterns.jacks}, jumps ${r.patterns.jumps})'].join(' | ');
	}

	static inline function round(value:Float):Float
	{
		return Math.round(value * 100) / 100;
	}
}
