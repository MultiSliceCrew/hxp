package hxp;

import haxe.Json;
import sys.FileSystem;
import sys.io.File;

typedef HxPKGPackage =
{
	var name:String;
	@:optional var version:String;
	@:optional var link:String;
	@:optional var branch:String;
	@:optional var dir:String;
}

typedef HxPKGStatus =
{
	var name:String;
	var profile:String;
	var git:Bool;
	var installed:Bool;
	var expected:String;
	var current:String;
	var ok:Bool;
}

class HxPKG
{
	public static inline final FILE:String = ".hxpkg";
	public static inline final DEFAULT_PROFILE:String = "default";

	public static function exists(path:String = FILE):Bool
	{
		return FileSystem.exists(path);
	}

	public static function readProfiles(path:String = FILE):Map<String, Array<HxPKGPackage>>
	{
		var result = new Map<String, Array<HxPKGPackage>>();
		if (!FileSystem.exists(path)) return result;

		var data:Dynamic = Json.parse(File.getContent(path));
		if (!Std.isOfType(data, Array)) return result;

		var list:Array<Dynamic> = data;
		if (list.length > 0 && !Reflect.hasField(list[0], "profile"))
		{
			result.set(DEFAULT_PROFILE, [for (entry in list) toPackage(entry)]);
			return result;
		}

		for (profile in list)
		{
			var name:String = profile.profile != null ? profile.profile : DEFAULT_PROFILE;
			var packages:Array<Dynamic> = profile.pkgs != null ? profile.pkgs : [];
			var existing = result.exists(name) ? result.get(name) : [];
			result.set(name, existing.concat([for (entry in packages) toPackage(entry)]));
		}

		return result;
	}

	public static function profiles(path:String = FILE):Array<String>
	{
		var names = [for (name in readProfiles(path).keys()) name];
		names.sort(function(a, b) return a == DEFAULT_PROFILE ? -1 : (b == DEFAULT_PROFILE ? 1 : Reflect.compare(a, b)));
		return names;
	}

	public static function read(path:String = FILE, ?extraProfiles:Array<String>):Array<HxPKGPackage>
	{
		var all = readProfiles(path);
		var result = all.exists(DEFAULT_PROFILE) ? all.get(DEFAULT_PROFILE).copy() : [];

		if (extraProfiles != null)
		{
			for (profile in extraProfiles)
			{
				if (profile == DEFAULT_PROFILE || !all.exists(profile)) continue;
				for (pkg in all.get(profile))
				{
					var index = indexOf(result, pkg.name);
					if (index >= 0) result[index] = pkg;
					else result.push(pkg);
				}
			}
		}

		return result;
	}

	public static function get(name:String, path:String = FILE, ?profile:String):Null<HxPKGPackage>
	{
		var list = profile == null ? read(path) : readProfiles(path).get(profile);
		if (list == null) return null;
		for (pkg in list)
			if (pkg.name == name) return pkg;
		return null;
	}

	public static function names(path:String = FILE):Array<String>
	{
		return [for (pkg in read(path)) pkg.name];
	}

	public static inline function isGit(pkg:HxPKGPackage):Bool
	{
		return pkg.link != null && pkg.link != "";
	}

	public static function status(pkg:HxPKGPackage, profile:String = DEFAULT_PROFILE):HxPKGStatus
	{
		var installed = Haxelib.isInstalled(pkg.name);
		var git = isGit(pkg);
		var expected = git ? (pkg.branch != null ? pkg.branch : "") : (pkg.version != null ? pkg.version : "");
		var current = "";
		var ok = false;

		if (installed)
		{
			if (git)
			{
				current = Haxelib.getGitCommit(pkg.name);
				ok = current != "" && (expected == "" || refMatches(pkg.name, expected, current));
			}
			else
			{
				current = Haxelib.getCurrentVersion(pkg.name);
				ok = expected == "" ? current != "" : current == expected;
			}
		}

		return {
			name: pkg.name,
			profile: profile,
			git: git,
			installed: installed,
			expected: expected,
			current: current,
			ok: ok
		};
	}

	public static function check(path:String = FILE, ?extraProfiles:Array<String>):Array<HxPKGStatus>
	{
		return [for (pkg in read(path, extraProfiles)) status(pkg)];
	}

	public static function outdated(path:String = FILE, ?extraProfiles:Array<String>):Array<HxPKGStatus>
	{
		return [for (entry in check(path, extraProfiles)) if (!entry.ok) entry];
	}

	public static function report(path:String = FILE, ?extraProfiles:Array<String>):Bool
	{
		var entries = check(path, extraProfiles);
		var failed = 0;

		for (entry in entries)
		{
			if (entry.ok) continue;
			failed++;
			if (!entry.installed) Log.warn(entry.name + " is not installed", "", true);
			else Log.warn(entry.name + " is at " + shorten(entry.current) + ", " + path + " wants " + shorten(entry.expected), "", true);
		}

		if (failed == 0) Log.success(entries.length + " libraries match " + path);
		return failed == 0;
	}

	public static function install(path:String = FILE, ?extraProfiles:Array<String>, only:Array<String> = null, onlyOutdated:Bool = true):Int
	{
		var count = 0;

		for (pkg in read(path, extraProfiles))
		{
			if (only != null && only.indexOf(pkg.name) == -1) continue;
			if (onlyOutdated && status(pkg).ok) continue;
			if (installPackage(pkg)) count++;
		}

		return count;
	}

	public static function installAll(path:String = FILE, ?extraProfiles:Array<String>, only:Array<String> = null,
			?options:PackageInstaller.PackageInstallOptions):Array<PackageInstaller.PackageInstallResult>
	{
		return PackageInstaller.install([for (pkg in read(path, extraProfiles)) if (only == null || only.indexOf(pkg.name) >= 0) pkg], options);
	}

	public static function installPackage(pkg:HxPKGPackage):Bool
	{
		var args:Array<String>;

		if (isGit(pkg))
		{
			var gitPath = Haxelib.getGitPath(pkg.name);
			if (gitPath != "" && pkg.branch != null && pkg.branch != "" && checkoutExisting(gitPath, pkg.branch)) return true;

			args = ["git", pkg.name, pkg.link];
			if (pkg.branch != null && pkg.branch != "") args.push(pkg.branch);
			if (pkg.dir != null && pkg.dir != "") args.push(pkg.dir);
		}
		else
		{
			args = ["install", pkg.name];
			if (pkg.version != null && pkg.version != "") args.push(pkg.version);
		}

		args.push("--always");
		args.push("--quiet");
		args.push("--skip-dependencies");

		return Haxelib.runCommand("", args, true, true) == 0;
	}

	public static function setBranch(name:String, branch:String, path:String = FILE, profile:String = DEFAULT_PROFILE):Bool
	{
		return update(path, profile, name, function(entry:Dynamic)
		{
			if (entry.link == null) return false;
			entry.branch = branch;
			return true;
		});
	}

	public static function setVersion(name:String, version:String, path:String = FILE, profile:String = DEFAULT_PROFILE):Bool
	{
		return update(path, profile, name, function(entry:Dynamic)
		{
			if (entry.link != null) return false;
			entry.version = version;
			return true;
		});
	}

	public static function lock(path:String = FILE):Array<String>
	{
		var changed = [];
		var all = readProfiles(path);

		for (profile => packages in all)
		{
			for (pkg in packages)
			{
				if (!isGit(pkg)) continue;
				var commit = Haxelib.getGitCommit(pkg.name);
				if (commit == "" || commit == pkg.branch) continue;
				pkg.branch = commit;
				if (changed.indexOf(pkg.name) == -1) changed.push(pkg.name);
			}
		}

		if (changed.length > 0) write(path, all);
		return changed;
	}

	public static function add(pkg:HxPKGPackage, path:String = FILE, profile:String = DEFAULT_PROFILE):Void
	{
		var all = readProfiles(path);
		var list = all.exists(profile) ? all.get(profile) : [];
		var index = indexOf(list, pkg.name);
		if (index >= 0) list[index] = pkg;
		else list.push(pkg);
		all.set(profile, list);
		write(path, all);
	}

	public static function removePackage(name:String, path:String = FILE, ?profile:String):Bool
	{
		var all = readProfiles(path);
		var removed = false;

		for (key => list in all)
		{
			if (profile != null && key != profile) continue;
			var index = indexOf(list, name);
			if (index < 0) continue;
			list.splice(index, 1);
			removed = true;
		}

		if (removed) write(path, all);
		return removed;
	}

	public static function fromHmm(hmmPath:String = "hmm.json", path:String = FILE):Int
	{
		var packages:Array<HxPKGPackage> = [];

		for (dependency in Hmm.read(hmmPath))
		{
			switch (dependency.type)
			{
				case "git":
					var pkg:HxPKGPackage = {name: dependency.name, link: dependency.url};
					if (dependency.ref != null) pkg.branch = dependency.ref;
					if (dependency.dir != null) pkg.dir = dependency.dir;
					packages.push(pkg);
				case "haxelib":
					var pkg:HxPKGPackage = {name: dependency.name};
					if (dependency.version != null) pkg.version = dependency.version;
					packages.push(pkg);
				default:
					Log.warn(dependency.name + " is a " + dependency.type + " dependency, which .hxpkg cannot hold", "", true);
			}
		}

		var all = FileSystem.exists(path) ? readProfiles(path) : new Map<String, Array<HxPKGPackage>>();
		all.set(DEFAULT_PROFILE, packages);
		write(path, all);
		return packages.length;
	}

	public static function write(path:String, profiles:Map<String, Array<HxPKGPackage>>):Void
	{
		var names = [for (name in profiles.keys()) name];
		names.sort(function(a, b) return a == DEFAULT_PROFILE ? -1 : (b == DEFAULT_PROFILE ? 1 : Reflect.compare(a, b)));
		if (names.indexOf(DEFAULT_PROFILE) == -1) names.unshift(DEFAULT_PROFILE);

		var data = [
			for (name in names)
				{
					profile: name,
					pkgs: [for (pkg in (profiles.exists(name) ? profiles.get(name) : [])) cleanPackage(pkg)]
				}
		];

		var indent = "\t";
		if (FileSystem.exists(path))
		{
			var match = ~/\n([ \t]+)\{/;
			if (match.match(File.getContent(path))) indent = match.matched(1);
		}

		File.saveContent(path, Json.stringify(data, null, indent) + "\n");
	}

	private static function cleanPackage(pkg:HxPKGPackage):Dynamic
	{
		var entry:Dynamic = {name: pkg.name};
		if (pkg.version != null && pkg.version != "") entry.version = pkg.version;
		if (pkg.link != null && pkg.link != "") entry.link = pkg.link;
		if (pkg.branch != null && pkg.branch != "") entry.branch = pkg.branch;
		if (pkg.dir != null && pkg.dir != "") entry.dir = pkg.dir;
		return entry;
	}

	private static function toPackage(entry:Dynamic):HxPKGPackage
	{
		var pkg:HxPKGPackage = {name: Std.string(entry.name)};
		if (entry.version != null) pkg.version = Std.string(entry.version);
		if (entry.link != null) pkg.link = Std.string(entry.link);
		if (entry.branch != null) pkg.branch = Std.string(entry.branch);
		if (entry.dir != null) pkg.dir = Std.string(entry.dir);
		return pkg;
	}

	private static function update(path:String, profile:String, name:String, change:Dynamic->Bool):Bool
	{
		var all = readProfiles(path);
		var list = all.get(profile);
		if (list == null) return false;

		for (pkg in list)
		{
			if (pkg.name != name) continue;
			if (!change(pkg)) return false;
			write(path, all);
			return true;
		}

		return false;
	}

	private static function indexOf(list:Array<HxPKGPackage>, name:String):Int
	{
		for (i in 0...list.length)
			if (list[i].name == name) return i;
		return -1;
	}

	private static function checkoutExisting(gitPath:String, ref:String):Bool
	{
		var check = StringTools.trim(Git.run(gitPath, ["rev-parse", "--verify", "--quiet", ref + "^{commit}"]));
		if (check == "")
		{
			System.runCommand(gitPath, "git", ["fetch", "--depth", "1", "origin", ref], true, true, false);
			check = StringTools.trim(Git.run(gitPath, ["rev-parse", "--verify", "--quiet", "FETCH_HEAD^{commit}"]));
			if (check == "") return false;
			return System.runCommand(gitPath, "git", ["checkout", "-f", "FETCH_HEAD"], true, true, false) == 0;
		}
		return System.runCommand(gitPath, "git", ["checkout", "-f", check], true, true, false) == 0;
	}

	private static function refMatches(name:String, ref:String, commit:String):Bool
	{
		if (StringTools.startsWith(commit, ref) || StringTools.startsWith(ref, commit)) return true;

		var gitPath = Haxelib.getGitPath(name);
		if (gitPath == "") return false;

		var resolved = StringTools.trim(Git.run(gitPath, ["rev-parse", "--verify", "--quiet", ref + "^{commit}"]));
		return resolved != "" && resolved == commit;
	}

	private static function shorten(value:String):String
	{
		if (value == null || value == "") return "(none)";
		return ~/^[0-9a-f]{40}$/.match(value) ? value.substr(0, 10) : value;
	}
}
