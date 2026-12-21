package hxp;

import haxe.zip.Reader;
import sys.FileSystem;
import sys.io.File;

/**
	What takes space inside an APK, AAB, IPA or any zip: sizes grouped into native libraries,
	code, assets and resources, plus the biggest files.

	```haxe
	var size = PackageSize.read("export/android/bin/app/build/outputs/apk/release/app-release.apk");
	size.print();
	```
**/
class PackageSize
{
	public var path(default, null):String;

	/**
		Size of the file on disk.
	**/
	public var fileBytes(default, null):Float = 0;

	/**
		Size of everything once unpacked.
	**/
	public var unpackedBytes(default, null):Float = 0;

	/**
		Packed size per group, like `native libs (arm64-v8a)`, `assets` or `code`.
	**/
	public var groups(default, null):Map<String, Float> = new Map();

	/**
		The biggest files by packed size.
	**/
	public var largest(default, null):Array<{name:String, packed:Float, unpacked:Float}> = [];

	public var error(default, null):Null<String> = null;

	public function new(path:String)
	{
		this.path = path;
	}

	/**
		Reads a package.
	**/
	public static function read(path:String, topCount:Int = 15):PackageSize
	{
		var result = new PackageSize(path);

		if (!FileSystem.exists(path))
		{
			result.error = 'Package not found: $path';
			return result;
		}

		result.fileBytes = FileSystem.stat(path).size;

		var input = File.read(path, true);
		try
		{
			for (entry in Reader.readZip(input))
			{
				var packed:Float = entry.compressed ? entry.dataSize : entry.fileSize;
				result.unpackedBytes += entry.fileSize;

				var group = groupOf(entry.fileName);
				result.groups.set(group, (result.groups.exists(group) ? result.groups.get(group) : 0) + packed);
				result.largest.push({name: entry.fileName, packed: packed, unpacked: entry.fileSize});
			}
		}
		catch (e:Dynamic)
		{
			result.error = 'Could not read $path: $e';
		}
		input.close();

		result.largest.sort(function(a, b) return a.packed < b.packed ? 1 : (a.packed > b.packed ? -1 : 0));
		if (result.largest.length > topCount) result.largest.resize(topCount);

		return result;
	}

	/**
		Which group a file inside a package belongs to.
	**/
	public static function groupOf(name:String):String
	{
		var native = ~/^(?:base\/)?lib\/([^\/]+)\//;
		if (native.match(name)) return 'native libs (${native.matched(1)})';
		if (~/(^|\/)classes\d*\.dex$/.match(name) || ~/^(?:base\/)?dex\//.match(name)) return "code";
		if (~/^(?:base\/)?assets\//.match(name)) return "assets";
		if (~/^(?:base\/)?res\//.match(name) || ~/resources\.(arsc|pb)$/.match(name)) return "resources";
		if (~/^META-INF\//.match(name) || ~/^BUNDLE-METADATA\//.match(name)) return "signature";
		if (~/^Payload\/[^\/]+\.app\/Frameworks\//.match(name)) return "frameworks";
		if (~/^Payload\/[^\/]+\.app\/assets\//.match(name)) return "assets";
		if (~/^Payload\//.match(name)) return "app";
		return "other";
	}

	/**
		Prints the sizes.
	**/
	public function print():Void
	{
		if (error != null)
		{
			Log.warn(error);
			return;
		}

		Log.info('${Path.withoutDirectory(path)}: ${System.formatBytes(fileBytes)} (${System.formatBytes(unpackedBytes)} unpacked)');
		for (name in sortedGroups())
			Log.println('  $name: ${System.formatBytes(groups.get(name))}');
		for (entry in largest)
			Log.println('    ${entry.name}: ${System.formatBytes(entry.packed)}');
	}

	/**
		The sizes as a markdown table, for CI summaries.
	**/
	public function toMarkdown():String
	{
		var buffer = new StringBuf();
		buffer.add('### ${Path.withoutDirectory(path)}\n\n');
		buffer.add('**${System.formatBytes(fileBytes)}** (${System.formatBytes(unpackedBytes)} unpacked)\n\n');
		buffer.add("| Part | Size |\n| --- | --- |\n");
		for (name in sortedGroups())
			buffer.add('| $name | ${System.formatBytes(groups.get(name))} |\n');
		return buffer.toString();
	}

	/**
		Compares with an older build of the same package.
		@return A line like `+1.2 MB (+3.4%)`.
	**/
	public function compare(previous:PackageSize):String
	{
		var difference = fileBytes - previous.fileBytes;
		var percent = previous.fileBytes > 0 ? difference / previous.fileBytes * 100 : 0;
		var sign = difference >= 0 ? "+" : "-";
		return '$sign${System.formatBytes(Math.abs(difference))} ($sign${Math.round(Math.abs(percent) * 10) / 10}%)';
	}

	private function sortedGroups():Array<String>
	{
		var names = [for (name in groups.keys()) name];
		names.sort(function(a, b) return groups.get(a) < groups.get(b) ? 1 : -1);
		return names;
	}
}
