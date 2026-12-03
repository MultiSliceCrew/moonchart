package moonchart.backend;

import haxe.io.Bytes;
import moonchart.backend.FormatData.Format;
import moonchart.backend.Util;
import moonchart.formats.BasicFormat;
import moonchart.formats.GuitarHero;
import moonchart.formats.Midi;
import moonchart.formats.OsuMania;
import moonchart.formats.Quaver;
import moonchart.formats.StepMania;
import moonchart.formats.StepManiaShark;

using StringTools;

typedef ConvertedChart =
{
	format:Format,
	data:String,
	?meta:String
}

typedef FormatInfo =
{
	format:Format,
	name:String,
	description:String,
	extension:String,
	hasMeta:Bool
}

class Converter
{
	public static function formats():Array<FormatInfo>
	{
		return [for (format in FormatDetector.getList()) info(format)];
	}

	public static function info(format:Format):FormatInfo
	{
		final data = FormatDetector.getFormatData(format);
		return {
			format: format,
			name: data.name,
			description: data.description,
			extension: extensionOf(data.extension),
			hasMeta: data.hasMetaFile == TRUE
		};
	}

	public static function extensions():Array<String>
	{
		final result:Array<String> = [];
		for (format in FormatDetector.getList())
		{
			if (!canLoadFromContent(format))
				continue;
			final ext = extensionOf(FormatDetector.getFormatData(format).extension);
			if (ext.length > 0 && !result.contains(ext))
				result.push(ext);
		}
		result.sort((a, b) -> Util.sortString(a, b));
		return result;
	}

	public static function canLoadFromContent(format:Format):Bool
	{
		return format != FNF_LUDUM_DARE;
	}

	public static function detect(content:String, ?extension:String, ?exclude:Array<Format>):Null<Format>
	{
		var candidates:Array<Format> = extension != null ? FormatDetector.getExtensionList(extensionOf(extension)) : FormatDetector.getList();
		if (exclude != null)
			candidates = candidates.filter(f -> !exclude.contains(f));
		candidates = candidates.filter(canLoadFromContent);

		if (candidates.length == 0)
			return null;

		if (candidates.length == 1)
			return candidates[0];

		try
		{
			return FormatDetector.findFromContents([content], {possibleFormats: candidates});
		}
		catch (e:Dynamic) {}

		return candidates[0];
	}

	public static function load(format:Format, content:String, ?meta:String, ?diff:FormatDifficulty):DynamicFormat
	{
		final instance:DynamicFormat = FormatDetector.createFormatInstance(format);

		if (instance is OsuMania)
			return (cast instance : OsuMania).fromOsu(content, diff);
		if (instance is StepManiaShark)
			return (cast instance : StepManiaShark).fromStepManiaShark(content, diff);
		if (instance is StepMania)
			return (cast instance : StepMania).fromStepMania(content, diff);
		if (instance is Quaver)
			return (cast instance : Quaver).fromQuaver(content, diff);
		if (instance is GuitarHero)
			return (cast instance : GuitarHero).fromGuitarHero(content, diff);
		if (instance is Midi)
			return (cast instance : Midi).fromBytes(Bytes.ofString(content));
		if (instance is BasicJsonFormat)
			return (cast instance : BasicJsonFormat<Dynamic, Dynamic>).fromJson(content, meta, diff);

		throw 'The format "$format" can not be loaded from text';
	}

	public static function loadBytes(format:Format, bytes:Bytes, ?meta:String, ?diff:FormatDifficulty):DynamicFormat
	{
		if (format == MIDI)
			return (cast FormatDetector.createFormatInstance(format) : Midi).fromBytes(bytes);
		return load(format, bytes.toString(), meta, diff);
	}

	public static function loadAuto(content:String, ?meta:String, ?extension:String, ?diff:FormatDifficulty):DynamicFormat
	{
		final format = detect(content, extension);
		if (format == null)
			throw 'No chart format matches the extension "$extension"';
		return load(format, content, meta, diff);
	}

	public static function convert(input:DynamicFormat, to:Format, ?diffs:FormatDifficulty):DynamicFormat
	{
		return FormatDetector.createFormatInstance(to).fromFormat(input, diffs);
	}

	public static function stringify(chart:DynamicFormat):ConvertedChart
	{
		final output = chart.stringify();
		final metas:Null<Array<String>> = output.meta != null ? output.meta.resolve() : null;
		return {
			format: FormatDetector.getInstanceFormat(chart),
			data: output.data,
			meta: metas != null && metas.length > 0 ? metas[0] : null
		};
	}

	public static function convertContent(content:String, to:Format, ?from:Format, ?meta:String, ?extension:String, ?diffs:FormatDifficulty):ConvertedChart
	{
		final source:DynamicFormat = from != null ? load(from, content, meta, diffs) : loadAuto(content, meta, extension, diffs);
		return stringify(convert(source, to, diffs));
	}

	static function extensionOf(value:String):String
	{
		var ext = value == null ? "" : value.trim().toLowerCase();
		final dot = ext.lastIndexOf(".");
		if (dot != -1)
			ext = ext.substr(dot + 1);
		return ext;
	}
}
