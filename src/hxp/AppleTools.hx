package hxp;

import haxe.crypto.Base64;
import sys.FileSystem;
import sys.io.File;

/**
	Helpers for iOS builds on a Mac: checking Xcode, setting the build number, and installing
	signing certificates and provisioning profiles from CI secrets.

	```haxe
	for (problem in AppleTools.check()) Log.warn(problem);
	AppleTools.setBuildNumber("export/ios/MyGame/MyGame-Info.plist", "1.4.2", Std.parseInt(CI.buildNumber));
	var signing = AppleTools.signingFromEnv();
	```
**/
class AppleTools
{
	/**
		The Xcode version, like `16.1`, or an empty string when Xcode is not installed.
	**/
	public static function xcodeVersion():String
	{
		if (System.hostPlatform != MAC) return "";
		var result = System.exec("xcodebuild", ["-version"]);
		if (result.exitCode != 0) return "";
		var match = ~/Xcode\s+([0-9.]+)/;
		return match.match(result.stdout) ? match.matched(1) : "";
	}

	/**
		Checks that everything needed for an iOS build is there.
		@param minXcode Lowest Xcode major version needed.
		@return A list of problems, empty when all is fine.
	**/
	public static function check(minXcode:Int = 15):Array<String>
	{
		var problems = [];

		if (System.hostPlatform != MAC)
		{
			problems.push("iOS builds need a Mac.");
			return problems;
		}

		var version = xcodeVersion();
		if (version == "")
		{
			problems.push("Xcode not found. Install it from the App Store and run: sudo xcode-select -s /Applications/Xcode.app");
		}
		else
		{
			var major = Std.parseInt(version.split(".")[0]);
			if (major != null && major < minXcode) problems.push('Xcode $version found, Xcode $minXcode or newer is needed.');
		}

		if (!System.commandExists("pod")) problems.push("CocoaPods not found. Some extensions need it: brew install cocoapods");

		var sdks = System.exec("xcodebuild", ["-showsdks"]);
		if (sdks.exitCode == 0 && sdks.stdout.indexOf("iphoneos") < 0) problems.push("No iOS SDK installed in Xcode. Open Xcode > Settings > Platforms to add it.");

		return problems;
	}

	/**
		Sets the version and build number in an Info.plist.
		@param version Shown to players, like `1.4.2`.
		@param build Must grow with every upload, like the CI build number.
	**/
	public static function setBuildNumber(plist:String, version:String, build:Int):Bool
	{
		if (!FileSystem.exists(plist)) return false;

		var text = File.getContent(plist);
		text = setPlistString(text, "CFBundleShortVersionString", version.split("-")[0]);
		text = setPlistString(text, "CFBundleVersion", '${version.split("-")[0]}.$build');
		File.saveContent(plist, text);
		return true;
	}

	/**
		Signing settings from environment variables, for CI. On a Mac the certificate and profile
		given as base64 are installed into a temporary keychain.

		Read: `IOS_TEAM_ID`, `IOS_CERTIFICATE_BASE64` (a .p12), `IOS_CERTIFICATE_PASSWORD`,
		`IOS_PROFILE_BASE64` (a .mobileprovision) and `IOS_KEYCHAIN_PASSWORD`.
		@return The settings, or `null` when no team id is given.
	**/
	public static function signingFromEnv():Null<AppleSigning>
	{
		var team = Sys.getEnv("IOS_TEAM_ID");
		if (team == null || team == "") return null;

		var signing:AppleSigning = {teamId: team, profileUUID: null, keychain: null};

		var certificate = Sys.getEnv("IOS_CERTIFICATE_BASE64");
		var certificatePassword = Sys.getEnv("IOS_CERTIFICATE_PASSWORD");
		if (certificatePassword != null && CI.active) CI.mask(certificatePassword);

		if (System.hostPlatform == MAC && certificate != null && certificate != "")
		{
			var keychainPassword = Sys.getEnv("IOS_KEYCHAIN_PASSWORD");
			if (keychainPassword == null || keychainPassword == "") keychainPassword = haxe.crypto.Sha1.encode(Std.string(Math.random()));
			if (CI.active) CI.mask(keychainPassword);

			var keychain = Path.combine(System.getTemporaryDirectory(), "hxp-signing.keychain-db");
			var p12 = System.getTemporaryFile(".p12");
			File.saveBytes(p12, Base64.decode(~/\s+/g.replace(certificate, "")));

			System.exec("security", ["create-keychain", "-p", keychainPassword, keychain]);
			System.exec("security", ["set-keychain-settings", "-lut", "21600", keychain]);
			System.exec("security", ["unlock-keychain", "-p", keychainPassword, keychain]);
			System.exec("security", ["import", p12, "-P", certificatePassword != null ? certificatePassword : "", "-A", "-t", "cert", "-f", "pkcs12", "-k", keychain]);
			System.exec("security", ["set-key-partition-list", "-S", "apple-tool:,apple:", "-k", keychainPassword, keychain]);
			System.exec("security", ["list-keychains", "-d", "user", "-s", keychain, "login.keychain-db"]);
			FileSystem.deleteFile(p12);

			signing.keychain = keychain;
		}

		var profile = Sys.getEnv("IOS_PROFILE_BASE64");
		if (System.hostPlatform == MAC && profile != null && profile != "")
		{
			var bytes = Base64.decode(~/\s+/g.replace(profile, ""));
			var uuid = profileUUID(bytes.toString());
			if (uuid != null)
			{
				var folder = Path.combine(Sys.getEnv("HOME"), "Library/MobileDevice/Provisioning Profiles");
				System.mkdir(folder);
				File.saveBytes(Path.combine(folder, uuid + ".mobileprovision"), bytes);
				signing.profileUUID = uuid;
			}
		}

		return signing;
	}

	/**
		Removes the temporary keychain made by `signingFromEnv`.
	**/
	public static function cleanupSigning(signing:AppleSigning):Void
	{
		if (signing != null && signing.keychain != null && System.hostPlatform == MAC)
		{
			System.exec("security", ["delete-keychain", signing.keychain]);
		}
	}

	private static function profileUUID(text:String):Null<String>
	{
		var match = ~/<key>UUID<\/key>\s*<string>([0-9A-Fa-f-]+)<\/string>/;
		return match.match(text) ? match.matched(1) : null;
	}

	private static function setPlistString(text:String, key:String, value:String):String
	{
		var pattern = new EReg('(<key>$key</key>\\s*<string>)[^<]*(</string>)', "");
		if (pattern.match(text)) return pattern.replace(text, "$1" + value + "$2");
		return StringTools.replace(text, "</dict>\n</plist>", '\t<key>$key</key>\n\t<string>$value</string>\n</dict>\n</plist>');
	}
}

typedef AppleSigning =
{
	var teamId:String;
	var profileUUID:Null<String>;
	var keychain:Null<String>;
}
