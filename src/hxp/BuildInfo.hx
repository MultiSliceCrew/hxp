package hxp;

import sys.FileSystem;
import sys.io.File;

typedef BuildInfoData =
{
	var commit:String;
	var shortCommit:String;
	var branch:String;
	var tag:String;
	var dirty:Bool;
	var commitCount:Int;
	var commitDate:String;
	var buildDate:String;
	var buildNumber:String;
	var ci:String;
	var runURL:String;
}

/**
	Collects where a build comes from (the git commit, branch and local changes, the CI run and the date) once,
	so a project can pass it to the game as defines instead of every macro asking git again.

	```haxe
	var info = BuildInfo.collect();
	for (name => value in BuildInfo.defines(info, "GAME"))
		setHaxedef(name, value);
	```
**/
class BuildInfo
{
	private static var cache:Map<String, BuildInfoData> = new Map();

	/**
		Collects the information of the repository at `path` (the current folder by default).
		On CI the branch and commit of the run are used when git does not know them, as in a detached checkout.
	**/
	public static function collect(path:String = null):BuildInfoData
	{
		var key = path == null ? "" : path;
		if (cache.exists(key)) return cache.get(key);

		var repository = Git.isAvailable() && Git.isRepository(path);
		var commit = repository ? Git.getCommitHash(path) : "";
		if (commit == "" && CI.active) commit = CI.commit;
		var branch = repository ? Git.getBranch(path) : "";
		if (branch == "" && CI.active) branch = CI.branch;
		var tag = repository ? Git.getTag(path) : "";
		if (tag == "" && CI.active) tag = CI.tag;

		var info:BuildInfoData = {
			commit: commit,
			shortCommit: commit.length > 7 ? commit.substr(0, 7) : commit,
			branch: branch,
			tag: tag,
			dirty: repository && Git.hasLocalChanges(path),
			commitCount: repository ? Git.getCommitCount(path) : 0,
			commitDate: repository ? Git.getCommitDate(path) : "",
			buildDate: DateTools.format(Date.now(), "%Y-%m-%dT%H:%M:%S"),
			buildNumber: CI.active ? CI.buildNumber : "",
			ci: CI.active ? Std.string(CI.provider) : "",
			runURL: CI.active ? CI.runURL : ""
		};
		cache.set(key, info);
		return info;
	}

	/**
		Turns the information into defines, named with a prefix: `PREFIX_GIT_COMMIT`, `PREFIX_GIT_SHORT_COMMIT`,
		`PREFIX_GIT_BRANCH`, `PREFIX_GIT_TAG`, `PREFIX_GIT_DIRTY` (only when there are local changes),
		`PREFIX_GIT_COMMIT_COUNT`, `PREFIX_BUILD_DATE`, `PREFIX_BUILD_NUMBER` and `PREFIX_CI`.
		Empty values are left out.
	**/
	public static function defines(info:BuildInfoData, prefix:String = "BUILD"):Map<String, String>
	{
		var result = new Map<String, String>();
		var name = function(suffix:String) return prefix == null || prefix == "" ? suffix : prefix + "_" + suffix;
		var put = function(suffix:String, value:String)
		{
			if (value != null && value != "") result.set(name(suffix), value);
		};
		put("GIT_COMMIT", info.commit);
		put("GIT_SHORT_COMMIT", info.shortCommit);
		put("GIT_BRANCH", info.branch);
		put("GIT_TAG", info.tag);
		if (info.dirty) result.set(name("GIT_DIRTY"), "1");
		if (info.commitCount > 0) put("GIT_COMMIT_COUNT", Std.string(info.commitCount));
		put("BUILD_DATE", info.buildDate);
		put("BUILD_NUMBER", info.buildNumber);
		put("CI", info.ci);
		return result;
	}

	/**
		Writes the information as a Haxe class with constants, for projects that prefer a source file to defines.
	**/
	public static function writeHaxe(info:BuildInfoData, file:String, className:String = "BuildInfo", packageName:String = ""):Void
	{
		var lines = [];
		if (packageName != null && packageName != "") lines.push('package $packageName;');
		lines.push("");
		lines.push('class $className');
		lines.push("{");
		lines.push('\tpublic static inline final COMMIT:String = ${quote(info.commit)};');
		lines.push('\tpublic static inline final SHORT_COMMIT:String = ${quote(info.shortCommit)};');
		lines.push('\tpublic static inline final BRANCH:String = ${quote(info.branch)};');
		lines.push('\tpublic static inline final TAG:String = ${quote(info.tag)};');
		lines.push('\tpublic static inline final DIRTY:Bool = ${info.dirty};');
		lines.push('\tpublic static inline final COMMIT_COUNT:Int = ${info.commitCount};');
		lines.push('\tpublic static inline final COMMIT_DATE:String = ${quote(info.commitDate)};');
		lines.push('\tpublic static inline final BUILD_DATE:String = ${quote(info.buildDate)};');
		lines.push('\tpublic static inline final BUILD_NUMBER:String = ${quote(info.buildNumber)};');
		lines.push('\tpublic static inline final CI:String = ${quote(info.ci)};');
		lines.push("}");
		lines.push("");
		var content = lines.join("\n");
		var directory = Path.directory(file);
		if (directory != "" && !FileSystem.exists(directory)) System.mkdir(directory);
		if (FileSystem.exists(file) && File.getContent(file) == content) return;
		File.saveContent(file, content);
	}

	private static function quote(value:String):String
	{
		var text = value == null ? "" : value;
		return '"' + StringTools.replace(StringTools.replace(text, "\\", "\\\\"), '"', '\\"') + '"';
	}
}
