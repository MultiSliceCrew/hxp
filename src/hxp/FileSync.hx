package hxp;

import sys.FileSystem;
import sys.io.File;

/**
	Copies a folder into another one, touching only what changed: new and edited files are copied,
	files that are the same are skipped, and files that no longer exist in the source can be removed.
	Copying assets this way makes rebuilds much faster than copying everything again.

	```haxe
	var result = FileSync.sync("assets", "export/android/bin/assets", {exclude: ["*.psd"], deleteStale: true});
	Log.info('${result.copied} copied, ${result.skipped} skipped');
	```
**/
class FileSync
{
	/**
		Makes `destination` match `source`.
	**/
	public static function sync(source:String, destination:String, ?options:FileSyncOptions):FileSyncResult
	{
		var result = new FileSyncResult();
		if (!FileSystem.exists(source) || !FileSystem.isDirectory(source))
		{
			result.errors.push('Source folder not found: $source');
			return result;
		}

		var include = options != null && options.include != null ? options.include : [];
		var exclude = options != null && options.exclude != null ? options.exclude : [];
		var useHash = options != null && options.useHash == true;
		var deleteStale = options != null && options.deleteStale == true;
		var dryRun = options != null && options.dryRun == true;

		var wanted = new Map<String, Bool>();

		for (relative in System.listFiles(source, true, null, true))
		{
			var normalized = StringTools.replace(relative, "\\", "/");
			if (include.length > 0 && !Glob.matchAny(include, normalized)) continue;
			if (exclude.length > 0 && Glob.matchAny(exclude, normalized)) continue;

			wanted.set(normalized, true);

			var from = Path.combine(source, normalized);
			var to = Path.combine(destination, normalized);

			if (same(from, to, useHash))
			{
				result.skipped++;
				continue;
			}

			if (!dryRun)
			{
				try
				{
					System.mkdir(Path.directory(to));
					File.copy(from, to);
				}
				catch (e:Dynamic)
				{
					result.errors.push('Could not copy $normalized: $e');
					continue;
				}
			}

			result.copied++;
			result.copiedBytes += FileSystem.stat(from).size;
			result.changed.push(normalized);
		}

		if (deleteStale && FileSystem.exists(destination))
		{
			for (relative in System.listFiles(destination, true, null, true))
			{
				var normalized = StringTools.replace(relative, "\\", "/");
				if (wanted.exists(normalized)) continue;
				if (exclude.length > 0 && Glob.matchAny(exclude, normalized)) continue;

				if (!dryRun)
				{
					try
					{
						FileSystem.deleteFile(Path.combine(destination, normalized));
					}
					catch (e:Dynamic)
					{
						result.errors.push('Could not delete $normalized: $e');
						continue;
					}
				}

				result.deleted++;
				result.removed.push(normalized);
			}
		}

		return result;
	}

	/**
		Whether two files have the same contents. Size and date are compared first;
		with `useHash` the contents are compared when the dates differ, which helps on CI where dates change.
	**/
	public static function same(a:String, b:String, useHash:Bool = false):Bool
	{
		if (!FileSystem.exists(b) || FileSystem.isDirectory(b)) return false;

		var statA = FileSystem.stat(a);
		var statB = FileSystem.stat(b);
		if (statA.size != statB.size) return false;
		if (statB.mtime.getTime() >= statA.mtime.getTime()) return true;
		if (!useHash) return false;

		return System.getFileHash(a) == System.getFileHash(b);
	}
}

typedef FileSyncOptions =
{
	/**
		Only files matching one of these patterns are copied, like `["images/**"]`.
	**/
	@:optional var include:Array<String>;

	/**
		Files matching one of these patterns are left out, like `["*.psd", ".DS_Store"]`.
	**/
	@:optional var exclude:Array<String>;

	/**
		Compare file contents when dates differ.
	**/
	@:optional var useHash:Bool;

	/**
		Remove files from the destination that are not in the source anymore.
	**/
	@:optional var deleteStale:Bool;

	/**
		Only count what would change, without touching anything.
	**/
	@:optional var dryRun:Bool;
}

class FileSyncResult
{
	public var copied:Int = 0;
	public var skipped:Int = 0;
	public var deleted:Int = 0;
	public var copiedBytes:Float = 0;
	public var changed:Array<String> = [];
	public var removed:Array<String> = [];
	public var errors:Array<String> = [];

	public function new() {}

	public function toString():String
	{
		return '$copied copied (${System.formatBytes(copiedBytes)}), $skipped unchanged, $deleted removed${errors.length > 0 ? ', ${errors.length} errors' : ''}';
	}
}
