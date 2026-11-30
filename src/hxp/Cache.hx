package hxp;

import sys.FileSystem;

class Cache
{
	public var path(default, null):String;

	private var entries:Map<String, String>;
	private var dirty:Bool;

	public function new(path:String = ".hxp-cache.json")
	{
		this.path = path;
		entries = new Map();
		dirty = false;

		var data:Dynamic = System.readJSON(path, null);

		if (data != null)
		{
			for (key in Reflect.fields(data))
			{
				var value = Reflect.field(data, key);
				if (Std.isOfType(value, String)) entries.set(key, value);
			}
		}
	}

	public function changed(key:String, files:Array<String>, extra:String = ""):Bool
	{
		return entries.get(key) != fingerprint(files, extra);
	}

	public function update(key:String, files:Array<String>, extra:String = ""):Void
	{
		entries.set(key, fingerprint(files, extra));
		dirty = true;
	}

	public function run(key:String, files:Array<String>, task:Void->Void, extra:String = ""):Bool
	{
		if (!changed(key, files, extra)) return false;
		task();
		update(key, files, extra);
		return true;
	}

	public function get(key:String):Null<String>
	{
		return entries.get(key);
	}

	public function set(key:String, value:String):Void
	{
		entries.set(key, value);
		dirty = true;
	}

	public function remove(key:String):Void
	{
		if (entries.remove(key)) dirty = true;
	}

	public function clear():Void
	{
		entries = new Map();
		dirty = true;
	}

	public function save():Void
	{
		if (!dirty) return;

		var data = {};
		var keys = [for (key in entries.keys()) key];
		keys.sort(Reflect.compare);

		for (key in keys)
		{
			Reflect.setField(data, key, entries.get(key));
		}

		System.writeJSON(data, path);
		dirty = false;
	}

	public static function fingerprint(files:Array<String>, extra:String = ""):String
	{
		var buffer = new StringBuf();
		buffer.add(extra);

		var sorted = files == null ? [] : files.copy();
		sorted.sort(Reflect.compare);

		for (file in sorted)
		{
			buffer.add("\n");
			buffer.add(file);

			if (FileSystem.exists(file) && !FileSystem.isDirectory(file))
			{
				var stat = FileSystem.stat(file);
				buffer.add(":");
				buffer.add(Std.string(stat.size));
				buffer.add(":");
				buffer.add(Std.string(stat.mtime.getTime()));
			}
			else
			{
				buffer.add(":missing");
			}
		}

		return haxe.crypto.Sha1.encode(buffer.toString());
	}
}
