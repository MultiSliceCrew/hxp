package hxp;

import haxe.io.Bytes;
import sys.io.File;
import sys.io.FileSeek;

class NativeLibrary
{
	public var name(default, null):String;
	public var bytes(default, null):Float = 0;

	public var sections(default, null):Map<String, Float> = new Map();

	public var error(default, null):Null<String> = null;

	public function new(name:String)
	{
		this.name = name;
	}

	@:allow(hxp.PackageSize)
	private function rename(name:String):Void
	{
		this.name = name;
	}

	public static function read(path:String):NativeLibrary
	{
		var input = File.read(path, true);
		var result = parse(Path.withoutDirectory(path), sys.FileSystem.stat(path).size, function(offset, length)
		{
			input.seek(offset, FileSeek.SeekBegin);
			return input.read(length);
		});
		input.close();
		return result;
	}

	public static function fromBytes(name:String, data:Bytes):NativeLibrary
	{
		return parse(name, data.length, function(offset, length) return data.sub(offset, length));
	}

	@:allow(hxp.PackageSize)
	private static function parse(name:String, size:Float, load:Int->Int->Bytes):NativeLibrary
	{
		var result = new NativeLibrary(name);
		result.bytes = size;

		try
		{
			var header = load(0, 64);
			if (header.getInt32(0) != 0x464C457F) throw "not an ELF library";
			var wide = header.get(4) == 2;
			if (header.get(5) != 1) throw "big-endian libraries are not supported";

			var table = wide ? header.getInt32(40) : header.getInt32(32);
			var entrySize = header.getUInt16(wide ? 58 : 46);
			var count = header.getUInt16(wide ? 60 : 48);
			var namesIndex = header.getUInt16(wide ? 62 : 50);
			if (count == 0) throw "no section table";

			var entries = load(table, entrySize * count);
			var offsetOf = function(index:Int) return entries.getInt32(index * entrySize + (wide ? 24 : 16));
			var sizeOf = function(index:Int) return entries.getInt32(index * entrySize + (wide ? 32 : 20));
			var names = load(offsetOf(namesIndex), sizeOf(namesIndex));

			for (index in 1...count)
			{
				if (entries.getInt32(index * entrySize + 4) == 8) continue;
				var start = entries.getInt32(index * entrySize);
				var end = start;
				while (end < names.length && names.get(end) != 0)
					end++;
				var section = names.getString(start, end - start);
				result.sections.set(section, 0.0 + sizeOfSection(result, section) + sizeOf(index));
			}
		}
		catch (e:Dynamic)
		{
			result.error = Std.string(e);
		}

		return result;
	}

	public function parts():Array<{name:String, bytes:Float}>
	{
		var totals = new Map<String, Float>();
		for (section => size in sections)
		{
			var part = partOf(section);
			totals.set(part, (totals.exists(part) ? totals.get(part) : 0) + size);
		}
		var list = [for (part => size in totals) {name: part, bytes: size}];
		list.sort(function(a, b) return a.bytes < b.bytes ? 1 : (a.bytes > b.bytes ? -1 : 0));
		return list;
	}

	public function advice():Array<String>
	{
		var result = [];
		var debug = 0.0;
		for (section => size in sections)
			if (StringTools.startsWith(section, ".debug") || StringTools.startsWith(section, ".zdebug")) debug += size;
		if (debug > 0) result.push('$name has ${System.formatBytes(debug)} of debug information, strip it for release builds');

		var symbols = sizeOfSection(this, ".symtab") + sizeOfSection(this, ".strtab");
		if (symbols > 1048576) result.push('$name has ${System.formatBytes(symbols)} of symbols, strip it for release builds');

		var relocations = sizeOfSection(this, ".rela.dyn") + sizeOfSection(this, ".rel.dyn");
		if (relocations > 1048576 && !sections.exists(".relr.dyn"))
			result.push('$name has ${System.formatBytes(relocations)} of relocations, link with -Wl,--pack-dyn-relocs=android+relr (Android 9 and newer)');

		return result;
	}

	public function print():Void
	{
		if (error != null)
		{
			Log.warn('$name: $error');
			return;
		}

		Log.println('  $name: ${System.formatBytes(bytes)}');
		for (part in parts())
			if (part.bytes >= bytes / 200) Log.println('    ${part.name}: ${System.formatBytes(part.bytes)}');
	}

	public static function partOf(section:String):String
	{
		if (section == ".text" || section == ".plt" || section == ".init" || section == ".fini" || section == ".iplt") return "code";
		if (section == ".eh_frame" || section == ".eh_frame_hdr" || section == ".gcc_except_table" || StringTools.startsWith(section, ".ARM.ex")) return "exception tables";
		if (~/^\.relr?a?\./.match(section)) return "relocations";
		if (section == ".rodata" || StringTools.startsWith(section, ".rodata.")) return "constants";
		if (StringTools.startsWith(section, ".debug") || StringTools.startsWith(section, ".zdebug")) return "debug information";
		if (section == ".symtab" || section == ".strtab") return "symbols";
		if (StringTools.startsWith(section, ".data") || StringTools.startsWith(section, ".got") || section == ".init_array" || section == ".fini_array") return "data";
		if (StringTools.startsWith(section, ".dyn") || StringTools.startsWith(section, ".gnu") || section == ".hash") return "exported names";
		return "other";
	}

	private static function sizeOfSection(library:NativeLibrary, section:String):Float
	{
		return library.sections.exists(section) ? library.sections.get(section) : 0;
	}
}
