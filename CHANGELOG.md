# 📰 `release` utility changelog

## v0.3.0
Released on December 14, 2026.

* **FEAT**: Added a `--dry-run` option, that only displays what would be done. ([#d4d44df](https://github.com/Skyost/DartRelease/commit/d4d44df))
* **FEAT**: Added a non-interactive mode (`--yes`) and the `--version`, `--ignore-scopes`, `--ignore-types` and `--ignore-hashes` options. ([#c41d9e3](https://github.com/Skyost/DartRelease/commit/c41d9e3))
* **FEAT**: Added some checks before releasing (clean working tree, branch, up to date with remote and `dart pub publish --dry-run`), configurable in the `release.checks` section. ([#cd10a4e](https://github.com/Skyost/DartRelease/commit/cd10a4e))
* **FEAT**: Now committing every file declared as modified by a process (including custom ones), using `ReleaseProcessModifiedFiles.modifiedFiles`. ([#db9060b](https://github.com/Skyost/DartRelease/commit/db9060b))
* **FEAT**: Now reading the Github token from the environment variables and from the Github CLI as well. ([#e201e17](https://github.com/Skyost/DartRelease/commit/e201e17))
* **FEAT**: Now restoring the modified files when the release fails before committing them. ([#3328e3d](https://github.com/Skyost/DartRelease/commit/3328e3d))
* **FIX**: Bound releases and tags to the release commit and reported partial failures. ([#056e11a](https://github.com/Skyost/DartRelease/commit/056e11a))
* **FIX**: Checked local and remote tags before writing release files and handled prefix changes. ([#a028abd](https://github.com/Skyost/DartRelease/commit/a028abd))
* **FIX**: Fixed the existing changelog being truncated or corrupted when its header was not followed by exactly two line breaks. ([#1cfe806](https://github.com/Skyost/DartRelease/commit/1cfe806))
* **FIX**: Fixed the package link for hosts having a base path, the `dart pub get` message and running `dart` on Windows. ([#11f3210](https://github.com/Skyost/DartRelease/commit/11f3210))
* **FIX**: Fixed user input handling (case of entered scopes and types, empty answers, invalid versions and closed stdin). ([#17cd4df](https://github.com/Skyost/DartRelease/commit/17cd4df))
* **FIX**: Found the previous release when a closer tag only ends with the current version. ([#218a734](https://github.com/Skyost/DartRelease/commit/218a734))
* **FIX**: Hid pub's modified files warning when it only lists the files written by the release. ([#b64bbd9](https://github.com/Skyost/DartRelease/commit/b64bbd9))
* **FIX**: Improved changes detection and version bumping. ([#846f3f4](https://github.com/Skyost/DartRelease/commit/846f3f4))
* **FIX**: Kept CLI tokens out of verbose logs and skipped credential lookup during dry runs. ([#a331394](https://github.com/Skyost/DartRelease/commit/a331394))
* **FIX**: Kept expected Git exit codes out of verbose error output. ([#510db27](https://github.com/Skyost/DartRelease/commit/510db27))
* **FIX**: Kept prerelease suffixes and distinct commits with identical descriptions. ([#653cc02](https://github.com/Skyost/DartRelease/commit/653cc02))
* **FIX**: Now preserving the formatting of the metadata file and not writing empty release descriptions anymore. ([#6529e00](https://github.com/Skyost/DartRelease/commit/6529e00))
* **FIX**: Now rejecting unknown process ids, catching process exceptions and returning a non-zero exit code on failure. ([#18e3ddf](https://github.com/Skyost/DartRelease/commit/18e3ddf))
* **FIX**: Preserved commits after failed pushes and restored the index after failed commits. ([#29e6f7c](https://github.com/Skyost/DartRelease/commit/29e6f7c))
* **FIX**: Rejected incomplete and out-of-order process selections before running any steps. ([#a169426](https://github.com/Skyost/DartRelease/commit/a169426))
* **FIX**: Reported local tags and the retry command after rejected tag pushes. ([#f227408](https://github.com/Skyost/DartRelease/commit/f227408))
* **FIX**: Restored compatibility with existing prompt overrides and release result constructors. ([#ddbca2f](https://github.com/Skyost/DartRelease/commit/ddbca2f))
* **FIX**: Unified tag names between Github releases and local tags, and only created a Github release for pushed changes. ([#b4113c7](https://github.com/Skyost/DartRelease/commit/b4113c7))
* **FIX**: Validated the prepared package before committing and kept previews read-only. ([#d7c5126](https://github.com/Skyost/DartRelease/commit/d7c5126))
* **REFACTOR**: Followed the project code style in the recent changes. ([#4fbd5fc](https://github.com/Skyost/DartRelease/commit/4fbd5fc))
* **REFACTOR**: Moved comma separated lists parsing to a `String` extension. ([#a8463a7](https://github.com/Skyost/DartRelease/commit/a8463a7))
* **CI**: Added a workflow that analyzes and tests the project on Linux, Windows and macOS. ([#f7b43bb](https://github.com/Skyost/DartRelease/commit/f7b43bb))
* **DOCS**: Documented the `check-package` process and the pre-release suffix in changelog versions. ([#240af2c](https://github.com/Skyost/DartRelease/commit/240af2c))
* **DOCS**: Documented the prerequisites of each process, with a tagged release example. ([#ecacead](https://github.com/Skyost/DartRelease/commit/ecacead))
* **DOCS**: Made the README more concise, and moved the details to DOCUMENTATION.md. Added an example. ([#db159c0](https://github.com/Skyost/DartRelease/commit/db159c0))
* **DOCS**: Updated README (options, new configuration fields and Github token sources). ([#744f2fa](https://github.com/Skyost/DartRelease/commit/744f2fa))

## v0.2.0
Released on November 5, 2026.

* **FEAT**: Added a configurable fallback for empty release notes. ([#18f14be](https://github.com/Skyost/DartRelease/commit/18f14be))
* **FEAT**: Added a configurable initial release note. ([#35b3317](https://github.com/Skyost/DartRelease/commit/35b3317))
* **FEAT**: Added colors to console output. ([#f9e90d4](https://github.com/Skyost/DartRelease/commit/f9e90d4))
* **FEAT**: Displayed the package link after publication. ([#2840e13](https://github.com/Skyost/DartRelease/commit/2840e13))
* **FEAT**: Displayed the release link after publication. ([#815331e](https://github.com/Skyost/DartRelease/commit/815331e))
* **FIX**: Now accepting abbreviated and full hashes commits. ([#9b2fa2d](https://github.com/Skyost/DartRelease/commit/9b2fa2d))
* **FIX**: Now reading Github repository before asking to create a release. ([#d549446](https://github.com/Skyost/DartRelease/commit/d549446))
* **FIX**: Suggested 0.1.0 for the initial release. ([#b65f44c](https://github.com/Skyost/DartRelease/commit/b65f44c))
* **CHORE**: Updated messages and some default config values. ([#23c6a58](https://github.com/Skyost/DartRelease/commit/23c6a58))

## v0.1.11
Released on August 22, 2026.

* **FIX**: Fixed another bug occurring when pubspec did not contain a `repository` key. ([#cbc7d94](https://github.com/Skyost/DartRelease/commit/cbc7d94))

## v0.1.10
Released on August 15, 2026.

* **FIX**: Fixed a bug occurring when pubspec did not contain a `repository` key. ([#4bb0df7](https://github.com/Skyost/DartRelease/commit/4bb0df7))

## v0.1.9
Released on August 5, 2026.

* **CHORE**: Updated a documentation line to improve the pub.dev score. ([#fb1afa6](https://github.com/Skyost/DartRelease/commit/fb1afa6))

## v0.1.8
Released on June 2, 2026.

* **FEAT**: Added a filtering mechanism to `ChangeLogEntry` and encapsulated internal fields. ([#66e5ae0](https://github.com/Skyost/DartRelease/commit/66e5ae0))

## v0.1.7
Released on June 1, 2026.

* **FEAT**: Added support for ignoring specific commit hashes. ([#a71c7da](https://github.com/Skyost/DartRelease/commit/a71c7da))
* **FEAT**: Added the ability to hide commits from the changelog and improved change reporting. ([#cd57286](https://github.com/Skyost/DartRelease/commit/cd57286))
* **FEAT**: Improved command error handling, process cancellation flow, and initial tag creation. ([#a0ee403](https://github.com/Skyost/DartRelease/commit/a0ee403))
* **CHORE**: Updated SDK version and dependencies. ([#03f73f3](https://github.com/Skyost/DartRelease/commit/03f73f3))
* **REFACTOR**: Introduced `ReleaseProcessResultValue` mixin for type-safe process results. ([#e439360](https://github.com/Skyost/DartRelease/commit/e439360))

## v0.1.6
Released on December 23, 2025.

* **FEAT**: Added the ability to update Flatpak files. ([#ef51064](https://github.com/Skyost/DartRelease/commit/ef51064))
* **FEAT**: Now allowing to select the processes to run through the `-p` option. ([#ccd6597](https://github.com/Skyost/DartRelease/commit/ccd6597))
* **CHORE**: Correctly formatted the source files. ([#757f3fc](https://github.com/Skyost/DartRelease/commit/757f3fc))

## v0.1.5
Released on August 5, 2025.

* **FEAT**: Added the possibility to ignore some types. ([#d5a68a5](https://github.com/Skyost/DartRelease/commit/d5a68a5))
* **FIX**: Fixed a bug with ignored scopes. ([#821cbe2](https://github.com/Skyost/DartRelease/commit/821cbe2))

## v0.1.4
Released on August 4, 2025.

* **FIX**: Fixed a problem with the configuration section in the pubspec.yaml. ([#57ced23](https://github.com/Skyost/DartRelease/commit/57ced23))

## v0.1.3
Released on August 4, 2025.

* **CHORE**: Updated dependencies constraints to match the latest Flutter version. ([#5d58d45](https://github.com/Skyost/DartRelease/commit/5d58d45))

## v0.1.2
Released on August 4, 2025.

* **CHORE**: Updated the README.md and the pubspec.yaml. ([#d970a83](https://github.com/Skyost/DartRelease/commit/d970a83))

## v0.1.1
Released on August 4, 2025.

* **CHORE**: Updated the README.md and the pubspec.yaml. ([#54fee43](https://github.com/Skyost/DartRelease/commit/54fee43))

## v0.1.0
Released on August 4, 2025.

* First public release.
