# 📖 `release` documentation

* [How it works](#how-it-works)
* [Command-line options](#command-line-options)
* [Configuration](#configuration)
  * [Changelog](#changelog)
  * [Version](#version)
  * [Git](#git)
  * [Checks](#checks)
  * [Other files](#other-files)
* [Github releases](#github-releases)
* [Usage in a CI](#usage-in-a-ci)
* [Usage from code](#usage-from-code)
  * [Running a release](#running-a-release)
  * [Writing your own process](#writing-your-own-process)

## How it works

A release is a sequence of **processes**, run in the following order. Each process can use what the
previous ones have produced (eg. the new version), and is skipped when it has nothing to do.

| Id                                | What it does                                                                                                                                                    | Skipped when                                                     |
|-----------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------|------------------------------------------------------------------|
| `read-pubspec`                    | Reads the current version and the configuration from _pubspec.yaml_.                                                                                           | Never (fails if there is no _pubspec.yaml_ or no version).        |
| `check-repository`                | Checks that the repository is ready for a release (see [Checks](#checks)). Fails before anything is modified.                                                  | All repository checks are disabled.                              |
| `find-changes`                    | Finds the last tag, and reads the Conventional Commits made since then. If there is no tag at all, proposes to create a `0.0.0` tag on the first commit.        | Never.                                                           |
| `new-version`                     | Proposes a new version (see [Version](#version)), that you can accept or replace.                                                                              | No changes have been read.                                       |
| `check-tag`                       | Checks the tag name and rejects existing tags locally and on the configured remote before writing release files.                                               | No new version has been chosen.                                  |
| `ask-ignored-scopes-types-hashes` | Asks for the commit scopes, types and hashes to hide from the changelog.                                                                                       | Never.                                                           |
| `write-changelog`                 | Adds an entry at the top of _CHANGELOG.md_ (creating it if needed).                                                                                            | No new version has been chosen.                                  |
| `update-pubspec`                  | Writes the new version to _pubspec.yaml_, and runs `dart pub get`.                                                                                             | No new version has been chosen.                                  |
| `update-flatpak`                  | Adds a `<release>` entry to your Flatpak metadata file.                                                                                                        | The file does not exist.                                         |
| `update-snapcraft`                | Writes the new version to your _snapcraft.yaml_ file.                                                                                                          | The file does not exist.                                         |
| `check-package`                   | Validates the prepared package with `dart pub publish --dry-run`, before committing anything.                                                                  | `checks.pubPublishDryRun` is disabled, or `publish_to: none`.     |
| `commit-and-push`                 | Asks to commit the modified files, then to push them.                                                                                                          | No file has been modified.                                       |
| `create-github-release`           | Asks to create a [Github release](#github-releases) (and its tag) for the pushed commit.                                                                       | No Github repository is configured, or nothing has been pushed.  |
| `create-tag`                      | Asks to create a tag (and to push it, if the commit has been pushed).                                                                                          | Nothing has been committed, or a Github release has been created. |
| `pub-publish`                     | Asks to publish the package with `dart pub publish`.                                                                                                           | The _pubspec.yaml_ contains `publish_to: none`.                  |

If a process fails before the commit succeeds, `release` restores the modified files.
If the commit itself fails, it also clears only the changes it staged.
If a push fails, the commit or tag stays available locally. The error message includes the Git
command to retry the push.

After a partial release, check the summary before retrying. For example, if Github rejects the
release, `--yes` can still push a tag and publish the package. The command exits with code `1`
and lists the steps that succeeded.

> [!NOTE]  
> The changelog is generated from your commit messages, which must follow the
> [Conventional Commits](https://conventionalcommits.org) format (eg. `feat(cli): Added colors.`).
> Other commits are ignored. Breaking changes are detected using `!` (eg. `feat!: ...`) or a
> `BREAKING CHANGE:` footer.

## Command-line options

| Option              | Description                                                                                                       |
|---------------------|-------------------------------------------------------------------------------------------------------------------|
| `--dry-run`         | Only displays what would be done, without modifying anything (files, Git repository, Github or pub.dev).         |
| `-y`, `--yes`       | Answers "yes" to every question and accepts the default values (non-interactive mode).                            |
| `--version`         | The new version. If not specified, a version is proposed based on the changes.                                    |
| `--ignore-scopes`   | Comma separated list of commit scopes to hide from the changelog (overrides `defaultIgnoredScopes`).              |
| `--ignore-types`    | Comma separated list of commit types to hide from the changelog (overrides `defaultIgnoredTypes`).                |
| `--ignore-hashes`   | Comma separated list of commit hashes to hide from the changelog. Abbreviated hashes are accepted.                |
| `-p`, `--processes` | Comma separated list of the [processes](#how-it-works) to run, by id. Defaults to all of them.                    |
| `-v`, `--verbose`   | Shows more detailed logs (including the commands that are run).                                                   |
| `-h`, `--help`      | Prints the help message.                                                                                          |

With `--processes`, list each step once and include its prerequisites in execution order.
The CLI checks the entire list before running the first step. An invalid selection exits
with code `64`. Include `check-tag` after `new-version` when preparing a tagged release.

For example :

```shell
# Release version 1.0.0, without hiding any type from the changelog.
dart run release --version 1.0.0 --ignore-types ''

# Only update the changelog and the pubspec.yaml file.
dart run release -p read-pubspec,find-changes,new-version,ask-ignored-scopes-types-hashes,write-changelog,update-pubspec

# Update the changelog and the pubspec.yaml file, then commit, push and tag the release (without any Github release).
dart run release -p read-pubspec,find-changes,new-version,check-tag,ask-ignored-scopes-types-hashes,write-changelog,update-pubspec,commit-and-push,create-tag
```

The prerequisites of each process are :

| Process                                                  | Requires                                                                                    |
|----------------------------------------------------------|---------------------------------------------------------------------------------------------|
| Every process using the _pubspec.yaml_ file              | `read-pubspec`                                                                              |
| `new-version`                                            | `find-changes`                                                                              |
| `check-tag`, `update-pubspec`, `update-snapcraft`        | `new-version`                                                                               |
| `write-changelog`, `update-flatpak`                      | `new-version`, `ask-ignored-scopes-types-hashes`                                            |
| `commit-and-push`                                        | At least one of `write-changelog`, `update-pubspec`, `update-flatpak` or `update-snapcraft` |
| `create-github-release`, `create-tag`                    | `new-version`, `commit-and-push`                                                            |

When answering a question, an empty answer selects the default value (in uppercase, eg. `(Y/n)`).
If the standard input is closed, every question is answered with "no", unless `--yes` is given.

The exit code is `0` on success, `1` if a process has failed and `64` if the arguments are invalid.

## Configuration

Everything is configured in a `release` section of your _pubspec.yaml_ file. Every field is
optional : here are all of them, with their default values.

```yaml
release:
  changelog:
    header: '# 📰 Changelog'
    defaultIgnoredScopes: ['docs', 'version', 'deps']
    defaultIgnoredTypes: ['test']
    entry:
      title: '## v{{ version }}'
      header: 'Released on {{ date | date: "MMMM d, yyyy" }}.'
      item: '* **{% if breaking %}BREAKING {% endif %}{{ type | upcase }}**: {{ description }} ({% if repo %}[#{{ hash }}](https://github.com/{{ repo }}/commit/{{ hash }}){% else %}#{{ hash }}{% endif %})'
      empty: 'No release note found for this version.'
      initial: '**Initial release**.'
  version:
    bumpMinorOnFeature: false
  git:
    github: null # Defaults to the top-level `repository` field.
    newVersionCommitMessage: 'chore(version): Updated version and changelog.'
    remoteName: 'origin'
    branch: null # Defaults to the current branch.
    tagPrefix: ''
  checks:
    cleanWorkingTree: true
    branch: true
    upToDate: true
    pubPublishDryRun: true
  snapcraftPath: './snap/snapcraft.yaml'
  flatpakPath: './flatpak/app.metainfo.xml'
```

### Changelog

| Field                  | Description                                                                                                         |
|------------------------|---------------------------------------------------------------------------------------------------------------------|
| `header`               | The first line of _CHANGELOG.md_. An existing changelog must start with it.                                         |
| `defaultIgnoredScopes` | The commit scopes hidden from the changelog by default.                                                             |
| `defaultIgnoredTypes`  | The commit types hidden from the changelog by default.                                                              |
| `entry.title`          | The title of an entry.                                                                                              |
| `entry.header`         | The text displayed under the title of an entry.                                                                     |
| `entry.item`           | A line of an entry (one per commit).                                                                                |
| `entry.empty`          | The content of an entry when all the commits have been hidden.                                                      |
| `entry.initial`        | The content of the first entry when all the commits have been hidden.                                               |

All these fields are [Liquid](https://shopify.github.io/liquid/) templates, rendered with the
following variables :

| Variable      | Description                                                       | Available in       |
|---------------|-------------------------------------------------------------------|--------------------|
| `version`     | The new version, without its build number (eg. `1.2.0-beta.1`).   | All templates.     |
| `build`       | The build number of the new version, as a list (eg. `[42]`).       | All templates.     |
| `date`        | The release date.                                                 | All templates.     |
| `repo`        | The Github repository (eg. `me/my_app`), if any.                  | All templates.     |
| `type`        | The commit type (eg. `feat`).                                     | `entry.item` only. |
| `description` | The commit description.                                           | `entry.item` only. |
| `hash`        | The abbreviated commit hash.                                      | `entry.item` only. |
| `breaking`    | Whether the commit is a breaking change.                          | `entry.item` only. |

Commits are grouped by type, in the following order : `feat`, `fix`, `chore`, `refactor`, `test`,
`ci`, then any other type alphabetically.

### Version

The proposed version depends on the changes since the last release :

| Changes                                          | Before `1.0.0`        | After `1.0.0`         |
|--------------------------------------------------|-----------------------|-----------------------|
| First release (last tag is `0.0.0`)               | `0.1.0`               | `0.1.0`               |
| At least one breaking change                     | Minor (`0.2.3` → `0.3.0`) | Major (`1.2.3` → `2.0.0`) |
| At least one feature, with `bumpMinorOnFeature`  | Patch (`0.2.3` → `0.2.4`) | Minor (`1.2.3` → `1.3.0`) |
| Anything else                                    | Patch (`0.2.3` → `0.2.4`) | Patch (`1.2.3` → `1.2.4`) |

In all cases, the build number is incremented, if any (`1.2.3+4` → `1.2.4+5`). You can always type
another version when it is proposed, or use the `--version` option.

| Field                | Description                                                                 |
|----------------------|-----------------------------------------------------------------------------|
| `bumpMinorOnFeature` | Whether a feature should bump the minor version (only after `1.0.0`).        |

### Git

| Field                     | Description                                                                                                                            |
|---------------------------|----------------------------------------------------------------------------------------------------------------------------------------|
| `github`                  | The Github repository (eg. `https://github.com/me/my_app`). Defaults to the top-level `repository` field of the _pubspec.yaml_.         |
| `newVersionCommitMessage` | The message of the release commit.                                                                                                     |
| `remoteName`              | The name of the Git remote to push to.                                                                                                 |
| `branch`                  | The branch to push, and to release from (see [Checks](#checks)). Defaults to the current branch.                                       |
| `tagPrefix`               | The prefix of the version tags (eg. `v` for `v1.2.0`). Used when looking up the last release and creating the new tag. |

Tags are named after the version, including its pre-release but not its build number (eg.
`1.2.0-beta.1` for the `1.2.0-beta.1+4` version). If no tag matches the prefix, the tool looks for a reachable tag
ending in the current package version. This lets you switch prefixes without restarting at
`0.1.0`.

The `check-tag` step also runs during previews. It uses `git ls-remote` to check the tag on
the configured remote without fetching it. If that remote exists but cannot be queried,
the release stops before writing any files.

> [!NOTE]  
> The `git.remote` field, used by previous versions to configure the branch to push, is still
> supported, but deprecated in favor of `git.branch`.

### Checks

The first three checks are made by the `check-repository` process, before anything is modified.
The last one is made by the `check-package` process, once the files have been updated but before
they are committed. Pub's warning about modified files is not shown when it only lists the files
written by the release. Set `checks: false` to disable all of them.

| Field              | Description                                                                                                             |
|--------------------|-------------------------------------------------------------------------------------------------------------------------|
| `cleanWorkingTree` | Checks that there are no uncommitted changes (untracked files are ignored).                                             |
| `branch`           | Checks that the current branch is the configured `git.branch`. Has no effect if no branch is configured.                |
| `upToDate`         | Fetches the remote branch, and checks that the current branch is not behind it.                                         |
| `pubPublishDryRun` | Runs `dart pub publish --dry-run` on the prepared package (unless `publish_to: none`). Warnings are displayed, but do not prevent the release. |

In dry run mode, the checks that would need to fetch the remote branch or to resolve the
dependencies are only displayed.

### Other files

| Field           | Description                                                                                                     |
|-----------------|-----------------------------------------------------------------------------------------------------------------|
| `snapcraftPath` | The path of your _snapcraft.yaml_ file, whose `version` field is updated.                                       |
| `flatpakPath`   | The path of your Flatpak [metainfo](https://www.freedesktop.org/software/appstream/docs/) file, where a `<release>` entry is added (keeping its formatting). |

## Github releases

To create Github releases, `release` needs a Github token. It is read from the following sources,
in this order :

1. a `GITHUB_PAT` (or `GITHUB_TOKEN`) variable in a _.env_ file, at the root of your project ;
2. the `GITHUB_PAT` (or `GITHUB_TOKEN`) environment variable ;
3. the [Github CLI](https://cli.github.com) (`gh auth token`), if you are logged in.

To create a token, go to
[https://github.com/settings/personal-access-tokens/new](https://github.com/settings/personal-access-tokens/new) :

* choose any **name**, **description** and **expiration date** ;
* in **Repository access**, select **Only select repositories**, then choose your repository ;
* in **Permissions**, click **Add permissions**, then set **Contents** to _Read and write_ (and
  **Metadata** to _Read-only_) ;
* click **Generate token**, and add it to your _.env_ file :

```env
GITHUB_PAT=github_pat_...
```

_[Here](https://github.com/user-attachments/assets/2e2d49cb-f8f7-400f-8b1d-928c8fc78adc) is a
screenshot of a working setup._

> [!CAUTION]  
> This token should **never be shared**. Be sure to exclude the _.env_ file from version control
> (eg. by adding it to your _.gitignore_).

The Github release is created on the pushed release commit, with the changelog entry as its
description. Pre-releases (eg. `2.0.0-beta.1`) are marked as such. If the release cannot be created,
`release` proposes to create a Git tag instead.

## Usage in a CI

With `--yes`, `release` runs without asking anything. For example, in a manually triggered Github
Actions workflow :

```yaml
name: Release

on:
  workflow_dispatch:
    inputs:
      version:
        description: 'The new version (leave empty to use the proposed one).'
        required: false

jobs:
  release:
    runs-on: ubuntu-latest
    permissions:
      contents: write
      id-token: write # Required to publish to pub.dev.
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0 # The whole history and the tags are needed.
      - uses: dart-lang/setup-dart@v1
      - run: dart pub get
      - name: Configure Git
        run: |
          git config user.name "github-actions[bot]"
          git config user.email "github-actions[bot]@users.noreply.github.com"
      - name: Release
        run: dart run release --yes ${{ inputs.version && format('--version {0}', inputs.version) || '' }}
        env:
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

> [!NOTE]  
> Publishing to pub.dev from Github Actions requires to enable
> [automated publishing](https://dart.dev/tools/pub/automated-publishing) for your package, and to
> allow the event that triggers your workflow (here, `workflow_dispatch`). If you do not want to
> publish from your CI, add `publish_to: none` to your _pubspec.yaml_, or use `-p` to select the
> processes to run.

## Usage from code

To use `release` from your own code, add it as a regular dependency (not only a dev dependency) :

```shell
dart pub add release
```

The API reference is available on [pub.dev](https://pub.dev/documentation/release/latest/), and a
complete example is available in [example/example.dart](https://github.com/Skyost/DartRelease/blob/main/example/example.dart).

### Running a release

```dart
import 'package:release/release.dart';

Future<void> main() async {
  Release release = Release(
    // Defaults to `ReleaseProcess.allProcesses`.
    processes: ReleaseProcess.allProcesses,
    // The equivalent of the command-line options.
    options: const ReleaseOptions(
      dryRun: true,
      assumeYes: false,
      ignoredTypes: ['test', 'ci'],
    ),
    onResult: (process, result) {
      if (result is ReleaseProcessResultError) {
        print('"${process.id}" has failed : ${result.error}');
      }
    },
  );
  bool success = await release.release();
  print(success ? 'Released !' : 'Release failed.');
}
```

### Writing your own process

A process is a class mixing in `ReleaseProcess`. It receives the values produced by the previous
processes, and returns a `ReleaseProcessResult` :

| Result                                           | Meaning                                                                                                 |
|--------------------------------------------------|---------------------------------------------------------------------------------------------------------|
| `ReleaseProcessResultSuccess(value: ...)`        | The process has succeeded. Its value is given to the next processes.                                    |
| `ReleaseProcessResultCancelled()`                | The process has been skipped. Use `stop: true` to stop the release, without considering it as failed.   |
| `ReleaseProcessResultError(error: ...)`          | The process has failed, and the release stops. Use `stop: false` to run the next processes anyway.      |

Exceptions thrown by a process are converted to errors. Some useful members :

* `findValue<T>(previousValues)` returns the value of type `T` produced by a previous process (eg.
  `NewVersion`, `ChangeLogEntry`, `CommitPushResult`, ...) ;
* `readOptions(previousValues)` returns the `ReleaseOptions` (eg. to support dry runs) ;
* mixing in `PubspecDependantReleaseProcess` gives access to the _pubspec.yaml_ content, and to
  the `release` section with `readConfig(pubspecContent)` ;
* `cmd` displays messages (`info`, `success`, `warning`, `error`, `dryRun`), asks questions
  (`askQuestion`) and runs commands (`run`).

If your process modifies some files, make its value mix in `ReleaseProcessModifiedFiles` : they
will be committed by the `commit-and-push` process, and restored if the release fails before.

```dart
class WriteVersionFileProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  const WriteVersionFileProcess();

  @override
  String get id => 'write-version-file';

  @override
  ReleaseProcessResult runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) {
    NewVersion? newVersion = findValue<NewVersion>(previousValues);
    if (newVersion == null) {
      return const ReleaseProcessResultCancelled();
    }
    String path = readConfig(pubspecContent)['versionFile'] ?? 'lib/src/version.dart';
    if (readOptions(previousValues).dryRun) {
      cmd.dryRun('Would write version "${newVersion.version}" to "$path".');
      return ReleaseProcessResultSuccess(value: VersionFileWritten(path: path));
    }
    File file = File(path);
    String? originalContent = file.existsSync() ? file.readAsStringSync() : null;
    file.writeAsStringSync("const String packageVersion = '${newVersion.version}';\n");
    return ReleaseProcessResultSuccess(
      value: VersionFileWritten(path: path, originalContents: {path: originalContent}),
    );
  }
}

class VersionFileWritten with ReleaseProcessResultValue, ReleaseProcessModifiedFiles {
  final String path;

  @override
  final Map<String, String?> originalContents;

  const VersionFileWritten({required this.path, this.originalContents = const {}});

  @override
  List<String> get modifiedFiles => [path];
}
```

Then, insert it in the list of processes (eg. right after `UpdatePubspecProcess`) :

```dart
Release release = Release(
  processes: [
    for (ReleaseProcess process in ReleaseProcess.allProcesses) ...[
      process,
      if (process is UpdatePubspecProcess) const WriteVersionFileProcess(),
    ],
  ],
);
```
