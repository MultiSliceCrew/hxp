package hxp;

/**
	Reads the output of Haxe, hxcpp, Gradle and Xcode and explains common errors in plain words,
	with what to do about them.

	```haxe
	var result = System.exec("lime", ["build", "android"]);
	if (result.exitCode != 0) ErrorHints.print(result.stdout + result.stderr);
	```
**/
class ErrorHints
{
	@:noCompletion private static var rules:Array<{pattern:EReg, hint:String}> = null;

	/**
		Adds a rule for an error of your own project. Earlier rules win.
		@param hint Text shown when the pattern matches. `$1`, `$2` and so on are replaced with the groups of the pattern.
	**/
	public static function addRule(pattern:EReg, hint:String):Void
	{
		init();
		rules.unshift({pattern: pattern, hint: hint});
	}

	/**
		The hints for an output, one per kind of error, in the order they appear.
	**/
	public static function explain(output:String):Array<String>
	{
		init();
		var hints = [];
		if (output == null) return hints;

		for (line in output.split("\n"))
		{
			for (rule in rules)
			{
				if (!rule.pattern.match(line)) continue;

				var hint = rule.hint;
				for (i in 1...10)
				{
					var group:Null<String> = try rule.pattern.matched(i) catch (e:Dynamic) null;
					hint = StringTools.replace(hint, "$" + i, group != null ? group : "");
				}

				if (hints.indexOf(hint) < 0) hints.push(hint);
				break;
			}
		}

		return hints;
	}

	/**
		Prints the hints for an output and adds them to the CI summary.
		@return How many hints were found.
	**/
	public static function print(output:String):Int
	{
		var hints = explain(output);
		if (hints.length == 0) return 0;

		Log.println("");
		Log.println("What went wrong:");
		for (hint in hints)
		{
			Log.println("  - " + hint);
			if (CI.active) CI.error(hint, null, 0, 0, "Build hint");
		}

		return hints.length;
	}

	@:noCompletion private static function init():Void
	{
		if (rules != null) return;

		rules = [
			{
				pattern: ~/Type not found : ([A-Za-z0-9_.]+)/,
				hint: "The type $1 does not exist. Check the import and that its haxelib is installed and in the project (hxp pkg check)."
			},
			{
				pattern: ~/Library ([A-Za-z0-9_\-]+) is not installed|haxelib: no such library ([A-Za-z0-9_\-]+)/,
				hint: "A haxelib is missing: $1$2. Run: hxp pkg install"
			},
			{
				pattern: ~/([A-Za-z0-9_\/\\.]+\.hx):(\d+): characters \d+-\d+ : (.+ has no field .+)/,
				hint: "$1 line $2: $3. The field may have been renamed in an updated haxelib."
			},
			{
				pattern: ~/Unknown identifier : ([A-Za-z0-9_]+)/,
				hint: "$1 is not known. It may be missing an import, or only exist on another target (#if)."
			},
			{
				pattern: ~/SDK location not found|ANDROID_HOME.*not set|Android SDK not found/i,
				hint: "The Android SDK was not found. Set ANDROID_HOME, or run lime setup android."
			},
			{
				pattern: ~/No version of NDK matched the requested version ([0-9.]+)/,
				hint: "Gradle wants Android NDK $1, which is not installed. Install it with sdkmanager \"ndk;$1\" and set ANDROID_NDK_ROOT."
			},
			{
				pattern: ~/NDK (?:is not installed|not configured|location not found)/,
				hint: "The Android NDK was not found. Install it with sdkmanager and set ANDROID_NDK_ROOT."
			},

			{
				pattern: ~/Unsupported class file major version (\d+)/,
				hint: "Gradle was started with a Java that is too new for it (class file version $1). Set JAVA_HOME to JDK 17."
			},
			{
				pattern: ~/(?:requires|needs) Java (\d+)/,
				hint: "Gradle needs Java $1. Set JAVA_HOME to JDK $1 or newer."
			},

			{
				pattern: ~/OutOfMemoryError|GC overhead limit exceeded|Java heap space/,
				hint: "Gradle ran out of memory. Add org.gradle.jvmargs=-Xmx4g to gradle.properties."
			},
			{
				pattern: ~/Duplicate class ([A-Za-z0-9_.$]+) found in modules/,
				hint: "Two Android libraries contain $1. Two extensions likely add the same dependency; remove one or exclude it."
			},
			{
				pattern: ~/Execution failed for task ':([A-Za-z0-9_:]+)'/,
				hint: "The Gradle task $1 failed. The real cause is usually a few lines above, after \"What went wrong\"."
			},
			{
				pattern: ~/AAPT: error: resource ([A-Za-z0-9_:\/.]+) not found/,
				hint: "Android resource $1 is missing. Check the template files and the project's Android settings."
			},
			{
				pattern: ~/keystore password was incorrect|Keystore was tampered with/,
				hint: "The keystore password is wrong. Check ANDROID_KEYSTORE_PASSWORD."
			},
			{
				pattern: ~/Undefined symbols? for architecture ([a-z0-9_]+)/,
				hint: "A native function is missing for $1. A library was not built for this architecture, or an extension is not linked."
			},
			{
				pattern: ~/ld: library not found for -l([A-Za-z0-9_\-]+)/,
				hint: "The native library $1 was not found. Rebuild the extension that provides it (lime rebuild)."
			},
			{
				pattern: ~/undefined reference to `([^']+)'/,
				hint: "Native function $1 is missing at link time. An extension's native part may be out of date; rebuild it."
			},
			{
				pattern: ~/No profiles for '([^']+)' were found|requires a provisioning profile/,
				hint: "No provisioning profile for $1. Set IOS_PROFILE_BASE64 or sign in to your Apple account in Xcode."
			},
			{
				pattern: ~/No signing certificate|Signing certificate .* not found/,
				hint: "No iOS signing certificate. Set IOS_CERTIFICATE_BASE64 and IOS_CERTIFICATE_PASSWORD, or add it in Xcode."
			},
			{
				pattern: ~/(?:cl|g\+\+|clang\+\+|clang).*fatal error: ([A-Za-z0-9_\/.]+): No such file|fatal error: '([^']+)' file not found/,
				hint: "The C++ header $1$2 was not found. A native dependency is missing or its include path is wrong."
			},
			{
				pattern: ~/Error: Could not find hxcpp|Could not find haxelib "hxcpp"/,
				hint: "hxcpp is not installed. Run: hxp pkg install"
			},
			{
				pattern: ~/No space left on device/,
				hint: "The disk is full. Remove old builds (export folder) or clear the hxp caches."
			},
			{
				pattern: ~/Stack overflow|Maximum call stack size exceeded/,
				hint: "Stack overflow: something calls itself forever, often a macro or a getter that reads itself."
			}
		];
	}
}
