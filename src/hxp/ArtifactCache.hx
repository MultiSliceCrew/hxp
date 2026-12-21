package hxp;

import sys.FileSystem;
import sys.io.File;

/**
	Keeps the outputs of slow build steps and puts them back when the inputs are the same again,
	instead of running the step. Works across branches and clean checkouts, and the cache folder
	can be saved between CI runs.

	```haxe
	var cache = new ArtifactCache(".hxp-artifacts");
	cache.restoreOrRun("shaders", System.listFiles("shaders"), ["export/shaders"], () -> compileShaders());
	cache.prune(2 * 1024 * 1024 * 1024);
	```
**/
class ArtifactCache
{
	/**
		The folder the outputs are kept in.
	**/
	public var directory(default, null):String;

	/**
		Times an output was put back instead of built.
	**/
	public var hits(default, null):Int = 0;

	/**
		Times a step had to run.
	**/
	public var misses(default, null):Int = 0;

	public function new(directory:String = ".hxp-artifacts")
	{
		this.directory = directory;
	}

	/**
		The key of a step for these inputs. Content is hashed, so it does not depend on file dates.
	**/
	public function keyFor(name:String, inputs:Array<String>, extra:String = ""):String
	{
		var buffer = new StringBuf();
		buffer.add(name);
		buffer.add("\n");
		buffer.add(extra);

		var sorted = inputs == null ? [] : inputs.copy();
		sorted.sort(Reflect.compare);

		for (input in sorted)
		{
			buffer.add("\n");
			buffer.add(input);
			buffer.add(":");
			buffer.add(FileSystem.exists(input) && !FileSystem.isDirectory(input) ? System.getFileHash(input) : "missing");
		}

		return safeName(name) + "-" + haxe.crypto.Sha1.encode(buffer.toString());
	}

	/**
		Puts the outputs back when they were kept for these inputs, or runs the step and keeps them.
		@param outputs Files or folders made by the step.
		@return `true` when the outputs came from the cache.
	**/
	public function restoreOrRun(name:String, inputs:Array<String>, outputs:Array<String>, task:Void->Void, extra:String = ""):Bool
	{
		var key = keyFor(name, inputs, extra);

		if (restore(key, outputs))
		{
			hits++;
			return true;
		}

		misses++;
		task();
		store(key, outputs);
		return false;
	}

	/**
		Whether outputs are kept under this key.
	**/
	public function has(key:String):Bool
	{
		return FileSystem.exists(Path.combine(entryPath(key), "manifest.json"));
	}

	/**
		Copies the kept outputs back to their places.
		@return Whether every output was kept.
	**/
	public function restore(key:String, outputs:Array<String>):Bool
	{
		if (!has(key)) return false;

		var root = entryPath(key);
		for (i in 0...outputs.length)
		{
			if (!FileSystem.exists(Path.combine(root, Std.string(i)))) return false;
		}

		for (i in 0...outputs.length)
		{
			copyAny(Path.combine(root, Std.string(i)), outputs[i]);
		}

		touch(root);
		return true;
	}

	/**
		Keeps copies of the outputs under this key.
	**/
	public function store(key:String, outputs:Array<String>):Void
	{
		var root = entryPath(key);
		if (FileSystem.exists(root)) System.removeDirectory(root);
		System.mkdir(root);

		for (i in 0...outputs.length)
		{
			if (FileSystem.exists(outputs[i])) copyAny(outputs[i], Path.combine(root, Std.string(i)));
		}

		System.writeJSON({outputs: outputs, created: Date.now().getTime()}, Path.combine(root, "manifest.json"));
	}

	/**
		Removes the least recently used entries until the cache fits in `maxBytes`.
		@return How many entries were removed.
	**/
	public function prune(maxBytes:Float):Int
	{
		if (!FileSystem.exists(directory)) return 0;

		var entries = [];
		var total = 0.0;

		for (name in FileSystem.readDirectory(directory))
		{
			var path = Path.combine(directory, name);
			if (!FileSystem.isDirectory(path)) continue;
			var size = System.getDirectorySize(path);
			var manifest = Path.combine(path, "manifest.json");
			var used = FileSystem.exists(manifest) ? FileSystem.stat(manifest).mtime.getTime() : 0.0;
			entries.push({path: path, size: size, used: used});
			total += size;
		}

		entries.sort(function(a, b) return a.used < b.used ? -1 : (a.used > b.used ? 1 : 0));

		var removed = 0;
		for (entry in entries)
		{
			if (total <= maxBytes) break;
			System.removeDirectory(entry.path);
			total -= entry.size;
			removed++;
		}

		return removed;
	}

	/**
		Removes every kept output.
	**/
	public function clear():Void
	{
		if (FileSystem.exists(directory)) System.removeDirectory(directory);
	}

	private function entryPath(key:String):String
	{
		return Path.combine(directory, key);
	}

	private static function touch(root:String):Void
	{
		var manifest = Path.combine(root, "manifest.json");
		if (FileSystem.exists(manifest)) File.saveContent(manifest, File.getContent(manifest));
	}

	private static function copyAny(source:String, destination:String):Void
	{
		if (FileSystem.isDirectory(source))
		{
			if (FileSystem.exists(destination)) System.removeDirectory(destination);
			FileSync.sync(source, destination);
		}
		else
		{
			System.mkdir(Path.directory(destination));
			File.copy(source, destination);
		}
	}

	private static function safeName(name:String):String
	{
		return ~/[^A-Za-z0-9_.-]/g.replace(name, "_");
	}
}
