package hxp;

typedef TaskInfo =
{
	var name:String;
	var description:String;
	var depends:Array<String>;
	var inputs:Array<String>;
	var run:Void->Void;
}

typedef TaskResult =
{
	var name:String;
	var skipped:Bool;
	var seconds:Float;
}

class Tasks
{
	public static var cache:Cache = null;
	public static var quiet:Bool = false;
	public static var results(default, null):Array<TaskResult> = [];

	private static var tasks:Map<String, TaskInfo> = new Map();
	private static var names:Array<String> = [];

	public static function add(name:String, run:Void->Void, depends:Array<String> = null, description:String = "", inputs:Array<String> = null):Void
	{
		if (!tasks.exists(name)) names.push(name);

		tasks.set(name, {
			name: name,
			description: description,
			depends: depends != null ? depends : [],
			inputs: inputs != null ? inputs : [],
			run: run
		});
	}

	public static function alias(name:String, depends:Array<String>, description:String = ""):Void
	{
		add(name, null, depends, description);
	}

	public static function remove(name:String):Bool
	{
		names.remove(name);
		return tasks.remove(name);
	}

	public static function exists(name:String):Bool
	{
		return tasks.exists(name);
	}

	public static function get(name:String):Null<TaskInfo>
	{
		return tasks.get(name);
	}

	public static function list():Array<TaskInfo>
	{
		return [for (name in names) tasks.get(name)];
	}

	public static function order(targets:Array<String>):Array<String>
	{
		var result = [];
		var visiting = new Map<String, Bool>();
		var done = new Map<String, Bool>();

		function visit(name:String, chain:Array<String>):Void
		{
			if (done.exists(name)) return;

			if (visiting.exists(name))
			{
				throw "Task cycle: " + chain.concat([name]).join(" -> ");
			}

			var task = tasks.get(name);
			if (task == null)
			{
				throw "Unknown task \"" + name + "\"" + (chain.length > 0 ? " (needed by " + chain[chain.length - 1] + ")" : "");
			}

			visiting.set(name, true);

			for (dependency in task.depends)
				visit(dependency, chain.concat([name]));

			visiting.remove(name);
			done.set(name, true);
			result.push(name);
		}

		for (target in targets)
			visit(target, []);

		return result;
	}

	public static function run(targets:Array<String>, force:Bool = false):Array<String>
	{
		var executed = [];
		results = [];

		for (name in order(targets))
		{
			var task = tasks.get(name);
			if (task.run == null) continue;

			var files = task.inputs.length > 0 ? Glob.find(".", task.inputs) : [];
			var tracked = cache != null && task.inputs.length > 0;

			if (tracked && !force && !cache.changed("task:" + name, files))
			{
				if (!quiet) Log.info("Skipping " + name + " (up to date)");
				results.push({name: name, skipped: true, seconds: 0});
				continue;
			}

			if (!quiet) Log.section(name);

			var start = haxe.Timer.stamp();
			task.run();
			var seconds = haxe.Timer.stamp() - start;

			if (tracked)
			{
				cache.update("task:" + name, files);
				cache.save();
			}

			results.push({name: name, skipped: false, seconds: seconds});
			executed.push(name);

			if (!quiet) Log.success(name + " (" + formatSeconds(seconds) + ")");
		}

		return executed;
	}

	public static function runFromArgs(args:Array<String>, defaultTask:String = null, force:Bool = false):Array<String>
	{
		var targets = [for (arg in args) if (arg != "" && !StringTools.startsWith(arg, "-")) arg];
		if (args.indexOf("--force") > -1 || args.indexOf("-f") > -1) force = true;

		if (targets.length == 0)
		{
			if (defaultTask == null)
			{
				printList();
				return [];
			}

			targets = [defaultTask];
		}

		if (targets.length == 1 && (targets[0] == "tasks" || targets[0] == "list") && !tasks.exists(targets[0]))
		{
			printList();
			return [];
		}

		return run(targets, force);
	}

	public static function printList():Void
	{
		var width = 0;
		for (name in names)
			if (name.length > width) width = name.length;

		Log.println("Tasks:");

		for (name in names)
		{
			var task = tasks.get(name);
			var line = "  " + StringTools.rpad(name, " ", width + 2) + task.description;
			if (task.depends.length > 0) line += (task.description != "" ? " " : "") + "[" + task.depends.join(", ") + "]";
			Log.println(line);
		}
	}

	public static function clear():Void
	{
		tasks = new Map();
		names = [];
		results = [];
	}

	private static function formatSeconds(seconds:Float):String
	{
		if (seconds < 1) return Math.round(seconds * 1000) + "ms";
		if (seconds < 60) return (Math.round(seconds * 100) / 100) + "s";
		return Std.int(seconds / 60) + "m " + Std.int(seconds % 60) + "s";
	}
}
