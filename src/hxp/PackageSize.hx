package hxp;

import haxe.io.Bytes;
import haxe.zip.Reader;
import haxe.zip.Uncompress;
import sys.FileSystem;
import sys.io.File;
import sys.io.FileInput;
import sys.io.FileSeek;

private typedef PackageEntry =
{
	var name:String;
	var packed:Float;
	var unpacked:Float;
	var stored:Bool;
	var offset:Int;
}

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

	public var libraries(default, null):Array<NativeLibrary> = [];

	public var storedLibraries(default, null):Float = 0;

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
			for (entry in readEntries(input, result.fileBytes))
			{
				result.unpackedBytes += entry.unpacked;

				var group = groupOf(entry.name);
				result.groups.set(group, (result.groups.exists(group) ? result.groups.get(group) : 0) + entry.packed);
				result.largest.push({name: entry.name, packed: entry.packed, unpacked: entry.unpacked});

				if (!StringTools.endsWith(entry.name, ".so") || !StringTools.startsWith(group, "native libs")) continue;
				if (entry.stored) result.storedLibraries += entry.packed;
				if (entry.unpacked < 1048576) continue;
				var library = readLibrary(input, entry);
				if (library != null) result.libraries.push(library);
			}
		}
		catch (e:Dynamic)
		{
			result.error = 'Could not read $path: $e';
		}
		input.close();

		result.libraries.sort(function(a, b) return a.bytes < b.bytes ? 1 : -1);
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

	public function advice():Array<String>
	{
		var result = [];
		if (storedLibraries > 10485760)
		{
			result.push('${System.formatBytes(storedLibraries)} of native libraries are not compressed. Compressing them (jniLibs.useLegacyPackaging in Gradle, '
				+ 'compress-native-libs in Lime) makes the download much smaller, but the installed app a little bigger');
		}
		for (library in libraries)
			for (line in library.advice())
				result.push(line);
		return result;
	}

	private static function readEntries(input:FileInput, size:Float):Array<PackageEntry>
	{
		var tail = Std.int(Math.min(size, 65557));
		input.seek(Std.int(size - tail), FileSeek.SeekBegin);
		var end = input.read(tail);
		var at = tail - 22;
		while (at >= 0 && end.getInt32(at) != 0x06054B50)
			at--;

		var count = at >= 0 ? end.getUInt16(at + 10) : 0xFFFF;
		if (count == 0xFFFF)
		{
			input.seek(0, FileSeek.SeekBegin);
			return [
				for (entry in Reader.readZip(input))
					{
						name: entry.fileName,
						packed: entry.compressed ? entry.dataSize : entry.fileSize,
						unpacked: entry.fileSize,
						stored: !entry.compressed,
						offset: -1
					}
			];
		}

		input.seek(end.getInt32(at + 16), FileSeek.SeekBegin);
		var directory = input.read(end.getInt32(at + 12));
		var result:Array<PackageEntry> = [];
		var position = 0;
		for (index in 0...count)
		{
			if (directory.getInt32(position) != 0x02014B50) break;
			var nameLength = directory.getUInt16(position + 28);
			result.push({
				name: directory.getString(position + 46, nameLength),
				packed: directory.getInt32(position + 20),
				unpacked: directory.getInt32(position + 24),
				stored: directory.getUInt16(position + 10) == 0,
				offset: directory.getInt32(position + 42)
			});
			position += 46 + nameLength + directory.getUInt16(position + 30) + directory.getUInt16(position + 32);
		}
		return result;
	}

	private static function readLibrary(input:FileInput, entry:PackageEntry):Null<NativeLibrary>
	{
		if (entry.offset < 0) return null;
		input.seek(entry.offset, FileSeek.SeekBegin);
		var header = input.read(30);
		var start = entry.offset + 30 + header.getUInt16(26) + header.getUInt16(28);
		var name = Path.withoutDirectory(entry.name);

		if (entry.stored)
		{
			return NativeLibrary.parse(name, entry.unpacked, function(offset, length)
			{
				input.seek(start + offset, FileSeek.SeekBegin);
				return input.read(length);
			});
		}

		var temporary = System.getTemporaryFile(".so");
		var library:Null<NativeLibrary> = null;
		try
		{
			input.seek(start, FileSeek.SeekBegin);
			inflate(input, Std.int(entry.packed), temporary);
			library = NativeLibrary.read(temporary);
			library.rename(name);
		}
		catch (e:Dynamic) {}
		if (FileSystem.exists(temporary)) FileSystem.deleteFile(temporary);
		return library;
	}

	private static function inflate(input:FileInput, length:Int, target:String):Void
	{
		var stream = new Uncompress(-15);
		stream.setFlushMode(haxe.zip.FlushMode.SYNC);
		var output = File.write(target, true);
		var source = Bytes.alloc(65536);
		var block = Bytes.alloc(262144);
		var left = length;
		var done = false;
		while (!done && left > 0)
		{
			var size = Std.int(Math.min(left, source.length));
			input.readFullBytes(source, 0, size);
			left -= size;
			var chunk = size == source.length ? source : source.sub(0, size);
			var position = 0;
			while (!done)
			{
				var step = stream.execute(chunk, position, block, 0);
				output.writeFullBytes(block, 0, step.write);
				position += step.read;
				done = step.done;
				if (step.write < block.length && position >= size) break;
				if (step.write == 0 && step.read == 0) break;
			}
		}
		stream.close();
		output.close();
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
		for (library in libraries)
			library.print();
		for (line in advice())
			Log.info(line);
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
