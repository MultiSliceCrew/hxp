package hxp;

import sys.FileSystem;
import sys.io.Process;

class Git
{
	public static var command:String = "git";

	private static var _available:Null<Bool>;

	public static function isAvailable():Bool
	{
		if (_available == null)
		{
			_available = System.commandExists(command);
		}

		return _available;
	}

	public static function isRepository(path:String = null):Bool
	{
		if (path == null || path == "") path = Sys.getCwd();
		if (!FileSystem.exists(path)) return false;
		return run(path, ["rev-parse", "--is-inside-work-tree"]) == "true";
	}

	public static function getRoot(path:String = null):String
	{
		return run(path, ["rev-parse", "--show-toplevel"]);
	}

	public static function getCommitHash(path:String = null, short:Bool = false):String
	{
		return run(path, short ? ["rev-parse", "--short", "HEAD"] : ["rev-parse", "HEAD"]);
	}

	public static function getBranch(path:String = null):String
	{
		var branch = run(path, ["rev-parse", "--abbrev-ref", "HEAD"]);
		return branch == "HEAD" ? "" : branch;
	}

	public static function getTag(path:String = null):String
	{
		return run(path, ["describe", "--tags", "--exact-match"]);
	}

	public static function describe(path:String = null):String
	{
		return run(path, ["describe", "--tags", "--always", "--dirty"]);
	}

	public static function hasLocalChanges(path:String = null):Bool
	{
		return run(path, ["status", "--porcelain"]).length > 0;
	}

	public static function getChangedFiles(path:String = null):Array<String>
	{
		var result = [];

		for (line in rawStatus(path).split("\n"))
		{
			if (line.length > 3) result.push(StringTools.trim(line.substr(3)));
		}

		return result;
	}

	public static function getCommitCount(path:String = null):Int
	{
		var value = Std.parseInt(run(path, ["rev-list", "--count", "HEAD"]));
		return value == null ? 0 : value;
	}

	public static function getCommitDate(path:String = null):String
	{
		return run(path, ["log", "-1", "--format=%cI"]);
	}

	public static function getCommitMessage(path:String = null):String
	{
		return run(path, ["log", "-1", "--format=%s"]);
	}

	public static function getRemotes(path:String = null):Array<String>
	{
		return lines(run(path, ["remote"]));
	}

	public static function getDefaultRemote(path:String = null):String
	{
		var upstream = run(path, ["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{u}"]);
		var index = upstream.indexOf("/");
		if (index > 0) return upstream.substr(0, index);

		var remotes = getRemotes(path);
		if (remotes.indexOf("origin") > -1) return "origin";
		return remotes.length > 0 ? remotes[0] : "";
	}

	public static function getRemoteURL(path:String = null, remote:String = null):String
	{
		if (remote == null || remote == "") remote = getDefaultRemote(path);
		if (remote == "") return "";
		return run(path, ["remote", "get-url", remote]);
	}

	public static function getWebURL(path:String = null, remote:String = null):String
	{
		var url = getRemoteURL(path, remote);
		if (url == "") return "";

		if (StringTools.startsWith(url, "git@"))
		{
			var separator = url.indexOf(":");
			if (separator > -1) url = "https://" + url.substring(4, separator) + "/" + url.substr(separator + 1);
		}

		if (StringTools.endsWith(url, ".git")) url = url.substr(0, url.length - 4);
		return url;
	}

	public static function run(path:String, args:Array<String>):String
	{
		if (!isAvailable()) return "";
		if (path == null || path == "") path = Sys.getCwd();
		if (!FileSystem.exists(path)) return "";

		try
		{
			var process = new Process(command, ["-C", path].concat(args));
			var output = process.stdout.readAll().toString();
			process.stderr.readAll();
			var code = process.exitCode(true);
			process.close();
			return code == 0 ? StringTools.trim(output) : "";
		}
		catch (e:Dynamic)
		{
			return "";
		}
	}

	private static function rawStatus(path:String):String
	{
		if (!isAvailable()) return "";
		if (path == null || path == "") path = Sys.getCwd();
		if (!FileSystem.exists(path)) return "";

		try
		{
			var process = new Process(command, ["-C", path, "status", "--porcelain"]);
			var output = process.stdout.readAll().toString();
			process.stderr.readAll();
			var code = process.exitCode(true);
			process.close();
			return code == 0 ? output : "";
		}
		catch (e:Dynamic)
		{
			return "";
		}
	}

	private static function lines(value:String):Array<String>
	{
		var result = [];

		for (line in value.split("\n"))
		{
			var trimmed = StringTools.trim(line);
			if (trimmed.length > 0) result.push(trimmed);
		}

		return result;
	}
}
