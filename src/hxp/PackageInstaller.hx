package hxp;

import hxp.HxPKG.HxPKGPackage;
import sys.FileSystem;
import sys.io.File;
import sys.io.Process;

typedef PackageInstallOptions =
{
	@:optional var jobs:Int;

	@:optional var attempts:Int;

	@:optional var skipSubmodules:Array<String>;

	@:optional var onDone:PackageInstallResult->Void;
}

typedef PackageInstallResult =
{
	var name:String;
	var ok:Bool;
	var changed:Bool;
	var message:String;
	var seconds:Float;
}

class PackageInstaller
{
	public static function install(packages:Array<HxPKGPackage>, ?options:PackageInstallOptions):Array<PackageInstallResult>
	{
		if (options == null) options = {};
		var repository = Haxelib.getRepositoryPath();
		var attempts = options.attempts != null && options.attempts > 0 ? options.attempts : 3;
		var skipped = options.skipSubmodules != null ? [for (name in options.skipSubmodules) name.toLowerCase()] : [];
		var jobs = options.jobs != null ? options.jobs : 0;
		if (jobs <= 0) jobs = Parallel.defaultJobs;

		return Parallel.each(packages, function(pkg)
		{
			var started = haxe.Timer.stamp();
			var result:PackageInstallResult = {name: pkg.name, ok: false, changed: false, message: "", seconds: 0};

			for (attempt in 1...attempts + 1)
			{
				try
				{
					result.changed = HxPKG.isGit(pkg) ? installGit(repository, pkg, skipped.indexOf(pkg.name.toLowerCase()) < 0) : installRelease(repository, pkg);
					result.ok = true;
					result.message = "";
					break;
				}
				catch (e:Dynamic)
				{
					result.message = StringTools.trim(Std.string(e));
					if (attempt < attempts) Sys.sleep(attempt * 2);
				}
			}

			result.seconds = haxe.Timer.stamp() - started;
			return result;
		}, jobs, options.onDone);
	}

	public static function isCurrent(folder:String, ref:Null<String>):Bool
	{
		var path = Path.combine(folder, "git");
		if (!FileSystem.exists(Path.combine(path, ".git"))) return false;
		var head = run(path, ["rev-parse", "HEAD"]);
		if (head.code != 0) return false;
		if (ref == null || ref == "") return true;
		return isCommit(ref) && StringTools.startsWith(head.output, ref);
	}

	private static function installGit(repository:String, pkg:HxPKGPackage, submodules:Bool):Bool
	{
		var folder = folderOf(repository, pkg.name);
		var path = Path.combine(folder, "git");
		var ref = pkg.branch != null && pkg.branch != "" ? pkg.branch : "HEAD";
		var changed = false;

		if (!isCurrent(folder, pkg.branch))
		{
			changed = true;
			if (run(path, ["rev-parse", "--git-dir"]).code != 0 || !FileSystem.exists(Path.combine(path, ".git")))
			{
				if (FileSystem.exists(folder)) System.removeDirectory(folder);
				createDirectory(path);
				need(path, ["init", "-q"]);
				need(path, ["remote", "add", "origin", pkg.link]);
			}
			else need(path, ["remote", "set-url", "origin", pkg.link]);

			if (run(path, ["fetch", "-q", "--depth", "1", "origin", ref]).code == 0)
			{
				need(path, ["-c", "advice.detachedHead=false", "checkout", "-q", "-f", "FETCH_HEAD"]);
			}
			else
			{
				need(path, ["fetch", "-q", "--tags", "origin"]);
				need(path, ["-c", "advice.detachedHead=false", "checkout", "-q", "-f", isCommit(ref) ? ref : "origin/" + ref]);
			}
		}

		if (submodules && FileSystem.exists(Path.combine(path, ".gitmodules")))
		{
			var state = run(path, ["submodule", "status"]);
			if (changed || state.code != 0 || ~/^[-+U]/m.match(state.output))
			{
				changed = true;
				if (run(path, ["submodule", "update", "-q", "--init", "--recursive", "--depth", "1", "--jobs", "4"]).code != 0)
					need(path, ["submodule", "update", "-q", "--init", "--recursive"]);
			}
		}

		var current = Path.combine(folder, ".current");
		var dev = Path.combine(folder, ".dev");
		if (pkg.dir != null && pkg.dir != "")
		{
			if (FileSystem.exists(current)) FileSystem.deleteFile(current);
			save(dev, Path.combine(FileSystem.fullPath(path), pkg.dir));
		}
		else
		{
			if (FileSystem.exists(dev)) FileSystem.deleteFile(dev);
			save(current, "git");
		}

		return changed;
	}

	private static function installRelease(repository:String, pkg:HxPKGPackage):Bool
	{
		var folder = folderOf(repository, pkg.name);
		var current = Path.combine(folder, ".current");
		if (FileSystem.exists(current))
		{
			var version = StringTools.trim(File.getContent(current));
			var installed = FileSystem.exists(Path.combine(folder, StringTools.replace(version, ".", ",")));
			if (installed && (pkg.version == null || pkg.version == "" || pkg.version == version)) return false;
		}

		var args = ["install", pkg.name];
		if (pkg.version != null && pkg.version != "") args.push(pkg.version);
		var result = execute("haxelib", args.concat(["--always", "--quiet", "--skip-dependencies"]));
		if (result.code != 0 || !FileSystem.exists(current)) throw result.output != "" ? result.output : 'haxelib could not install ${pkg.name}';
		return true;
	}

	private static function folderOf(repository:String, name:String):String
	{
		var wanted = StringTools.replace(name, ".", ",").toLowerCase();
		if (FileSystem.exists(repository))
		{
			for (entry in FileSystem.readDirectory(repository))
				if (entry.toLowerCase() == wanted) return Path.combine(repository, entry);
		}
		return Path.combine(repository, wanted);
	}

	private static function isCommit(ref:String):Bool
	{
		return ~/^[0-9a-f]{7,40}$/.match(ref);
	}

	private static function createDirectory(path:String):Void
	{
		if (!FileSystem.exists(path)) FileSystem.createDirectory(path);
	}

	private static function save(path:String, content:String):Void
	{
		if (!FileSystem.exists(path) || File.getContent(path) != content) File.saveContent(path, content);
	}

	private static function need(path:String, args:Array<String>):Void
	{
		var result = run(path, args);
		if (result.code != 0) throw result.output != "" ? result.output : "git " + args.join(" ") + " failed";
	}

	private static function run(path:String, args:Array<String>):{code:Int, output:String}
	{
		if (!FileSystem.exists(path)) return {code: -1, output: '$path does not exist'};
		return execute("git", ["-C", path].concat(args));
	}

	private static function execute(command:String, args:Array<String>):{code:Int, output:String}
	{
		var result = Parallel.execute({command: command, args: args});
		return {code: result.exitCode, output: StringTools.trim(result.output)};
	}
}
