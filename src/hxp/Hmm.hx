package hxp;

import haxe.Json;
import sys.io.File;
import sys.FileSystem;

typedef HmmDependency =
{
	var name:String;
	var type:String;
	@:optional var url:String;
	@:optional var ref:String;
	@:optional var dir:String;
	@:optional var version:String;
	@:optional var path:String;
}

typedef HmmStatus =
{
	var name:String;
	var type:String;
	var installed:Bool;
	var expected:String;
	var current:String;
	var ok:Bool;
}

class Hmm
{
	public static inline final FILE:String = "hmm.json";

	public static function exists(path:String = FILE):Bool
	{
		return FileSystem.exists(path);
	}

	public static function read(path:String = FILE):Array<HmmDependency>
	{
		var data:Dynamic = System.readJSON(path, null);
		if (data == null || data.dependencies == null) return [];

		var result:Array<HmmDependency> = [];

		for (entry in (data.dependencies : Array<Dynamic>))
		{
			if (entry == null || entry.name == null) continue;

			result.push({
				name: entry.name,
				type: entry.type != null ? entry.type : "haxelib",
				url: entry.url,
				ref: entry.ref,
				dir: entry.dir,
				version: entry.version,
				path: entry.path
			});
		}

		return result;
	}

	public static function get(name:String, path:String = FILE):Null<HmmDependency>
	{
		for (dependency in read(path))
			if (dependency.name == name) return dependency;
		return null;
	}

	public static function names(path:String = FILE):Array<String>
	{
		return [for (dependency in read(path)) dependency.name];
	}

	public static function status(dependency:HmmDependency):HmmStatus
	{
		var installed = Haxelib.isInstalled(dependency.name);
		var expected = "";
		var current = "";
		var ok = false;

		if (installed)
		{
			switch (dependency.type)
			{
				case "git":
					expected = dependency.ref != null ? dependency.ref : "";
					current = Haxelib.getGitCommit(dependency.name);
					ok = current != "" && (expected == "" || refMatches(dependency.name, expected, current));
				case "dev":
					expected = dependency.path != null ? dependency.path : "";
					current = Haxelib.getDevPath(dependency.name);
					ok = current != "" && sameFolder(expected, current);
				default:
					expected = dependency.version != null ? dependency.version : "";
					current = Haxelib.getCurrentVersion(dependency.name);
					ok = expected == "" ? current != "" : current == expected;
			}
		}

		return {
			name: dependency.name,
			type: dependency.type,
			installed: installed,
			expected: expected,
			current: current,
			ok: ok
		};
	}

	public static function check(path:String = FILE):Array<HmmStatus>
	{
		return [for (dependency in read(path)) status(dependency)];
	}

	public static function outdated(path:String = FILE):Array<HmmStatus>
	{
		return [for (entry in check(path)) if (!entry.ok) entry];
	}

	public static function report(path:String = FILE):Bool
	{
		var entries = check(path);
		var failed = 0;

		for (entry in entries)
		{
			if (entry.ok) continue;

			failed++;
			if (!entry.installed) Log.warn(entry.name + " is not installed", "", true);
			else Log.warn(entry.name + " is at " + shorten(entry.current) + ", hmm.json wants " + shorten(entry.expected), "", true);
		}

		if (failed == 0) Log.success(entries.length + " libraries match " + path);
		return failed == 0;
	}

	public static function install(path:String = FILE, only:Array<String> = null, onlyOutdated:Bool = true):Int
	{
		var count = 0;

		for (dependency in read(path))
		{
			if (only != null && only.indexOf(dependency.name) == -1) continue;
			if (onlyOutdated && status(dependency).ok) continue;

			if (installDependency(dependency)) count++;
		}

		return count;
	}

	public static function installDependency(dependency:HmmDependency):Bool
	{
		var args = switch (dependency.type)
		{
			case "git":
				var list = ["git", dependency.name, dependency.url];
				if (dependency.ref != null && dependency.ref != "") list.push(dependency.ref);
				if (dependency.dir != null && dependency.dir != "") list.push(dependency.dir);
				list;
			case "dev":
				["dev", dependency.name, dependency.path];
			default:
				var list = ["install", dependency.name];
				if (dependency.version != null && dependency.version != "") list.push(dependency.version);
				list;
		}

		args.push("--always");
		args.push("--quiet");

		return Haxelib.runCommand("", args, true, true) == 0;
	}

	public static function setRef(name:String, ref:String, path:String = FILE):Bool
	{
		return update(path, name, function(entry:Dynamic)
		{
			if (entry.type != "git") return false;
			entry.ref = ref;
			return true;
		});
	}

	public static function setVersion(name:String, version:String, path:String = FILE):Bool
	{
		return update(path, name, function(entry:Dynamic)
		{
			if (entry.type == "git" || entry.type == "dev") return false;
			entry.version = version;
			return true;
		});
	}

	public static function lock(path:String = FILE):Array<String>
	{
		var changed = [];

		for (dependency in read(path))
		{
			if (dependency.type != "git") continue;

			var commit = Haxelib.getGitCommit(dependency.name);
			if (commit == "" || commit == dependency.ref) continue;

			if (setRef(dependency.name, commit, path)) changed.push(dependency.name);
		}

		return changed;
	}

	public static function add(dependency:HmmDependency, path:String = FILE):Void
	{
		var data:Dynamic = System.readJSON(path, null);
		if (data == null) data = {dependencies: []};
		if (data.dependencies == null) data.dependencies = [];

		var list:Array<Dynamic> = data.dependencies;
		var entry:Dynamic = {name: dependency.name, type: dependency.type};

		switch (dependency.type)
		{
			case "git":
				if (dependency.dir != null) entry.dir = dependency.dir;
				entry.ref = dependency.ref;
				entry.url = dependency.url;
			case "dev":
				entry.path = dependency.path;
			default:
				entry.version = dependency.version;
		}

		var replaced = false;
		for (i in 0...list.length)
		{
			if (list[i].name == dependency.name)
			{
				list[i] = entry;
				replaced = true;
				break;
			}
		}

		if (!replaced)
		{
			list.push(entry);
			list.sort(function(a, b) return Reflect.compare(Std.string(a.name).toLowerCase(), Std.string(b.name).toLowerCase()));
		}

		write(path, data);
	}

	public static function removeDependency(name:String, path:String = FILE):Bool
	{
		var data:Dynamic = System.readJSON(path, null);
		if (data == null || data.dependencies == null) return false;

		var list:Array<Dynamic> = data.dependencies;
		var kept = [for (entry in list) if (entry.name != name) entry];
		if (kept.length == list.length) return false;

		data.dependencies = kept;
		write(path, data);
		return true;
	}

	private static function update(path:String, name:String, change:Dynamic->Bool):Bool
	{
		var data:Dynamic = System.readJSON(path, null);
		if (data == null || data.dependencies == null) return false;

		for (entry in (data.dependencies : Array<Dynamic>))
		{
			if (entry.name != name) continue;
			if (!change(entry)) return false;
			write(path, data);
			return true;
		}

		return false;
	}

	private static function write(path:String, data:Dynamic):Void
	{
		var indent = "  ";

		if (FileSystem.exists(path))
		{
			var content = File.getContent(path);
			var match = ~/\n([ \t]+)"/;
			if (match.match(content)) indent = match.matched(1);
		}

		var order = ["name", "type", "dir", "ref", "url", "version", "path"];
		var list:Array<Dynamic> = data.dependencies != null ? data.dependencies : [];
		var entries = [];

		for (entry in list)
		{
			var keys = [for (key in order) if (Reflect.hasField(entry, key)) key];
			var extra = [for (key in Reflect.fields(entry)) if (order.indexOf(key) == -1) key];
			extra.sort(function(a, b) return Reflect.compare(a, b));

			var fields = [for (key in keys.concat(extra)) indent + indent + indent + Json.stringify(key) + ": " + Json.stringify(Reflect.field(entry, key))];
			entries.push(indent + indent + "{\n" + fields.join(",\n") + "\n" + indent + indent + "}");
		}

		var top = [];
		top.push(indent + "\"dependencies\": [" + (entries.length > 0 ? "\n" + entries.join(",\n") + "\n" + indent : "") + "]");

		for (key in Reflect.fields(data))
		{
			if (key == "dependencies") continue;
			top.push(indent + Json.stringify(key) + ": " + Json.stringify(Reflect.field(data, key), null, indent));
		}

		File.saveContent(path, "{\n" + top.join(",\n") + "\n}\n");
	}

	private static function refMatches(name:String, ref:String, commit:String):Bool
	{
		if (StringTools.startsWith(commit, ref) || StringTools.startsWith(ref, commit)) return true;

		var gitPath = Haxelib.getGitPath(name);
		if (gitPath == "") return false;

		var resolved = StringTools.trim(Git.run(gitPath, ["rev-parse", "--verify", "--quiet", ref + "^{commit}"]));
		return resolved != "" && resolved == commit;
	}

	private static function sameFolder(a:String, b:String):Bool
	{
		if (a == "" || b == "") return a == b;
		return Path.removeTrailingSlashes(Path.standardize(Path.tryFullPath(a))) == Path.removeTrailingSlashes(Path.standardize(Path.tryFullPath(b)));
	}

	private static function shorten(value:String):String
	{
		if (value == null || value == "") return "(none)";
		return ~/^[0-9a-f]{40}$/.match(value) ? value.substr(0, 10) : value;
	}
}
