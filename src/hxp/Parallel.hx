package hxp;

import sys.io.Process;

typedef ParallelCommand =
{
	var command:String;
	@:optional var args:Array<String>;
	@:optional var cwd:String;
	@:optional var name:String;
}

typedef ParallelResult =
{
	var name:String;
	var exitCode:Int;
	var output:String;
	var seconds:Float;
}

class Parallel
{
	public static var defaultJobs(get, never):Int;

	public static function run(commands:Array<ParallelCommand>, jobs:Int = 0, ?onDone:ParallelResult->Void):Array<ParallelResult>
	{
		return each(commands, execute, jobs, onDone);
	}

	public static function each<T, R>(items:Array<T>, task:T->R, jobs:Int = 0, ?onDone:R->Void):Array<R>
	{
		var limit = jobs > 0 ? jobs : defaultJobs;
		var results = new Array<R>();
		results.resize(items.length);

		#if target.threaded
		var mutex = new sys.thread.Mutex();
		var next = 0;
		var finished = new sys.thread.Lock();
		var workers = Std.int(Math.min(limit, items.length));
		var failure:Null<haxe.Exception> = null;

		for (w in 0...workers)
		{
			sys.thread.Thread.create(function()
			{
				while (true)
				{
					mutex.acquire();
					var index = next++;
					mutex.release();
					if (index >= items.length || failure != null) break;
					var problem:Null<haxe.Exception> = null;
					var result:Null<R> = null;
					try
					{
						result = task(items[index]);
					}
					catch (e:haxe.Exception)
					{
						problem = e;
					}

					mutex.acquire();
					if (problem == null)
					{
						results[index] = result;
						try
						{
							if (onDone != null) onDone(result);
						}
						catch (e:haxe.Exception)
						{
							problem = e;
						}
					}
					if (failure == null) failure = problem;
					mutex.release();
				}
				finished.release();
			});
		}

		for (w in 0...workers)
			finished.wait();
		if (failure != null) throw failure;
		#else
		for (i in 0...items.length)
		{
			results[i] = task(items[i]);
			if (onDone != null) onDone(results[i]);
		}
		#end

		return results;
	}

	public static function failed(results:Array<ParallelResult>):Array<ParallelResult>
	{
		return [for (result in results) if (result != null && result.exitCode != 0) result];
	}

	public static function execute(item:ParallelCommand):ParallelResult
	{
		var name = item.name != null ? item.name : item.command + (item.args != null && item.args.length > 0 ? " " + item.args.join(" ") : "");
		var start = haxe.Timer.stamp();
		try
		{
			var process = item.cwd != null ? runIn(item) : new Process(item.command, item.args == null ? [] : item.args, false);
			var output = process.stdout.readAll().toString();
			var errors = process.stderr.readAll().toString();
			var code = process.exitCode(true);
			process.close();
			return {name: name, exitCode: code, output: errors.length > 0 ? output + errors : output, seconds: haxe.Timer.stamp() - start};
		}
		catch (e:Dynamic)
		{
			return {name: name, exitCode: -1, output: Std.string(e), seconds: haxe.Timer.stamp() - start};
		}
	}

	static function runIn(item:ParallelCommand):Process
	{
		var args = item.args == null ? [] : item.args;
		if (System.hostPlatform == WINDOWS)
		{
			return new Process("cmd", ["/c", "cd", "/d", item.cwd, "&&", item.command].concat(args));
		}
		var quoted = [for (arg in [item.command].concat(args)) "'" + StringTools.replace(arg, "'", "'\\''") + "'"];
		return new Process("sh", ["-c", "cd '" + StringTools.replace(item.cwd, "'", "'\\''") + "' && " + quoted.join(" ")]);
	}

	static function get_defaultJobs():Int
	{
		var env = Std.parseInt(Sys.getEnv("HXP_JOBS"));
		if (env != null && env > 0) return env;
		return 4;
	}
}
