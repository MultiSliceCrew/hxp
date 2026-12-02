package hxp;

import haxe.Timer;

typedef TimingEntry =
{
	var name:String;
	var seconds:Float;
}

/**
	Measures how long the steps of a build take and prints a summary.

	```haxe
	Timings.step("assets", configureAssets);
	Timings.print();
	```
**/
class Timings
{
	public static var enabled:Bool = true;

	public static var entries(default, null):Array<TimingEntry> = [];

	private static var started:Map<String, Float> = new Map();

	public static function measure<T>(name:String, task:Void->T):T
	{
		if (!enabled) return task();
		var start = Timer.stamp();
		var result = task();
		add(name, Timer.stamp() - start);
		return result;
	}

	/**
		Runs a step that returns nothing and records how long it took.
	**/
	public static function step(name:String, task:Void->Void):Void
	{
		if (!enabled)
		{
			task();
			return;
		}
		var start = Timer.stamp();
		task();
		add(name, Timer.stamp() - start);
	}

	public static function begin(name:String):Void
	{
		started.set(name, Timer.stamp());
	}

	public static function end(name:String):Float
	{
		if (!started.exists(name)) return 0;
		var seconds = Timer.stamp() - started.get(name);
		started.remove(name);
		add(name, seconds);
		return seconds;
	}

	public static function add(name:String, seconds:Float):Void
	{
		if (!enabled) return;
		for (entry in entries)
		{
			if (entry.name == name)
			{
				entry.seconds += seconds;
				return;
			}
		}
		entries.push({name: name, seconds: seconds});
	}

	public static function total():Float
	{
		var sum = 0.0;
		for (entry in entries)
			sum += entry.seconds;
		return sum;
	}

	/**
		Prints the steps from the slowest to the fastest, with their share of the total.
	**/
	public static function print(title:String = "Timings"):Void
	{
		if (!enabled || entries.length == 0) return;
		var sorted = entries.copy();
		sorted.sort((a, b) -> a.seconds > b.seconds ? -1 : (a.seconds < b.seconds ? 1 : 0));
		var width = 0;
		for (entry in sorted)
			if (entry.name.length > width) width = entry.name.length;
		var sum = total();
		Log.info('$title (${format(sum)}):');
		for (entry in sorted)
		{
			var share = sum > 0 ? Math.round(entry.seconds / sum * 100) : 0;
			Log.info('  ${StringTools.rpad(entry.name, " ", width)}  ${StringTools.lpad(format(entry.seconds), " ", 8)}  ${StringTools.lpad(share + "%", " ", 4)}');
		}
	}

	public static function reset():Void
	{
		entries = [];
		started.clear();
	}

	private static function format(seconds:Float):String
	{
		if (seconds < 1) return Math.round(seconds * 1000) + " ms";
		return (Math.round(seconds * 100) / 100) + " s";
	}
}
