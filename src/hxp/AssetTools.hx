package hxp;

import haxe.io.Bytes;
import sys.FileSystem;
import sys.io.File;

/**
	Checks, optimizes and packs a game's assets during the build.

	```haxe
	var report = AssetTools.check("assets", {maxTextureSize: 4096});
	report.print();
	if (report.errors.length > 0) Sys.exit(1);

	AssetTools.optimizeImages("export/android/bin/assets");
	AssetTools.writeManifest("assets", "export/manifest.json");
	```
**/
class AssetTools
{
	/**
		Looks for problems in an assets folder: broken JSON, empty files, names that break on Android
		or Linux, files that differ only by letter case, textures that are too big, and duplicates.
	**/
	public static function check(directory:String, ?options:AssetCheckOptions):AssetReport
	{
		var report = new AssetReport(directory);
		if (!FileSystem.exists(directory))
		{
			report.errors.push('Assets folder not found: $directory');
			return report;
		}

		var maxTexture = options != null && options.maxTextureSize != null ? options.maxTextureSize : 4096;
		var checkPowerOfTwo = options != null && options.powerOfTwo == true;
		var findDuplicates = options == null || options.duplicates != false;
		var ignore = options != null && options.ignore != null ? options.ignore : [];
		var largeAudio = options != null && options.largeAudioBytes != null ? options.largeAudioBytes : 8 * 1024 * 1024;

		var lowerNames = new Map<String, String>();
		var hashes = new Map<String, String>();
		var sizes = new Map<String, Array<String>>();

		for (relative in System.listFiles(directory, true, null, true))
		{
			var file = StringTools.replace(relative, "\\", "/");
			if (ignore.length > 0 && Glob.matchAny(ignore, file)) continue;

			var path = Path.combine(directory, file);
			var size:Float = FileSystem.stat(path).size;
			var ext = Path.extension(file).toLowerCase();

			report.files++;
			report.totalBytes += size;
			report.bytesByType.set(ext, (report.bytesByType.exists(ext) ? report.bytesByType.get(ext) : 0) + size);
			report.largest.push({file: file, bytes: size});

			if (size == 0) report.warnings.push('$file is empty');

			if (~/[^A-Za-z0-9_\-.\/ ()']/.match(file)) report.warnings.push('$file has characters that can break on some systems');
			if (file.indexOf("  ") >= 0 || ~/ \.|\. /.match(file)) report.warnings.push('$file has odd spaces in its name');

			var lower = file.toLowerCase();
			if (lowerNames.exists(lower)) report.errors.push('$file and ${lowerNames.get(lower)} only differ by letter case; one of them is lost on Windows and macOS');
			else
				lowerNames.set(lower, file);

			switch (ext)
			{
				case "json":
					try
					{
						haxe.Json.parse(File.getContent(path));
					}
					catch (e:Dynamic)
					{
						report.errors.push('$file is not valid JSON: $e');
					}

				case "png":
					var size2 = pngSize(path);
					if (size2 == null)
					{
						report.errors.push('$file is not a valid PNG');
					}
					else
					{
						if (size2.width > maxTexture || size2.height > maxTexture)
						{
							report.warnings.push('$file is ${size2.width}x${size2.height}, bigger than $maxTexture; some phones cannot load it');
						}
						if (checkPowerOfTwo && (!isPowerOfTwo(size2.width) || !isPowerOfTwo(size2.height)))
						{
							report.notes.push('$file is ${size2.width}x${size2.height}, not a power of two');
						}
					}

				case "wav":
					if (size > largeAudio) report.notes.push('$file is ${System.formatBytes(size)}; an .ogg would be much smaller');

				default:
			}

			if (findDuplicates && size > 0)
			{
				var sizeKey = Std.string(size);
				var same = sizes.get(sizeKey);
				if (same == null) sizes.set(sizeKey, [file]);
				else
					same.push(file);
			}
		}

		if (findDuplicates)
		{
			for (sizeKey => list in sizes)
			{
				if (list.length < 2) continue;
				var size = Std.parseFloat(sizeKey);
				for (file in list)
				{
					var hash = System.getFileHash(Path.combine(directory, file));
					if (hashes.exists(hash))
					{
						report.duplicates.push({file: file, sameAs: hashes.get(hash), bytes: size});
					}
					else
					{
						hashes.set(hash, file);
					}
				}
			}
		}

		report.largest.sort(function(a, b) return a.bytes < b.bytes ? 1 : (a.bytes > b.bytes ? -1 : 0));
		if (report.largest.length > 15) report.largest.resize(15);

		return report;
	}

	/**
		Makes PNG files smaller without changing how they look, using `oxipng`, `optipng` or `pngcrush`,
		whichever is installed. Files that were already optimized are skipped.
		@return How many bytes were saved.
	**/
	public static function optimizeImages(directory:String, cachePath:String = ".hxp-png-cache.json", threads:Int = 0):Float
	{
		var tool = findPNGTool();
		if (tool == null)
		{
			Log.warn("No PNG optimizer found. Install oxipng, optipng or pngcrush to make images smaller.");
			return 0;
		}

		var cache = new Cache(cachePath);
		var files = System.listFiles(directory, true, ["png"]);
		var saved = 0.0;
		var tasks:Array<Void->Void> = [];
		var lock = new sys.thread.Mutex();

		for (file in files)
		{
			if (!cache.changed(file, [file], tool)) continue;

			tasks.push(function()
			{
				var before:Float = FileSystem.stat(file).size;
				var result = switch (tool)
				{
					case "oxipng": System.exec("oxipng", ["-o", "3", "--strip", "safe", "-q", file]);
					case "optipng": System.exec("optipng", ["-o2", "-quiet", file]);
					default: runCrush(file);
				}
				var after:Float = FileSystem.stat(file).size;

				lock.acquire();
				if (result.exitCode == 0)
				{
					saved += before - after;
					cache.update(file, [file], tool);
				}
				else
				{
					Log.warn('Could not optimize $file: ${result.stderr}');
				}
				lock.release();
			});
		}

		if (tasks.length > 0) System.parallel(tasks, threads);
		cache.save();
		return saved;
	}

	/**
		Writes a list of every asset with its size and hash, for checking downloads and patches.
	**/
	public static function writeManifest(directory:String, outputPath:String, ?ignore:Array<String>):Int
	{
		var entries = [];
		for (relative in System.listFiles(directory, true, null, true))
		{
			var file = StringTools.replace(relative, "\\", "/");
			if (ignore != null && Glob.matchAny(ignore, file)) continue;
			var path = Path.combine(directory, file);
			entries.push({path: file, size: FileSystem.stat(path).size, sha1: System.getFileHash(path)});
		}
		entries.sort(function(a, b) return Reflect.compare(a.path, b.path));
		System.writeJSON({generated: System.timestamp(), files: entries}, outputPath);
		return entries.length;
	}

	/**
		Packs an assets folder into a zip, with a manifest inside.
		@return How many files were packed.
	**/
	public static function pack(directory:String, zipPath:String, ?patterns:Array<String>, ?ignore:Array<String>, level:Int = 6):Int
	{
		var manifest = Path.combine(directory, "manifest.json");
		var hadManifest = FileSystem.exists(manifest);
		if (!hadManifest) writeManifest(directory, manifest, ignore);
		var count = System.zipDirectory(directory, zipPath, patterns, ignore, level);
		if (!hadManifest) FileSystem.deleteFile(manifest);
		return count;
	}

	/**
		Width and height of a PNG, read from its header, or `null` when it is not a PNG.
	**/
	public static function pngSize(path:String):Null<{width:Int, height:Int}>
	{
		try
		{
			var input = File.read(path, true);
			var header = input.read(24);
			input.close();
			if (header.length < 24) return null;
			if (header.get(0) != 0x89 || header.get(1) != 0x50 || header.get(2) != 0x4E || header.get(3) != 0x47) return null;
			return {width: readInt(header, 16), height: readInt(header, 20)};
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}

	private static function readInt(bytes:Bytes, position:Int):Int
	{
		return (bytes.get(position) << 24) | (bytes.get(position + 1) << 16) | (bytes.get(position + 2) << 8) | bytes.get(position + 3);
	}

	private static function isPowerOfTwo(value:Int):Bool
	{
		return value > 0 && (value & (value - 1)) == 0;
	}

	private static function findPNGTool():Null<String>
	{
		for (tool in ["oxipng", "optipng", "pngcrush"])
		{
			if (System.commandExists(tool)) return tool;
		}
		return null;
	}

	private static function runCrush(file:String):System.ProcessResult
	{
		var temp = file + ".crush.png";
		var result = System.exec("pngcrush", ["-q", "-rem", "alla", file, temp]);
		if (result.exitCode == 0 && FileSystem.exists(temp))
		{
			if (FileSystem.stat(temp).size < FileSystem.stat(file).size) File.copy(temp, file);
			FileSystem.deleteFile(temp);
		}
		return result;
	}
}

typedef AssetCheckOptions =
{
	/**
		Biggest texture side allowed before a warning. Default `4096`.
	**/
	@:optional var maxTextureSize:Int;

	/**
		Note textures whose sides are not powers of two. Default `false`.
	**/
	@:optional var powerOfTwo:Bool;

	/**
		Look for files with the same contents. Default `true`.
	**/
	@:optional var duplicates:Bool;

	/**
		Files matching these patterns are not checked.
	**/
	@:optional var ignore:Array<String>;

	/**
		WAV files bigger than this get a note. Default 8 MB.
	**/
	@:optional var largeAudioBytes:Float;
}

class AssetReport
{
	public var directory(default, null):String;
	public var files:Int = 0;
	public var totalBytes:Float = 0;
	public var bytesByType:Map<String, Float> = new Map();
	public var largest:Array<{file:String, bytes:Float}> = [];
	public var duplicates:Array<{file:String, sameAs:String, bytes:Float}> = [];
	public var errors:Array<String> = [];
	public var warnings:Array<String> = [];
	public var notes:Array<String> = [];

	public function new(directory:String)
	{
		this.directory = directory;
	}

	/**
		Bytes that duplicates waste.
	**/
	public function duplicateBytes():Float
	{
		var total = 0.0;
		for (entry in duplicates)
			total += entry.bytes;
		return total;
	}

	/**
		Prints the report, and sends errors and warnings to CI annotations when running on CI.
	**/
	public function print():Void
	{
		Log.info('Assets in $directory: $files files, ${System.formatBytes(totalBytes)}');

		var types = [for (type in bytesByType.keys()) type];
		types.sort(function(a, b) return bytesByType.get(a) < bytesByType.get(b) ? 1 : -1);
		for (type in types)
			Log.println('  .${type == "" ? "(none)" : type}: ${System.formatBytes(bytesByType.get(type))}');

		if (duplicates.length > 0) Log.println('  ${duplicates.length} duplicates waste ${System.formatBytes(duplicateBytes())}');

		for (message in errors)
		{
			Log.println('  ERROR: $message');
			if (CI.active) CI.error(message);
		}
		for (message in warnings)
		{
			Log.println('  WARNING: $message');
			if (CI.active) CI.warning(message);
		}
		for (message in notes)
			Log.println('  NOTE: $message');
	}

	public function toMarkdown():String
	{
		var buffer = new StringBuf();
		buffer.add('### Assets\n\n$files files, ${System.formatBytes(totalBytes)}\n\n');
		buffer.add("| File | Size |\n| --- | --- |\n");
		for (entry in largest)
			buffer.add('| ${entry.file} | ${System.formatBytes(entry.bytes)} |\n');
		if (errors.length + warnings.length > 0)
		{
			buffer.add("\n");
			for (message in errors)
				buffer.add('- :x: $message\n');
			for (message in warnings)
				buffer.add('- :warning: $message\n');
		}
		return buffer.toString();
	}
}
