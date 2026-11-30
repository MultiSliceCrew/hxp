package hxp;

import haxe.crypto.Sha1;
import sys.io.File;
import sys.FileSystem;

enum abstract CIProvider(String) from String to String
{
	var NONE = "none";
	var GITHUB = "github";
	var GITLAB = "gitlab";
	var AZURE = "azure";
	var CIRCLE = "circle";
	var TRAVIS = "travis";
	var APPVEYOR = "appveyor";
	var BITRISE = "bitrise";
	var JENKINS = "jenkins";
	var CODEMAGIC = "codemagic";
	var BUILDKITE = "buildkite";
	var GENERIC = "generic";
}

class CI
{
	public static var active(get, never):Bool;
	public static var provider(get, never):CIProvider;
	public static var github(get, never):Bool;
	public static var buildNumber(get, never):String;
	public static var branch(get, never):String;
	public static var commit(get, never):String;
	public static var tag(get, never):String;
	public static var pullRequest(get, never):Bool;
	public static var repository(get, never):String;
	public static var runURL(get, never):String;
	public static var workspace(get, never):String;

	private static var groups:Array<String> = [];

	public static function group(title:String, task:Void->Void):Void
	{
		beginGroup(title);

		try
		{
			task();
		}
		catch (e:Dynamic)
		{
			endGroup();
			throw e;
		}

		endGroup();
	}

	public static function beginGroup(title:String):Void
	{
		groups.push(title);

		switch (provider)
		{
			case GITHUB:
				Sys.println("::group::" + title);
			case GITLAB:
				Sys.println("\x1b[0Ksection_start:" + Std.int(Date.now().getTime() / 1000) + ":" + sectionName(title) + "[collapsed=true]\r\x1b[0K" + title);
			case AZURE:
				Sys.println("##[group]" + title);
			default:
				Log.section(title);
		}
	}

	public static function endGroup():Void
	{
		var title = groups.pop();
		if (title == null) return;

		switch (provider)
		{
			case GITHUB:
				Sys.println("::endgroup::");
			case GITLAB:
				Sys.println("\x1b[0Ksection_end:" + Std.int(Date.now().getTime() / 1000) + ":" + sectionName(title) + "\r\x1b[0K");
			case AZURE:
				Sys.println("##[endgroup]");
			default:
		}
	}

	public static function error(message:String, file:String = null, line:Int = 0, column:Int = 0, title:String = null):Void
	{
		annotate("error", message, file, line, column, title);
	}

	public static function warning(message:String, file:String = null, line:Int = 0, column:Int = 0, title:String = null):Void
	{
		annotate("warning", message, file, line, column, title);
	}

	public static function notice(message:String, file:String = null, line:Int = 0, column:Int = 0, title:String = null):Void
	{
		annotate("notice", message, file, line, column, title);
	}

	public static function annotate(level:String, message:String, file:String = null, line:Int = 0, column:Int = 0, title:String = null):Void
	{
		switch (provider)
		{
			case GITHUB:
				var properties = [];
				if (file != null && file != "") properties.push("file=" + escapeProperty(file));
				if (line > 0) properties.push("line=" + line);
				if (column > 0) properties.push("col=" + column);
				if (title != null && title != "") properties.push("title=" + escapeProperty(title));
				Sys.println("::" + level + (properties.length > 0 ? " " + properties.join(",") : "") + "::" + escapeData(message));
			case AZURE:
				var properties = ["type=" + (level == "notice" ? "warning" : level)];
				if (file != null && file != "") properties.push("sourcepath=" + file);
				if (line > 0) properties.push("linenumber=" + line);
				if (column > 0) properties.push("columnnumber=" + column);
				Sys.println("##vso[task.logissue " + properties.join(";") + "]" + message);
			default:
				var location = file != null && file != "" ? file + (line > 0 ? ":" + line : "") + ": " : "";
				switch (level)
				{
					case "error": Log.println("\x1b[31;1mError:\x1b[0m " + location + message);
					case "warning": Log.warn(location + message, "", true);
					default: Log.info(location + message);
				}
		}
	}

	public static function mask(value:String):Void
	{
		if (value == null || value == "") return;

		switch (provider)
		{
			case GITHUB:
				Sys.println("::add-mask::" + escapeData(value));
			case AZURE:
				Sys.println("##vso[task.setvariable variable=hxp_mask;issecret=true]" + value);
			default:
		}
	}

	public static function setOutput(name:String, value:String):Bool
	{
		return appendKeyValue("GITHUB_OUTPUT", name, value);
	}

	public static function setEnv(name:String, value:String):Bool
	{
		Sys.putEnv(name, value);

		if (provider == AZURE)
		{
			Sys.println("##vso[task.setvariable variable=" + name + "]" + value);
			return true;
		}

		return appendKeyValue("GITHUB_ENV", name, value);
	}

	public static function addPath(path:String):Bool
	{
		var separator = System.hostPlatform == WINDOWS ? ";" : ":";
		var current = Sys.getEnv("PATH");
		Sys.putEnv("PATH", current == null || current == "" ? path : path + separator + current);

		if (provider == AZURE)
		{
			Sys.println("##vso[task.prependpath]" + path);
			return true;
		}

		return appendFile("GITHUB_PATH", path + "\n");
	}

	public static function summary(markdown:String):Bool
	{
		return appendFile("GITHUB_STEP_SUMMARY", markdown + "\n");
	}

	public static function summaryTable(headers:Array<String>, rows:Array<Array<String>>):Bool
	{
		var lines = [];
		lines.push("| " + headers.join(" | ") + " |");
		lines.push("|" + [for (header in headers) " --- "].join("|") + "|");

		for (row in rows)
		{
			lines.push("| " + [for (cell in row) StringTools.replace(cell, "|", "\\|")].join(" | ") + " |");
		}

		return summary(lines.join("\n"));
	}

	public static function cacheKey(prefix:String, files:Array<String>, extra:String = ""):String
	{
		var parts = [System.hostPlatform + "", System.hostArchitecture + "", extra];

		var sorted = files == null ? [] : files.copy();
		sorted.sort(function(a, b) return Reflect.compare(a, b));

		for (file in sorted)
		{
			parts.push(file + "=" + System.getFileHash(file));
		}

		return prefix + "-" + System.hostPlatform + "-" + Sha1.encode(parts.join("\n")).substr(0, 16);
	}

	public static function env(name:String, defaultValue:String = null):String
	{
		return System.getEnv(name, defaultValue);
	}

	private static function appendKeyValue(variable:String, name:String, value:String):Bool
	{
		if (value == null) value = "";

		if (value.indexOf("\n") == -1 && value.indexOf("\r") == -1)
		{
			return appendFile(variable, name + "=" + value + "\n");
		}

		var delimiter = "HXP_EOF_" + StringTools.generateUUID(12, null, StringTools.generateHashCode(value + name));
		while (value.indexOf(delimiter) > -1) delimiter += "_";

		return appendFile(variable, name + "<<" + delimiter + "\n" + value + "\n" + delimiter + "\n");
	}

	private static function appendFile(variable:String, content:String):Bool
	{
		var path = Sys.getEnv(variable);
		if (path == null || path == "") return false;

		try
		{
			var output = File.append(path, false);
			output.writeString(content);
			output.close();
			return true;
		}
		catch (e:Dynamic)
		{
			return false;
		}
	}

	private static function sectionName(title:String):String
	{
		var name = ~/[^a-zA-Z0-9_]/g.replace(title.toLowerCase(), "_");
		return name == "" ? "section" : name;
	}

	private static function escapeData(value:String):String
	{
		value = StringTools.replace(value, "%", "%25");
		value = StringTools.replace(value, "\r", "%0D");
		return StringTools.replace(value, "\n", "%0A");
	}

	private static function escapeProperty(value:String):String
	{
		value = escapeData(value);
		value = StringTools.replace(value, ":", "%3A");
		return StringTools.replace(value, ",", "%2C");
	}

	private static function has(name:String):Bool
	{
		var value = Sys.getEnv(name);
		return value != null && value != "" && value != "false" && value != "0";
	}

	private static function first(names:Array<String>):String
	{
		for (name in names)
		{
			var value = Sys.getEnv(name);
			if (value != null && value != "") return value;
		}

		return null;
	}

	private static function get_active():Bool
	{
		return provider != NONE;
	}

	private static function get_github():Bool
	{
		return provider == GITHUB;
	}

	private static function get_provider():CIProvider
	{
		if (has("GITHUB_ACTIONS")) return GITHUB;
		if (has("GITLAB_CI")) return GITLAB;
		if (has("TF_BUILD")) return AZURE;
		if (has("CIRCLECI")) return CIRCLE;
		if (has("TRAVIS")) return TRAVIS;
		if (has("APPVEYOR")) return APPVEYOR;
		if (has("BITRISE_IO")) return BITRISE;
		if (has("JENKINS_URL")) return JENKINS;
		if (has("CM_BUILD_ID")) return CODEMAGIC;
		if (has("BUILDKITE")) return BUILDKITE;
		if (has("CI")) return GENERIC;
		return NONE;
	}

	private static function get_buildNumber():String
	{
		var value = first(["GITHUB_RUN_NUMBER", "CI_PIPELINE_IID", "BUILD_BUILDNUMBER", "CIRCLE_BUILD_NUM", "TRAVIS_BUILD_NUMBER", "APPVEYOR_BUILD_NUMBER",
			"BITRISE_BUILD_NUMBER", "BUILD_NUMBER", "BUILDKITE_BUILD_NUMBER"]);
		return value != null ? value : "0";
	}

	private static function get_branch():String
	{
		var value = first(["GITHUB_HEAD_REF", "CI_MERGE_REQUEST_SOURCE_BRANCH_NAME", "SYSTEM_PULLREQUEST_SOURCEBRANCH", "CIRCLE_BRANCH", "TRAVIS_PULL_REQUEST_BRANCH",
			"TRAVIS_BRANCH", "APPVEYOR_REPO_BRANCH", "BITRISE_GIT_BRANCH", "BRANCH_NAME", "CM_BRANCH", "BUILDKITE_BRANCH", "CI_COMMIT_REF_NAME"]);

		if (value == null && Sys.getEnv("GITHUB_REF_TYPE") == "branch") value = Sys.getEnv("GITHUB_REF_NAME");
		if (value == null) value = Sys.getEnv("BUILD_SOURCEBRANCHNAME");
		if (value == null && Git.isRepository()) value = Git.getBranch();

		return value != null ? StringTools.replace(value, "refs/heads/", "") : "";
	}

	private static function get_commit():String
	{
		var value = first(["GITHUB_SHA", "CI_COMMIT_SHA", "BUILD_SOURCEVERSION", "CIRCLE_SHA1", "TRAVIS_COMMIT", "APPVEYOR_REPO_COMMIT", "BITRISE_GIT_COMMIT",
			"GIT_COMMIT", "CM_COMMIT", "BUILDKITE_COMMIT"]);
		if (value == null && Git.isRepository()) value = Git.getCommitHash();
		return value != null ? value : "";
	}

	private static function get_tag():String
	{
		if (Sys.getEnv("GITHUB_REF_TYPE") == "tag") return Sys.getEnv("GITHUB_REF_NAME");

		var value = first(["CI_COMMIT_TAG", "CIRCLE_TAG", "TRAVIS_TAG", "APPVEYOR_REPO_TAG_NAME", "BITRISE_GIT_TAG", "TAG_NAME", "CM_TAG", "BUILDKITE_TAG"]);
		return value != null ? value : "";
	}

	private static function get_pullRequest():Bool
	{
		var event = Sys.getEnv("GITHUB_EVENT_NAME");
		if (event != null) return event == "pull_request" || event == "pull_request_target";

		if (first(["CI_MERGE_REQUEST_IID", "SYSTEM_PULLREQUEST_PULLREQUESTID", "CIRCLE_PULL_REQUEST", "APPVEYOR_PULL_REQUEST_NUMBER", "BITRISE_PULL_REQUEST",
			"CHANGE_ID", "CM_PULL_REQUEST"]) != null) return true;

		var travis = Sys.getEnv("TRAVIS_PULL_REQUEST");
		if (travis != null && travis != "false") return true;

		var buildkite = Sys.getEnv("BUILDKITE_PULL_REQUEST");
		return buildkite != null && buildkite != "false";
	}

	private static function get_repository():String
	{
		var value = first(["GITHUB_REPOSITORY", "CI_PROJECT_PATH", "BUILD_REPOSITORY_NAME", "TRAVIS_REPO_SLUG", "APPVEYOR_REPO_NAME"]);
		return value != null ? value : "";
	}

	private static function get_runURL():String
	{
		if (github)
		{
			var server = System.getEnv("GITHUB_SERVER_URL", "https://github.com");
			return server + "/" + Sys.getEnv("GITHUB_REPOSITORY") + "/actions/runs/" + Sys.getEnv("GITHUB_RUN_ID");
		}

		var value = first(["CI_PIPELINE_URL", "CIRCLE_BUILD_URL", "TRAVIS_BUILD_WEB_URL", "BITRISE_BUILD_URL", "BUILD_URL", "BUILDKITE_BUILD_URL"]);
		return value != null ? value : "";
	}

	private static function get_workspace():String
	{
		var value = first(["GITHUB_WORKSPACE", "CI_PROJECT_DIR", "BUILD_SOURCESDIRECTORY", "CIRCLE_WORKING_DIRECTORY", "TRAVIS_BUILD_DIR", "APPVEYOR_BUILD_FOLDER",
			"BITRISE_SOURCE_DIR", "WORKSPACE", "CM_BUILD_DIR", "BUILDKITE_BUILD_CHECKOUT_PATH"]);
		return value != null ? value : Sys.getCwd();
	}
}
