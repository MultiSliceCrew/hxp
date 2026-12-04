package hxp;

import sys.FileSystem;
import sys.io.File;

class Env
{
	public static function parse(text:String):Map<String, String>
	{
		var result = new Map<String, String>();
		var literal = new Map<String, Bool>();
		if (text == null) return result;

		var lines = StringTools.replace(text, "\r\n", "\n").split("\n");
		var i = 0;
		while (i < lines.length)
		{
			var line = StringTools.trim(lines[i]);
			i++;
			if (line.length == 0 || StringTools.startsWith(line, "#")) continue;
			if (StringTools.startsWith(line, "export ")) line = StringTools.trim(line.substr(7));

			var index = line.indexOf("=");
			if (index <= 0) continue;

			var key = StringTools.trim(line.substr(0, index));
			var value = StringTools.trim(line.substr(index + 1));
			if (!isValidKey(key)) continue;

			if (value.length > 0 && (value.charAt(0) == '"' || value.charAt(0) == "'"))
			{
				var quote = value.charAt(0);
				var body = value.substr(1);
				while (body.indexOf(quote) < 0 && i < lines.length)
				{
					body += "\n" + lines[i];
					i++;
				}
				var end = body.indexOf(quote);
				value = end >= 0 ? body.substr(0, end) : body;
				if (quote == '"')
				{
					value = unescape(value);
					literal.remove(key);
				}
				else
					literal.set(key, true);
			}
			else
			{
				var comment = value.indexOf(" #");
				if (comment >= 0) value = StringTools.trim(value.substr(0, comment));
				literal.remove(key);
			}

			result.set(key, value);
		}

		for (key in result.keys())
		{
			if (!literal.exists(key)) result.set(key, expand(result.get(key), result));
		}

		return result;
	}

	public static function load(path:String = ".env"):Map<String, String>
	{
		if (path == null || !FileSystem.exists(path) || FileSystem.isDirectory(path)) return new Map();
		return parse(File.getContent(path));
	}

	public static function loadAll(paths:Array<String>):Map<String, String>
	{
		var result = new Map<String, String>();
		for (path in paths)
		{
			for (key => value in load(path))
				result.set(key, value);
		}
		return result;
	}

	public static function apply(values:Map<String, String>, overwrite:Bool = false):Int
	{
		var count = 0;
		for (key => value in values)
		{
			if (!overwrite && Sys.getEnv(key) != null) continue;
			Sys.putEnv(key, value);
			count++;
		}
		return count;
	}

	public static function get(name:String, defaultValue:String = null, ?values:Map<String, String>):String
	{
		var value = Sys.getEnv(name);
		if ((value == null || value.length == 0) && values != null) value = values.get(name);
		return value == null || value.length == 0 ? defaultValue : value;
	}

	public static function bool(name:String, defaultValue:Bool = false, ?values:Map<String, String>):Bool
	{
		var value = get(name, null, values);
		if (value == null) return defaultValue;
		return switch (value.toLowerCase())
		{
			case "1", "true", "yes", "on": true;
			case "0", "false", "no", "off": false;
			default: defaultValue;
		}
	}

	public static function int(name:String, defaultValue:Int = 0, ?values:Map<String, String>):Int
	{
		var value = Std.parseInt(get(name, "", values));
		return value == null ? defaultValue : value;
	}

	public static function float(name:String, defaultValue:Float = 0, ?values:Map<String, String>):Float
	{
		var value = Std.parseFloat(get(name, "", values));
		return Math.isNaN(value) ? defaultValue : value;
	}

	public static function list(name:String, separator:String = ",", ?values:Map<String, String>):Array<String>
	{
		var value = get(name, "", values);
		return [for (part in value.split(separator)) if (StringTools.trim(part).length > 0) StringTools.trim(part)];
	}

	public static function require(names:Array<String>, ?values:Map<String, String>):Array<String>
	{
		return [for (name in names) if (get(name, null, values) == null) name];
	}

	public static function expand(value:String, ?values:Map<String, String>):String
	{
		if (value == null || value.indexOf("$") < 0) return value;
		var pattern = ~/\$\{([A-Za-z_][A-Za-z0-9_]*)(:-([^}]*))?\}|\$([A-Za-z_][A-Za-z0-9_]*)/g;
		return pattern.map(value, function(reg)
		{
			var name = reg.matched(1) != null ? reg.matched(1) : reg.matched(4);
			var fallback = reg.matched(1) != null ? reg.matched(3) : null;
			var found = values != null && values.exists(name) ? values.get(name) : Sys.getEnv(name);
			if (found == null || found.length == 0) return fallback == null ? "" : fallback;
			return found;
		});
	}

	static function isValidKey(key:String):Bool
	{
		return ~/^[A-Za-z_][A-Za-z0-9_.-]*$/.match(key);
	}

	static function unescape(value:String):String
	{
		var buffer = new StringBuf();
		var i = 0;
		while (i < value.length)
		{
			var char = value.charAt(i);
			if (char == "\\" && i + 1 < value.length)
			{
				var next = value.charAt(i + 1);
				buffer.add(switch (next)
				{
					case "n": "\n";
					case "t": "\t";
					case "r": "\r";
					default: next;
				});
				i += 2;
				continue;
			}
			buffer.add(char);
			i++;
		}
		return buffer.toString();
	}
}
