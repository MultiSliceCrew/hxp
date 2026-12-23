1.9.0 (12/23/2026)
------------------

* Added `PackageInstaller`, which installs the libraries of `.hxpkg` at the same time, straight at the wanted commit without history, and tries failed downloads again. `hxp pkg install` uses it and takes `--jobs=8`, `--attempts=3` and `--skip-submodules=lime`
* Added `NativeLibrary` to show what takes space inside a `.so` (code, exception tables, relocations, symbols, debug information) and what can be made smaller
* `PackageSize` reads only the index of the package, so a 1 GB APK takes a tenth of a second instead of being loaded whole, looks inside its native libraries and gives advice. `hxp size` also takes a `.so`
* Added `Parallel.each()` to run any function over a list on several threads
* `hxp pkg` and `hxp size` work in folders that have a `project.hxp` or `script.hxp`

1.8.0 (12/20/2026)
------------------

* Added `FileSync` to copy only new and changed files into a folder and remove the ones that are gone
* Added `ArtifactCache` to keep the outputs of slow steps by the hash of their inputs and put them back instead of running the step
* Added `AssetTools` to check assets (broken JSON, empty files, names that differ by case, oversized textures, duplicates), optimize PNGs with oxipng, optipng or pngcrush, write manifests and pack zips
* Added `AndroidTools` to find and check the SDK, NDK, build tools, platforms and Java, make version codes, read signing settings from CI secrets and verify APKs
* Added `AppleTools` to check Xcode, set the version and build number in Info.plist, and install certificates and provisioning profiles from CI secrets
* Added `PackageSize` to show what takes space inside an APK, AAB or IPA and compare it with an older build
* Added `ErrorHints` to explain common Haxe, hxcpp, Gradle and Xcode errors in plain words
* Added `BuildReport` to time steps, list outputs with their size change and write the CI job summary
* Added `hxp assets`, `hxp size`, `hxp doctor` and `hxp explain`

1.7.0 (12/08/2026)
------------------

* Added `HxPKG` to read, check, install, edit and lock `.hxpkg` packages with profiles, and convert `hmm.json` with `fromHmm()`
* Added `hxp pkg check|install|lock|set|from-hmm|list`, where `+profile` adds a profile's packages to the default ones
* `HxPKG.installPackage()` moves an installed git library to the wanted commit in place before cloning it again

1.6.0 (11/30/2026)
------------------

* Added `Tasks`, a task runner with dependencies, cycle checks, aliases, timings, a task list and skipping when input files did not change
* Added `Glob` with `*`, `**`, `?`, character classes, `{a,b}` groups and `!` negation, plus `find()`, `filter()` and `.gitignore`-style ignore files
* Added `CI` to detect GitHub Actions, GitLab CI, Azure Pipelines, CircleCI, Travis, AppVeyor, Bitrise, Jenkins, Codemagic and Buildkite, with branch, commit, tag, pull request, run URL, log groups, annotations, masks, step outputs, environment and path updates, job summaries and cache keys
* Added `Hmm` to read, check, install, edit and lock `hmm.json` dependencies, keeping the file's indentation and key order
* Added `System.exec()`, `retry()`, `zipDirectory()` and `timestamp()`

1.5.1 (11/30/2026)
------------------

* Removed `Script.hasDefine()` and `Script.getDefine()`, which broke projects that already declare them (such as Lime `project.hxp` files); use `Script.defineValue()` or `defines`

1.5.0 (11/30/2026)
------------------

* Fix `haxelib run hxp`, which imported the removed `InterpHelper`; the command-line tools are now built into `run.n`
* Added `hxp init [file]` to create a script and `hxp --version`
* Added `Cache` to skip build steps when their files did not change
* Added `System.parallel()`, `getEnv()`, `loadEnvFile()`, `download()` and `extract()`
* Added `Script.hasFlag()`, `defineValue()`, `hasOption()`, `getOption()`, `getOptions()`, `getIntOption()` and `getBoolOption()`
* Fix `-D name=value` storing the whole argument as the define name

1.4.0 (11/30/2026)
------------------

* Added `Git` with repository checks, commit hash, branch, tag, describe, local changes, changed files, commit count, date and message, remotes and web URLs
* Added `Haxelib.getLibraryFolder()`, `isInstalled()`, `getDevPath()`, `getCurrentVersion()`, `getActivePath()`, `getGitPath()`, `getGitCommit()`, `getGitRemoteURL()` and `readInfo()`
* Added `System.which()`, `commandExists()`, `readJSON()`, `writeJSON()`, `listFiles()`, `getDirectorySize()`, `getFileHash()`, `formatBytes()` and `measure()`
* Added `Log.success()` and `Log.section()`
* The library now lives at MultiSliceCrew/hxp

1.3.2 (11/24/2026)
------------------

* Fix `System.openURL()` on Linux, where xdg-open got `&` as an argument and its error stopped the caller
* Fix `Haxelib.getPath()` reporting an installed library as missing instead of naming its missing dependency
* Fix `System.runProcess()` leaving the working directory changed when the process fails
* Fix `HXML.debug = false` still adding `-debug`
* Skip empty lines and comments in `HXML.fromString()`

1.3.1 (10/29/2025)
------------------

* Fix for running 32-bit operating system with 64-bit kernel on Raspberry Pi
* Fix \r\n line break handling
* Fix detection of ARMV7 and armv8l strings for host architecture
* Fix Node.js detection to fall back to system path when Lime doesn't bundle it
* Fix detection of drive letter on Windows in `Path.isAbsolute()`

1.3.0 (06/26/2023)
------------------

* Added `ARM64` to `HostArchitecture`


1.2.2 (11/17/2021)
------------------

* Fix Std.is warning in Haxe 4.1


1.2.1 (01/01/2021)
------------------

* Fix line ending for `hxp` alias shell script


1.2.0 (12/21/2020)
------------------

* Added `hxml.getClassPaths`
* Added `Path.startsWith`


1.1.6 (12/19/2020)
------------------

* Fixed a regression in support for Haxe 3


1.1.5 (12/11/2020)
------------------

* Improved the behavior of `System.runScript`


1.1.4 (09/19/2019)
------------------

* Fixed support for 64-bit Neko on Windows (included in Haxe 4 RC 4)
* Fixed an issue using `hxp.Log` on the HL target


1.1.3 (09/05/2019)
------------------

* Removed deprecated `StringTools` methods in Haxe 4
* Improved `hxml.cp` to quote arguments only if there is a space
* Improved the performance of `System.mkdir` on existing folders
* Improved `System.getTemporaryFile` to remove extra slashes
* Fixed support for NDLLs that do not come from haxelib
* Fixed `System.hostArchitecture` on Windows in certain environments


1.1.2 (04/11/2019)
------------------

* Added 'lib' to native library search path


1.1.1 (04/11/2019)
------------------

* Improved support for Haxe 4
* Moved internal code style to use the Haxe "formatter" library for consistency


1.1.0 (02/12/2019)
------------------

* Added `System.deleteFile` and `System.renameFile`
* Added `System.makeDirectory` (alias for `System.mkdir`)
* Added `System.readBytes`/`System.readText`
* Added `System.writeBytes`/`System.writeText`


1.0.5 (10/30/2018)
------------------

* Fixed a remaining issue in Haxe 4 preview 5
* Removed Node binaries, moved to `http-server` project


1.0.4 (10/30/2018)
------------------

* Fixed a regression between Haxe 4 preview 4 and Haxe 4 preview 5
* Fixed the behavior of `hxml.hasDefine` and `hxml.getDefine`
* Fixed setting `HXML` boolean arguments to false


1.0.3 (09/25/2018)
------------------

* Improved Haxe version check for script execution to occur on the user machine


1.0.2 (09/20/2018)
------------------

* Improved the default command name to be "default" when unspecified


1.0.1 (08/10/2018)
------------------

* Added `hxp --install-hxp-alias` for installing the `hxp` command alias
* Improved argument order by making script path the first optional argument


1.0.0 (08/06/2018)
------------------

* Initial release