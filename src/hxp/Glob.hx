package hxp;

import sys.FileSystem;

class Glob
{
	private static var cache:Map<String, EReg> = new Map();

	public static function toEReg(pattern:String):EReg
	{
		var cached = cache.get(pattern);
		if (cached != null) return cached;

		var source = normalize(pattern);
		if (StringTools.startsWith(source, "./")) source = source.substr(2);
		if (StringTools.startsWith(source, "/")) source = source.substr(1);
		else if (source.indexOf("/") == -1 || StringTools.endsWith(source, "/") && source.indexOf("/") == source.length - 1) source = "**/" + source;
		if (StringTools.endsWith(source, "/")) source += "**";

		var result = new StringBuf();
		var braces = 0;
		var i = 0;

		while (i < source.length)
		{
			var char = source.charAt(i);

			switch (char)
			{
				case "*":
					if (source.charAt(i + 1) == "*")
					{
						var atStart = i == 0 || source.charAt(i - 1) == "/";
						if (atStart && source.charAt(i + 2) == "/")
						{
							result.add("(?:.*/)?");
							i += 3;
							continue;
						}

						result.add(".*");
						i += 2;
						continue;
					}

					result.add("[^/]*");
				case "?":
					result.add("[^/]");
				case "[":
					var end = source.indexOf("]", i + 1);
					if (end == -1)
					{
						result.add("\\[");
					}
					else
					{
						var body = source.substring(i + 1, end);
						if (StringTools.startsWith(body, "!")) body = "^" + body.substr(1);
						result.add("[" + StringTools.replace(body, "\\", "\\\\") + "]");
						i = end;
					}
				case "{":
					braces++;
					result.add("(?:");
				case "}":
					if (braces > 0)
					{
						braces--;
						result.add(")");
					}
					else
					{
						result.add("\\}");
					}
				case ",":
					result.add(braces > 0 ? "|" : ",");
				case "\\":
					i++;
					if (i < source.length) result.add(escape(source.charAt(i)));
				default:
					result.add(escape(char));
			}

			i++;
		}

		while (braces-- > 0)
			result.add(")");

		var ereg = new EReg("^" + result.toString() + "$", "");
		cache.set(pattern, ereg);
		return ereg;
	}

	public static function match(pattern:String, path:String):Bool
	{
		if (pattern == null || path == null) return false;
		if (StringTools.startsWith(pattern, "!")) return !match(pattern.substr(1), path);
		return toEReg(pattern).match(clean(path));
	}

	public static function matchAny(patterns:Array<String>, path:String):Bool
	{
		if (patterns == null || patterns.length == 0) return false;

		var value = clean(path);
		var matched = false;

		for (pattern in patterns)
		{
			if (pattern == null || pattern == "") continue;

			var negated = StringTools.startsWith(pattern, "!");
			if (negated == matched && toEReg(negated ? pattern.substr(1) : pattern).match(value)) matched = !negated;
		}

		return matched;
	}

	public static function filter(paths:Array<String>, patterns:Array<String>):Array<String>
	{
		return [for (path in paths) if (matchAny(patterns, path)) path];
	}

	public static function find(directory:String, patterns:Array<String>, ignore:Array<String> = null, relative:Bool = true):Array<String>
	{
		var result = [];
		if (directory == null || directory == "") directory = ".";
		if (!FileSystem.exists(directory) || !FileSystem.isDirectory(directory)) return result;

		var pending = [""];

		while (pending.length > 0)
		{
			var current = pending.shift();
			var absolute = current == "" ? directory : Path.join([directory, current]);
			var entries = FileSystem.readDirectory(absolute);
			entries.sort(function(a, b) return Reflect.compare(a, b));

			for (entry in entries)
			{
				var child = current == "" ? entry : current + "/" + entry;

				if (ignore != null && matchAny(ignore, child)) continue;

				if (FileSystem.isDirectory(Path.join([directory, child])))
				{
					if (ignore == null || !matchAny(ignore, child + "/")) pending.push(child);
					continue;
				}

				if (matchAny(patterns, child)) result.push(relative ? child : Path.join([directory, child]));
			}
		}

		return result;
	}

	public static function readIgnoreFile(path:String):Array<String>
	{
		if (!FileSystem.exists(path)) return [];

		var result = [];

		for (line in System.readText(path).split("\n"))
		{
			line = StringTools.trim(line);
			if (line == "" || StringTools.startsWith(line, "#")) continue;
			result.push(line);
		}

		return result;
	}

	public static function isPattern(value:String):Bool
	{
		return value != null && (value.indexOf("*") > -1 || value.indexOf("?") > -1 || value.indexOf("[") > -1 || value.indexOf("{") > -1);
	}

	private static function clean(path:String):String
	{
		var value = normalize(path);
		while (StringTools.startsWith(value, "./"))
			value = value.substr(2);
		return value;
	}

	private static function normalize(value:String):String
	{
		return StringTools.replace(value, "\\", "/");
	}

	private static function escape(char:String):String
	{
		return switch (char)
		{
			case ".", "+", "(", ")", "^", "$", "|", "]", "/": "\\" + char;
			default: char;
		}
	}
}
