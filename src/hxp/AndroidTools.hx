package hxp;

import haxe.crypto.Base64;
import sys.FileSystem;
import sys.io.File;

/**
	Helpers for Android builds: finding and checking the SDK, NDK and Java, making version codes,
	setting up signing from CI secrets, and verifying the final APK or AAB.

	```haxe
	var problems = AndroidTools.check({ndkVersion: "26"});
	for (problem in problems) Log.warn(problem);

	var signing = AndroidTools.signingFromEnv();
	if (signing != null) Log.info('Signing with ${signing.alias}');

	var code = AndroidTools.versionCode("1.4.2", Std.parseInt(CI.buildNumber));
	```
**/
class AndroidTools
{
	/**
		Where the Android SDK is, from `ANDROID_HOME`, `ANDROID_SDK_ROOT` or the usual install places.
	**/
	public static function findSDK():Null<String>
	{
		for (name in ["ANDROID_HOME", "ANDROID_SDK_ROOT", "ANDROID_SDK"])
		{
			var value = Sys.getEnv(name);
			if (value != null && value != "" && FileSystem.exists(value)) return value;
		}

		var home = Sys.getEnv(System.hostPlatform == WINDOWS ? "LOCALAPPDATA" : "HOME");
		var guesses = switch (System.hostPlatform)
		{
			case WINDOWS: [home + "\\Android\\Sdk", "C:\\Android\\Sdk"];
			case MAC: [home + "/Library/Android/sdk"];
			default: [home + "/Android/Sdk", home + "/Android/sdk", "/opt/android-sdk", "/usr/lib/android-sdk", "/usr/local/lib/android/sdk"];
		}

		for (guess in guesses)
		{
			if (guess != null && FileSystem.exists(guess)) return guess;
		}

		return null;
	}

	/**
		Where the Android NDK is. With `preferVersion`, an installed NDK whose version starts with it is chosen.
	**/
	public static function findNDK(?preferVersion:String):Null<String>
	{
		for (name in ["ANDROID_NDK_ROOT", "ANDROID_NDK_HOME", "ANDROID_NDK", "NDK_HOME"])
		{
			var value = Sys.getEnv(name);
			if (value != null && value != "" && FileSystem.exists(value) && (preferVersion == null || ndkVersion(value).indexOf(preferVersion) == 0)) return value;
		}

		var sdk = findSDK();
		if (sdk == null) return null;

		var folder = Path.combine(sdk, "ndk");
		if (FileSystem.exists(folder))
		{
			var versions = FileSystem.readDirectory(folder).filter(function(name) return FileSystem.isDirectory(Path.combine(folder, name)));
			versions.sort(compareVersions);
			versions.reverse();

			for (version in versions)
			{
				if (preferVersion == null || version.indexOf(preferVersion) == 0) return Path.combine(folder, version);
			}
		}

		var bundle = Path.combine(sdk, "ndk-bundle");
		return FileSystem.exists(bundle) && preferVersion == null ? bundle : null;
	}

	/**
		The version of an NDK, read from its `source.properties`.
	**/
	public static function ndkVersion(ndk:String):String
	{
		var file = Path.combine(ndk, "source.properties");
		if (!FileSystem.exists(file)) return "";
		var match = ~/Pkg\.Revision\s*=\s*([0-9.]+)/;
		return match.match(File.getContent(file)) ? match.matched(1) : "";
	}

	/**
		The installed Android build tools versions, newest first.
	**/
	public static function buildTools():Array<String>
	{
		var sdk = findSDK();
		if (sdk == null) return [];
		var folder = Path.combine(sdk, "build-tools");
		if (!FileSystem.exists(folder)) return [];
		var versions = FileSystem.readDirectory(folder);
		versions.sort(compareVersions);
		versions.reverse();
		return versions;
	}

	/**
		The installed Android platforms, like `[34, 33]`, newest first.
	**/
	public static function platforms():Array<Int>
	{
		var sdk = findSDK();
		if (sdk == null) return [];
		var folder = Path.combine(sdk, "platforms");
		if (!FileSystem.exists(folder)) return [];
		var result = [];
		for (name in FileSystem.readDirectory(folder))
		{
			var level = Std.parseInt(StringTools.replace(name, "android-", ""));
			if (level != null) result.push(level);
		}
		result.sort(function(a, b) return b - a);
		return result;
	}

	/**
		The major version of the Java used for Gradle, or `0` when Java is not found.
	**/
	public static function javaVersion():Int
	{
		var javaHome = Sys.getEnv("JAVA_HOME");
		var java = javaHome != null && javaHome != "" ? Path.combine(Path.combine(javaHome, "bin"), "java") : "java";
		var result = System.exec(java, ["-version"]);
		var text = result.stderr + result.stdout;
		var match = ~/version "(\d+)(?:\.(\d+))?/;
		if (!match.match(text)) return 0;
		var major = Std.parseInt(match.matched(1));
		if (major == 1 && match.matched(2) != null) major = Std.parseInt(match.matched(2));
		return major;
	}

	/**
		Checks that everything needed for an Android build is there.
		@return A list of problems, empty when all is fine.
	**/
	public static function check(?requirements:AndroidRequirements):Array<String>
	{
		var problems = [];

		var sdk = findSDK();
		if (sdk == null)
		{
			problems.push("Android SDK not found. Set ANDROID_HOME to the SDK folder.");
			return problems;
		}

		var wantNDK = requirements != null ? requirements.ndkVersion : null;
		var ndk = findNDK(wantNDK);
		if (ndk == null) problems.push(wantNDK != null ? 'Android NDK $wantNDK not found. Install it with sdkmanager "ndk;$wantNDK..."' : "Android NDK not found. Install one with sdkmanager or set ANDROID_NDK_ROOT.");

		var minPlatform = requirements != null && requirements.platform != null ? requirements.platform : 0;
		var installed = platforms();
		if (installed.length == 0) problems.push("No Android platform installed. Install one with sdkmanager \"platforms;android-34\".");
		else if (minPlatform > 0 && installed[0] < minPlatform) problems.push('Android platform $minPlatform or newer is needed, newest installed is ${installed[0]}.');

		if (buildTools().length == 0) problems.push("No Android build tools installed. Install them with sdkmanager \"build-tools;34.0.0\".");

		var minJava = requirements != null && requirements.java != null ? requirements.java : 17;
		var java = javaVersion();
		if (java == 0) problems.push("Java not found. Install JDK " + minJava + " and set JAVA_HOME.");
		else if (java < minJava) problems.push('Java $java found, Gradle needs Java $minJava or newer. Set JAVA_HOME to a newer JDK.');

		return problems;
	}

	/**
		A version code from a version string and a build number, always growing with both:
		`1.4.2` with build `57` gives `10402057`.
	**/
	public static function versionCode(version:String, build:Int = 0):Int
	{
		var parts = version.split("-")[0].split(".");
		inline function part(index:Int, limit:Int):Int
		{
			var value = index < parts.length ? Std.parseInt(parts[index]) : 0;
			if (value == null || value < 0) value = 0;
			return value > limit ? limit : value;
		}

		var safeBuild = build < 0 ? 0 : build % 1000;
		return part(0, 2100) * 10000000 + part(1, 99) * 100000 + part(2, 99) * 1000 + safeBuild;
	}

	/**
		Signing settings from environment variables, for CI. A keystore given as base64 in
		`ANDROID_KEYSTORE_BASE64` is written to a temporary file.

		Read: `ANDROID_KEYSTORE` (path) or `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEY_ALIAS`,
		`ANDROID_KEYSTORE_PASSWORD` and `ANDROID_KEY_PASSWORD` (defaults to the store password).
		@return The settings, or `null` when no keystore is given.
	**/
	public static function signingFromEnv():Null<AndroidSigning>
	{
		var path = Sys.getEnv("ANDROID_KEYSTORE");
		var encoded = Sys.getEnv("ANDROID_KEYSTORE_BASE64");

		if ((path == null || path == "") && encoded != null && encoded != "")
		{
			path = System.getTemporaryFile(".keystore");
			File.saveBytes(path, Base64.decode(~/\s+/g.replace(encoded, "")));
		}

		if (path == null || path == "" || !FileSystem.exists(path)) return null;

		var storePassword = Sys.getEnv("ANDROID_KEYSTORE_PASSWORD");
		var keyPassword = Sys.getEnv("ANDROID_KEY_PASSWORD");
		if (CI.active)
		{
			if (storePassword != null) CI.mask(storePassword);
			if (keyPassword != null) CI.mask(keyPassword);
		}

		return {
			path: path,
			alias: Sys.getEnv("ANDROID_KEY_ALIAS"),
			storePassword: storePassword,
			keyPassword: keyPassword != null && keyPassword != "" ? keyPassword : storePassword
		};
	}

	/**
		Checks the signature of an APK with `apksigner`.
		@return Whether the APK is signed correctly. `false` when apksigner is not found.
	**/
	public static function verify(apk:String):Bool
	{
		var tools = buildTools();
		var sdk = findSDK();
		if (tools.length == 0 || sdk == null) return false;

		var signer = Path.combine(Path.combine(Path.combine(sdk, "build-tools"), tools[0]), System.hostPlatform == WINDOWS ? "apksigner.bat" : "apksigner");
		if (!FileSystem.exists(signer)) return false;

		return System.exec(signer, ["verify", apk]).exitCode == 0;
	}

	/**
		What takes space in an APK or AAB: native libraries, code, assets and resources.
	**/
	public static function sizeReport(package_:String):PackageSize
	{
		return PackageSize.read(package_);
	}

	private static function compareVersions(a:String, b:String):Int
	{
		var partsA = a.split(".");
		var partsB = b.split(".");
		for (i in 0...Std.int(Math.max(partsA.length, partsB.length)))
		{
			var numberA = i < partsA.length ? Std.parseInt(partsA[i]) : 0;
			var numberB = i < partsB.length ? Std.parseInt(partsB[i]) : 0;
			if (numberA == null) numberA = 0;
			if (numberB == null) numberB = 0;
			if (numberA != numberB) return numberA - numberB;
		}
		return 0;
	}
}

typedef AndroidRequirements =
{
	/**
		NDK version wanted, like `"26"` or `"25.2.9519653"`.
	**/
	@:optional var ndkVersion:String;

	/**
		Lowest Android platform level needed, like `34`.
	**/
	@:optional var platform:Int;

	/**
		Lowest Java version needed. Default `17`.
	**/
	@:optional var java:Int;
}

typedef AndroidSigning =
{
	var path:String;
	var alias:Null<String>;
	var storePassword:Null<String>;
	var keyPassword:Null<String>;
}
