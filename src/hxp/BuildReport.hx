package hxp;

import sys.FileSystem;

/**
	A short summary at the end of a build: how long each step took, what was made and how big it is,
	and what went wrong. Printed to the console and added to the CI job summary.

	```haxe
	var report = new BuildReport("Android release");
	report.step("compile", () -> System.exec("lime", ["build", "android"]));
	report.artifact("export/android/bin/app/build/outputs/apk/release/app-release.apk");
	report.finish();
	```
**/
class BuildReport
{
	public var title(default, null):String;
	public var steps(default, null):Array<{name:String, seconds:Float, ok:Bool}> = [];
	public var artifacts(default, null):Array<{path:String, bytes:Float, size:Null<PackageSize>}> = [];
	public var warnings(default, null):Array<String> = [];
	public var errors(default, null):Array<String> = [];

	/**
		Where the sizes of the last build are kept, to show how much they grew.
	**/
	public var historyPath:String = ".hxp-build-sizes.json";

	private var started:Float;

	public function new(title:String)
	{
		this.title = title;
		started = haxe.Timer.stamp();
	}

	/**
		Runs a step and records how long it took. A failing command or an exception marks the step as failed,
		and the hints from `ErrorHints` are added to the errors.
		@return Whether the step worked.
	**/
	public function step(name:String, task:Void->Dynamic):Bool
	{
		var start = haxe.Timer.stamp();
		var ok = true;

		try
		{
			var result:Dynamic = task();
			if (result != null && Reflect.hasField(result, "exitCode") && Reflect.field(result, "exitCode") != 0)
			{
				ok = false;
				var output = Std.string(Reflect.field(result, "stdout")) + "\n" + Std.string(Reflect.field(result, "stderr"));
				var hints = ErrorHints.explain(output);
				errors.push('$name failed (exit code ${Reflect.field(result, "exitCode")})');
				for (hint in hints)
					errors.push(hint);
			}
		}
		catch (e:Dynamic)
		{
			ok = false;
			errors.push('$name failed: $e');
			for (hint in ErrorHints.explain(Std.string(e)))
				errors.push(hint);
		}

		steps.push({name: name, seconds: haxe.Timer.stamp() - start, ok: ok});
		return ok;
	}

	/**
		Records a file made by the build. APK, AAB, IPA and zip files get a size breakdown.
	**/
	public function artifact(path:String):Void
	{
		if (!FileSystem.exists(path))
		{
			warnings.push('Expected output not found: $path');
			return;
		}

		var bytes:Float = FileSystem.isDirectory(path) ? System.getDirectorySize(path) : FileSystem.stat(path).size;
		var ext = Path.extension(path).toLowerCase();
		var size = ["apk", "aab", "ipa", "zip", "jar"].indexOf(ext) >= 0 ? PackageSize.read(path) : null;
		artifacts.push({path: path, bytes: bytes, size: size});
	}

	public function warn(message:String):Void
	{
		warnings.push(message);
	}

	public function error(message:String):Void
	{
		errors.push(message);
	}

	/**
		Whether every step worked and there were no errors.
	**/
	public function ok():Bool
	{
		return errors.length == 0;
	}

	/**
		Prints the report, writes it to the CI summary and keeps the sizes for next time.
	**/
	public function finish():Bool
	{
		var history:Dynamic = System.readJSON(historyPath, {});
		var total = haxe.Timer.stamp() - started;

		Log.println("");
		Log.info('$title: ${ok() ? "done" : "FAILED"} in ${formatSeconds(total)}');

		for (entry in steps)
			Log.println('  ${entry.ok ? "ok  " : "FAIL"} ${entry.name}: ${formatSeconds(entry.seconds)}');

		for (entry in artifacts)
		{
			var name = Path.withoutDirectory(entry.path);
			var previous:Null<Float> = Reflect.field(history, name);
			var growth = previous != null && previous > 0 ? '  ${difference(entry.bytes, previous)}' : "";
			Log.println('  $name: ${System.formatBytes(entry.bytes)}$growth');
			Reflect.setField(history, name, entry.bytes);
		}

		for (message in warnings)
			Log.println('  WARNING: $message');
		for (message in errors)
			Log.println('  ERROR: $message');

		if (artifacts.length > 0) System.writeJSON(history, historyPath);

		if (CI.active) CI.summary(toMarkdown());

		return ok();
	}

	/**
		The report as markdown.
	**/
	public function toMarkdown():String
	{
		var buffer = new StringBuf();
		buffer.add('## ${ok() ? ":white_check_mark:" : ":x:"} $title\n\n');

		if (steps.length > 0)
		{
			buffer.add("| Step | Time | |\n| --- | --- | --- |\n");
			for (entry in steps)
				buffer.add('| ${entry.name} | ${formatSeconds(entry.seconds)} | ${entry.ok ? ":white_check_mark:" : ":x:"} |\n');
			buffer.add("\n");
		}

		for (entry in artifacts)
		{
			if (entry.size != null) buffer.add(entry.size.toMarkdown() + "\n");
			else
				buffer.add('- ${Path.withoutDirectory(entry.path)}: ${System.formatBytes(entry.bytes)}\n');
		}

		for (message in errors)
			buffer.add('- :x: $message\n');
		for (message in warnings)
			buffer.add('- :warning: $message\n');

		return buffer.toString();
	}

	private static function difference(now:Float, before:Float):String
	{
		var change = now - before;
		if (Math.abs(change) < 1024) return "(same size)";
		var sign = change > 0 ? "+" : "-";
		return '($sign${System.formatBytes(Math.abs(change))})';
	}

	private static function formatSeconds(seconds:Float):String
	{
		if (seconds < 60) return '${Math.round(seconds * 10) / 10}s';
		return '${Std.int(seconds / 60)}m ${Std.int(seconds % 60)}s';
	}
}
