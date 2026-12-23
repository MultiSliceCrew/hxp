package;

import hxp.Log;
import hxp.Haxelib;
import hxp.Path;
import hxp.System;
import sys.io.File;
import sys.FileSystem;

class MainScript
{
	private static var version:String;

	public static function main()
	{
		var arguments = Sys.args();

		var words = [];
		var otherArguments = [];
		var command = null;
		var scriptFile = null;

		version = Haxelib.getPathVersion("");
		if (version == null) version = "0.0.0";

		handleLastArgument(arguments);

		for (argument in arguments)
		{
			if (argument == "-v" || argument == "-verbose")
			{
				Log.verbose = true;
			}
			else if (argument == "-nocolor")
			{
				Log.enableColor = false;
			}
			else if (argument == "-version" || argument == "--version")
			{
				Log.println(version);
				return;
			}
			else if (argument == "--install-hxp-alias")
			{
				installHXPAlias();
				otherArguments.push(argument);
			}
			else if (!StringTools.startsWith(argument, "-"))
			{
				words.push(argument);
			}
			else
			{
				otherArguments.push(argument);
			}
		}

		if (words.length > 0)
		{
			var firstArgument = words.shift();
			var fileExists = false;

			try
			{
				if (FileSystem.exists(firstArgument)) fileExists = true;
			}
			catch (e:Dynamic) {}

			if (fileExists)
			{
				if (FileSystem.isDirectory(firstArgument))
				{
					scriptFile = findScriptFile(firstArgument);
				}
				else
				{
					scriptFile = firstArgument;
				}

				if (scriptFile != null)
				{
					if (words.length > 0)
					{
						command = words.shift();
					}
				}
			}

			if (scriptFile == null) command = firstArgument;
		}

		if (scriptFile == null && command == "pkg" && FileSystem.exists(hxp.HxPKG.FILE))
		{
			runPackageCommand(words, otherArguments);
			return;
		}

		if (scriptFile == null && command == "size" && words.length > 0 && FileSystem.exists(words[0]))
		{
			runToolCommand(command, words);
			return;
		}

		if (scriptFile == null)
		{
			scriptFile = findScriptFile(Sys.getCwd(), command);
		}

		if (scriptFile == null && command == "pkg")
		{
			runPackageCommand(words, otherArguments);
			return;
		}

		if (scriptFile == null && ["assets", "size", "doctor", "explain"].indexOf(command) >= 0)
		{
			runToolCommand(command, words);
			return;
		}

		if (scriptFile == null && command == "init")
		{
			createScript(words.length > 0 ? words[0] : "script.hxp");
			return;
		}

		if (scriptFile == null)
		{
			if (command == "help"
				|| otherArguments.indexOf("-h") != -1
				|| otherArguments.indexOf("-help") != -1
				|| otherArguments.indexOf("--help") != -1)
			{
				displayHelp();
				return;
			}
			else if (otherArguments.indexOf("--install-hxp-alias") > -1)
			{
				return;
			}
			else
			{
				if (Log.verbose) displayInfo();
				Log.error("No valid script file found");
			}
		}

		if (Log.verbose) displayInfo();
		executeScript(scriptFile, command, words.concat(otherArguments));
	}

	private static function runToolCommand(command:String, words:Array<String>):Void
	{
		switch (command)
		{
			case "assets":
				var action = words.length > 0 ? words.shift() : "check";
				var folder = words.length > 0 ? words[0] : "assets";
				switch (action)
				{
					case "check":
						var report = hxp.AssetTools.check(folder);
						report.print();
						if (report.errors.length > 0) Sys.exit(1);
					case "optimize":
						var saved = hxp.AssetTools.optimizeImages(folder);
						Log.info("Saved " + System.formatBytes(saved));
					case "manifest":
						var output = words.length > 1 ? words[1] : "manifest.json";
						Log.info(hxp.AssetTools.writeManifest(folder, output) + " files listed in " + output);
					case "pack":
						var output = words.length > 1 ? words[1] : "assets.zip";
						Log.info(hxp.AssetTools.pack(folder, output) + " files packed into " + output);
					default:
						Log.error("Usage: hxp assets <check|optimize|manifest|pack> [folder] [output]");
				}

			case "size":
				if (words.length == 0) Log.error("Usage: hxp size <file.apk|file.aab|file.ipa|file.so> [older file]");
				if (Path.extension(words[0]) == "so")
				{
					var library = hxp.NativeLibrary.read(words[0]);
					library.print();
					for (line in library.advice())
						Log.info(line);
					return;
				}
				var size = hxp.PackageSize.read(words[0]);
				size.print();
				if (words.length > 1) Log.info("Change: " + size.compare(hxp.PackageSize.read(words[1])));

			case "doctor":
				var target = words.length > 0 ? words[0] : "android";
				var problems = target == "ios" ? hxp.AppleTools.check() : hxp.AndroidTools.check();
				if (problems.length == 0)
				{
					Log.info("Everything needed for " + target + " builds was found.");
					if (target != "ios")
					{
						Log.info("SDK: " + hxp.AndroidTools.findSDK());
						Log.info("NDK: " + hxp.AndroidTools.findNDK());
						Log.info("Java: " + hxp.AndroidTools.javaVersion());
					}
				}
				else
				{
					for (problem in problems)
						Log.println("  - " + problem);
					Sys.exit(1);
				}

			case "explain":
				var text = words.length > 0 && sys.FileSystem.exists(words[0]) ? sys.io.File.getContent(words[0]) : Sys.stdin().readAll().toString();
				if (hxp.ErrorHints.print(text) == 0) Log.info("No known errors found.");
		}
	}

	private static function optionValue(arguments:Array<String>, name:String):Null<String>
	{
		for (argument in arguments)
			if (StringTools.startsWith(argument, '--$name=')) return argument.substr(name.length + 3);
		return null;
	}

	private static function installPackages(path:String, profiles:Array<String>, words:Array<String>, arguments:Array<String>):Void
	{
		var jobs = optionValue(arguments, "jobs");
		var attempts = optionValue(arguments, "attempts");
		var skip = optionValue(arguments, "skip-submodules");
		var results = hxp.HxPKG.installAll(path, profiles, words.length > 0 ? words : null, {
			jobs: jobs != null ? Std.parseInt(jobs) : 8,
			attempts: attempts != null ? Std.parseInt(attempts) : 3,
			skipSubmodules: skip != null ? skip.split(",") : [],
			onDone: function(result)
			{
				if (!result.ok) Log.println("  \x1b[31m" + result.name + "\x1b[0m failed: " + result.message);
				else if (result.changed) Log.println("  " + result.name + " (" + Math.round(result.seconds * 10) / 10 + "s)");
			}
		});
		var changed = [for (result in results) if (result.changed) result].length;
		var failed = [for (result in results) if (!result.ok) result.name];
		if (failed.length > 0)
		{
			Log.warn("Could not install " + failed.join(", "), "", true);
			Sys.exit(1);
		}
		Log.success("Installed " + changed + " libraries, " + (results.length - changed) + " were ready");
	}

	private static function runPackageCommand(words:Array<String>, arguments:Array<String>):Void
	{
		var action = words.length > 0 ? words.shift() : "check";
		var path = hxp.HxPKG.FILE;
		var profiles = [for (word in words) if (StringTools.startsWith(word, "+")) word.substr(1)];
		words = [for (word in words) if (!StringTools.startsWith(word, "+")) word];

		switch (action)
		{
			case "check":
				if (!hxp.HxPKG.report(path, profiles)) Sys.exit(1);
			case "install":
				installPackages(path, profiles, words, arguments);
			case "lock":
				var changed = hxp.HxPKG.lock(path);
				Log.success(changed.length == 0 ? path + " already matches the installed commits" : "Locked " + changed.join(", "));
			case "set":
				if (words.length < 2) Log.error("Usage: hxp pkg set <name> <branch or version>");
				var pkg = hxp.HxPKG.get(words[0], path);
				if (pkg == null) Log.error(words[0] + " is not in " + path);
				var done = hxp.HxPKG.isGit(pkg) ? hxp.HxPKG.setBranch(words[0], words[1], path) : hxp.HxPKG.setVersion(words[0], words[1], path);
				if (done) Log.success(words[0] + " set to " + words[1]);
			case "from-hmm":
				var count = hxp.HxPKG.fromHmm(words.length > 0 ? words[0] : "hmm.json", path);
				Log.success("Wrote " + count + " packages to " + path);
			case "list":
				for (pkg in hxp.HxPKG.read(path, profiles))
					Log.println(pkg.name + " " + (hxp.HxPKG.isGit(pkg) ? pkg.link + " " + (pkg.branch != null ? pkg.branch : "") : (pkg.version != null ? pkg.version : "latest")));
			default:
				Log.error("Usage: hxp pkg <check|install|lock|set|from-hmm|list> [+profile]");
		}
	}

	private static function createScript(path:String):Void
	{
		if (Path.extension(path) == "") path += ".hxp";

		if (FileSystem.exists(path))
		{
			Log.error("\"" + path + "\" already exists");
			return;
		}

		var className = Path.withoutExtension(Path.withoutDirectory(path));
		className = className.substr(0, 1).toUpperCase() + className.substr(1);

		var lines = [
			"import hxp.*;",
			"",
			"class " + className + " extends Script",
			"{",
			"\tpublic function new()",
			"\t{",
			"\t\tsuper();",
			"",
			"\t\tswitch (command)",
			"\t\t{",
			"\t\t\tcase \"build\":",
			"\t\t\t\tbuild();",
			"\t\t\tdefault:",
			"\t\t\t\tLog.info(\"Commands: build\");",
			"\t\t}",
			"\t}",
			"",
			"\tfunction build():Void",
			"\t{",
			"\t\tLog.section(\"Build\");",
			"\t\tLog.success(\"Done\");",
			"\t}",
			"}",
			""
		];

		System.writeText(lines.join("\n"), path);
		Log.success("Created " + path);
	}

	private static function displayHelp(command:String = null):Void
	{
		displayInfo(true);

		Log.println("");
		Log.println(" "
			+ Log.accentColor
			+ "Usage:\x1b[0m \x1b[1mhxp\x1b[0m \x1b[3;37m(script) (command)\x1b[0m \x1b[3;37m[arguments...]\x1b[0m");

		Log.println("");
		Log.println(" " + Log.accentColor + "Flags:" + Log.resetColor);
		Log.println("");

		Log.println("  \x1b[1m-v\x1b[0;3m/\x1b[0m\x1b[1m-verbose\x1b[0m -- Print additional information (when available)");
		Log.println("  \x1b[1m-h\x1b[0m/\x1b[0m\x1b[1m-help\x1b[0m -- Display help information (if available)");
		Log.println("  \x1b[1m-nocolor\x1b[0m -- Disable ANSI format codes in output");

		Log.println("");
		Log.println(" " + Log.accentColor + "Options:" + Log.resetColor);
		Log.println("");

		Log.println("  \x1b[1m--install-hxp-alias\x1b[0m -- Installs the 'hxp' command alias");
		Log.println("  \x1b[1m--version\x1b[0m -- Prints the hxp version");

		Log.println("");
		Log.println(" " + Log.accentColor + "Commands:" + Log.resetColor);
		Log.println("");

		Log.println("  \x1b[1minit\x1b[0m \x1b[3;37m[file]\x1b[0m -- Creates a new script, script.hxp by default");
		Log.println("  \x1b[1mpkg\x1b[0m \x1b[3;37m<check|install|lock|set|from-hmm|list>\x1b[0m -- Manages .hxpkg packages. install takes --jobs=8, --attempts=3 and --skip-submodules=lime");
		Log.println("  \x1b[1massets\x1b[0m \x1b[3;37m<check|optimize|manifest|pack> [folder]\x1b[0m -- Checks, optimizes and packs assets");
		Log.println("  \x1b[1msize\x1b[0m \x1b[3;37m<file> [older file]\x1b[0m -- Shows what takes space in an APK, AAB, IPA or .so and what can be smaller");
		Log.println("  \x1b[1mdoctor\x1b[0m \x1b[3;37m[android|ios]\x1b[0m -- Checks the SDK, NDK, Java or Xcode");
		Log.println("  \x1b[1mexplain\x1b[0m \x1b[3;37m[log file]\x1b[0m -- Explains common build errors in a log");
	}

	private static function displayInfo(showLogo:Bool = false, showHint:Bool = false):Void
	{
		if (System.hostPlatform == WINDOWS)
		{
			Log.println("");
		}

		if (showLogo)
		{
			Log.println("\x1b[36;1m ,dPb,                              \x1b[0m");
			Log.println("\x1b[36;1m IP`Yb                              \x1b[0m");
			Log.println("\x1b[36;1m I8 8I                              \x1b[0m");
			Log.println("\x1b[36;1m I8 8'                              \x1b[0m");
			Log.println("\x1b[36;1m I8d8Pgg,       ,gg,   ,gg gg,gggg,   \x1b[0m");
			Log.println("\x1b[36;1m I8dP\" \"8I    d8\"\"8b,dP\"  I8P\"  \"Yb  \x1b[0m");
			Log.println("\x1b[36;1m I8P    I8   dP   ,88\"    I8'    ,8i \x1b[0m");
			Log.println("\x1b[36;1m,d8     I8,,dP  ,dP\"Y8,  ,I8 _  ,d8' \x1b[0m");
			Log.println("\x1b[36;1md8P     `Y88\"  dP\"   \"Y88PI8 YY88P\x1b[0m");
			Log.println("\x1b[36;1m                          I8         \x1b[0m");
			Log.println("\x1b[36;1m                          I8         \x1b[0m");
			Log.println("");
			Log.println("\x1b[1mHXP Command-Line Tools\x1b[0;1m (" + getToolsVersion() + ")\x1b[0m");
		}
		else
		{
			Log.println("\x1b[36;1mHXP Command-Line Tools (" + getToolsVersion() + ")\x1b[0m");
		}

		if (showHint)
		{
			var commandName = "hxp";
			Log.println("Use \x1b[3mhxp help\x1b[0m for instructions");
		}
	}

	private static function executeScript(path:String, command:String, arguments:Array<String>):Void
	{
		Log.info("", Log.accentColor + "Executing script: " + path + Log.resetColor);

		var dir = Path.directory(path);
		var file = Path.withoutDirectory(path);
		var className = Path.withoutExtension(file);
		className = className.substr(0, 1).toUpperCase() + className.substr(1);

		var version = "0.0.0";
		var buildArgs = [
			className,
			/*"-main", "hxp.Script",*/
			"-D",
			"hxp=" + version,
			"-cp",
			Path.combine(Haxelib.getPath(new Haxelib("hxp")), "src")
		];
		var runArgs = ["hxp.Script", (command == null || command == "") ? "default" : command];
		runArgs = runArgs.concat(arguments);

		if (Log.verbose) runArgs.push("-verbose");
		if (!Log.enableColor) runArgs.push("-nocolor");

		runArgs.push(className);
		runArgs.push(Sys.getCwd());

		System.runScript(path, buildArgs, runArgs, dir);
	}

	private static function findScriptFile(path:String, command:String = null):String
	{
		if (command != null && FileSystem.exists(Path.combine(path, command + ".hxp")))
		{
			return Path.combine(path, command + ".hxp");
		}
		else if (command != null && FileSystem.exists(Path.combine(path, command + ".hx")))
		{
			return Path.combine(path, command + ".hx");
		}
		else if (command == null && FileSystem.exists(Path.combine(path, "default.hxp")))
		{
			return Path.combine(path, "default.hxp");
		}
		else if (command == null && FileSystem.exists(Path.combine(path, "default.hx")))
		{
			return Path.combine(path, "default.hx");
		}
		else if (FileSystem.exists(Path.combine(path, "script.hxp")))
		{
			return Path.combine(path, "script.hxp");
		}
		else if (FileSystem.exists(Path.combine(path, "script.hx")))
		{
			return Path.combine(path, "script.hx");
		}
		else if (FileSystem.exists(Path.combine(path, "project.hxp")))
		{
			return Path.combine(path, "project.hxp");
		}
		else if (FileSystem.exists(Path.combine(path, "project.hx")))
		{
			return Path.combine(path, "project.hx");
		}
		else if (command == null && FileSystem.exists(Path.combine(path, "build.hxp")))
		{
			return Path.combine(path, "build.hxp");
		}
		else if (command == null && FileSystem.exists(Path.combine(path, "build.hx")))
		{
			return Path.combine(path, "build.hx");
		}
		else
		{
			var files = FileSystem.readDirectory(path);
			var matches = new Map<String, Array<String>>();
			matches.set("hxp", []);
			matches.set("hx", []);

			for (file in files)
			{
				var path = Path.combine(path, file);

				if (FileSystem.exists(path) && !FileSystem.isDirectory(path))
				{
					var extension = Path.extension(file);

					if (matches.exists(extension))
					{
						matches.get(extension).push(path);
					}
				}
			}

			if (matches.get("hxp").length > 0)
			{
				return matches.get("hxp")[0];
			}

			if (matches.get("hx").length == 1)
			{
				return matches.get("hx")[0];
			}
			else if (matches.get("hx").length > 1)
			{
				Log.error("Please use 'hxp filename.hx' to specify which script you wish to run");
			}
		}

		return null;
	}

	private static function getToolsVersion():String
	{
		return version;
	}

	private static function handleLastArgument(arguments:Array<String>):Void
	{
		var runFromHaxelib = false;

		if (arguments.length > 0)
		{
			// When the command-line tools are called from haxelib,
			// the last argument is the project directory and the
			// path to Lime is the current working directory

			var lastArgument = "";

			for (i in 0...arguments.length)
			{
				lastArgument = arguments.pop();
				if (lastArgument.length > 0) break;
			}

			lastArgument = new Path(lastArgument).toString();
			var isRootDirectory = false;

			if (System.hostPlatform == WINDOWS)
			{
				isRootDirectory = (lastArgument.length == 3
					&& lastArgument.charAt(1) == ":"
					&& (lastArgument.charAt(2) == "/" || lastArgument.charAt(2) == "\\"));
			}
			else
			{
				isRootDirectory = (lastArgument == "/");
			}

			if (FileSystem.exists(lastArgument) && FileSystem.isDirectory(lastArgument))
			{
				// Haxelib.setOverridePath (new Haxelib ("lime-tools"), Path.combine (Sys.getCwd (), "tools"));

				Sys.setCwd(lastArgument);
				runFromHaxelib = true;
			}
			else if (!isRootDirectory)
			{
				arguments.push(lastArgument);
			}

			// Haxelib.workingDirectory = Sys.getCwd ();
		}

		if (!runFromHaxelib)
		{
			// TODO

			// 	var path = null;

			// 	if (FileSystem.exists ("tools.n")) {

			// 		path = Path.combine (Sys.getCwd (), "../");

			// 	} else if (FileSystem.exists ("run.n")) {

			// 		path = Sys.getCwd ();

			// 	} else {

			// 		Log.error ("Could not run Lime tools from this directory");

			// 	}

			// 	Haxelib.setOverridePath (new Haxelib ("lime"), path);
			// 	Haxelib.setOverridePath (new Haxelib ("lime-tools"), Path.combine (path, "tools"));
		}
	}

	private static function installHXPAlias():Void
	{
		var haxePath = Sys.getEnv("HAXEPATH");

		if (System.hostPlatform == WINDOWS)
		{
			if (haxePath == null || haxePath == "")
			{
				haxePath = "C:\\HaxeToolkit\\haxe\\";
			}

			try
			{
				File.copy(Haxelib.getPath(new Haxelib("hxp")) + "\\bin\\hxp.exe", haxePath + "\\hxp.exe");
			}
			catch (e:Dynamic) {}
			try
			{
				File.copy(Haxelib.getPath(new Haxelib("hxp")) + "\\bin\\hxp.sh", haxePath + "\\hxp");
			}
			catch (e:Dynamic) {}
		}
		else
		{
			if (haxePath == null || haxePath == "")
			{
				haxePath = "/usr/lib/haxe";
			}

			var installedCommand = false;

			try
			{
				System.runCommand("", "sudo", [
					"cp",
					"-f",
					Haxelib.getPath(new Haxelib("hxp")) + "/bin/hxp.sh",
					"/usr/local/bin/hxp"
				], false);
				System.runCommand("", "sudo", ["chmod", "755", "/usr/local/bin/hxp"], false);
				installedCommand = true;
			}
			catch (e:Dynamic) {}

			if (!installedCommand)
			{
				try
				{
					System.runCommand("", "cp", ["-f", Haxelib.getPath(new Haxelib("hxp")) + "/bin/hxp.sh", "/usr/local/bin/hxp"], false);
					System.runCommand("", "chmod", ["755", "/usr/local/bin/hxp"], false);
					installedCommand = true;
				}
				catch (e:Dynamic) {}
			}

			if (!installedCommand)
			{
				Sys.println("");
				Sys.println("To finish setup, we recommend you either...");
				Sys.println("");
				Sys.println(" a) Manually add an alias called \"hxp\" to run \"haxelib run hxp\"");
				Sys.println(" b) Run the following commands:");
				Sys.println("");
				Sys.println("sudo cp \"" + Path.combine(Haxelib.getPath(new Haxelib("hxp")), "bin/hxp.sh") + "\" /usr/local/bin/hxp");
				Sys.println("sudo chmod 755 /usr/local/bin/hxp");
				Sys.println("");
			}
		}
	}
}
