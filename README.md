# 📦 `release` utility

[![Pub Likes](https://img.shields.io/pub/likes/release?style=flat-square)](https://pub.dev/packages/release/score)
[![Pub Points](https://img.shields.io/pub/points/release?style=flat-square)](https://pub.dev/packages/release/score)
[![MIT License](https://img.shields.io/badge/License-MIT-yellow.svg?style=flat-square)](#license)

The `release` utility is, as its name suggests, a small command-line tool that helps you quickly
release your Dart apps.

It takes care of :

* Reading the _pubspec.yaml_ file to find the current version.
* Checking that everything is ready for a release (clean working tree, branch up to date, ...).
* Detecting changes since the last `release` run.
* Bumping the version and version code, including marking breaking changes.
* Writing the changes to the _CHANGELOG.md_ file.
* Updating _pubspec.yaml_, _snap/snapcraft.yaml_ and your Flatpak metadata file.
* Committing and pushing the changes.
* Creating a Github release, or just a tag if no Github release has been created.
* Publishing to [pub.dev](https://pub.dev), if no `publish_to: none` is specified in the
  _pubspec.yaml_.

If something goes wrong before the changes are committed, the modified files are restored.

Also : almost everything is configurable.

> [!WARNING]  
> Currently, `release` has only been tested on Windows and Linux.
> Feel free to try it on other platforms and share your feedback !

## Getting Started

### Installation

For most users, simply run the following commands :

```shell
dart pub add dev:release
dart pub get
```

> [!NOTE]  
> You can add it as a regular dependency by removing the `dev:` prefix. This will allow you to use
> the [`Release`](https://github.com/Skyost/DartRelease/blob/main/lib/src/release.dart) class
> directly in your code.

### Usage

It's as simple as :

```shell
dart run release
```

The utility will guide you through the release process. Note that in order to generate your
_CHANGELOG.md_ file, `release` requires your commits to follow the
[Conventional Commits](https://conventionalcommits.org) format.

Before releasing for real, you can see what would be done using :

```shell
dart run release --dry-run
```

Here is an example output :

<details>

<summary>Example</summary>

```
D:\Projects\Flutter\Project>dart run release
Building package executable...
Built release:release.
Successfully read pubspec.yaml.
Current version is "0.1.0".
Checking that everything is ready for a release...
Done.
Last tag is "0.1.0".
Found 3 changes. No breaking change detected.
Proposed new version is "0.1.1", enter "Y" to continue or type a new version proposal. Type "N" to cancel. Y
Enter a comma separated list of scopes to ignore (default is "docs, version, deps"), "none" to ignore nothing or "Y" to continue. Y
Enter a comma separated list of types to ignore (default is "test"), "none" to ignore nothing or "Y" to continue. Y
Do you want to ignore some other specific commits ? (y/N) N
Writing changelog content...
Done.
Writing version to "pubspec.yaml" and running `dart pub get`...
Done.
Do you want to commit the changes ? (Y/n) Y
Committing changes...
Done.
Do you want to push the changes ? (Y/n) Y
Pushing...
Done.
Do you want to create a Github release ? (Y/n) Y
Creating a release on Github...
Done.
Github release : https://github.com/me/my_app/releases/tag/0.1.1.
Fetching tags...
Done.
Do you want to publish the new version on pub.dev ? (Y/n) Y
Publishing...
Done.
Package : https://pub.dev/packages/my_app.
```

</details>

### Options

| Option                  | Description                                                                                                       |
|-------------------------|-------------------------------------------------------------------------------------------------------------------|
| `--dry-run`             | Only displays what would be done, without modifying anything.                                                     |
| `-y`, `--yes`           | Answers "yes" to every question and accepts the default values (non-interactive mode, eg. for a CI).              |
| `--version`             | The new version. If not specified, a version is proposed based on the changes.                                    |
| `--ignore-scopes`       | Comma separated list of commit scopes to ignore in the changelog (overrides `defaultIgnoredScopes`).              |
| `--ignore-types`        | Comma separated list of commit types to ignore in the changelog (overrides `defaultIgnoredTypes`).                |
| `--ignore-hashes`       | Comma separated list of commit hashes to ignore in the changelog.                                                 |
| `-p`, `--processes`     | Comma separated list of processes to run (eg. `read-pubspec,find-changes,new-version`). Run `--help` for the ids. |
| `-v`, `--verbose`       | Shows more detailed logs.                                                                                         |

For example, to release a specific version without any question :

```shell
dart run release --yes --version 1.0.0
```

> [!NOTE]  
> Without `--yes`, if the standard input is closed, every question is answered with "no".

### Configuration

You can configure the `release` utility directly in your _pubspec.yaml_ file.
Here's an example :

```yaml
name: my_app
description: my_app_description
version: 0.0.1
repository: https://github.com/me/my_app

# Other values, like dependencies and dev dependencies.

# Every field is optional.
release:
  changelog:
    header: '# 📰 my_app changelog'
    defaultIgnoredScopes: ['docs', 'version', 'deps'] # This is the default.
    defaultIgnoredTypes: ['test'] # This is the default.
    # Entries are processed using the Liquid template engine.
    entry:
      title: '## v{{ version }}' # This is the default.
      header: 'Released on {{ date | date: "MMMM d, yyyy" }}.' # This is the default.
      empty: 'No release note found for this version.' # This is the default.
      initial: '**Initial release**.' # This is the default.
      item: '* **{% if breaking %}BREAKING {% endif %}{{ type | upcase }}**: {{ description }} ({% if repo %}[#{{ hash }}](https://github.com/{{ repo }}/commit/{{ hash }}){% else %}#{{ hash }}{% endif %})' # This is the default.
  version:
    # Whether a feature should bump the minor version (only after 1.0.0, as before, the minor
    # version is reserved for breaking changes). Breaking changes always bump the major version
    # (or the minor version before 1.0.0).
    bumpMinorOnFeature: false # This is the default.
  git:
    github: https://github.com/me/my_app # Alternative to top-level `repository`.
    newVersionCommitMessage: 'chore(version): Updated version and changelog.' # This is the default.
    remoteName: 'origin' # This is the default.
    branch: 'main' # The branch to push and to release from. Defaults to the current branch.
    tagPrefix: '' # Prefix of the version tags (eg. 'v'). This is the default.
  # Checks that are made before releasing. Set `checks: false` to disable all of them.
  checks:
    cleanWorkingTree: true # No uncommitted changes. This is the default.
    branch: true # The current branch is the configured one (if any). This is the default.
    upToDate: true # The current branch is up to date with the remote one. This is the default.
    pubPublishDryRun: true # `dart pub publish --dry-run` succeeds (if the package is publishable). This is the default.
  snapcraftPath: './snap/snapcraft.yaml' # This is the default. Ignored if the file does not exist.
  flatpakPath: './flatpak/app.metainfo.xml' # This is the default. Ignored if the file does not exist.
```

> [!NOTE]  
> The `git.remote` field, used in previous versions to configure the branch to push, is still
> supported, but deprecated in favor of `git.branch`.

### Setting up Github Releases

To enable Github releases, go to
[https://github.com/settings/personal-access-tokens/new](https://github.com/settings/personal-access-tokens/new)
to create a new fine-grained personal access token.

* **Token name**: Choose any name you like.
* **Description**: Optional.
* **Expiration date**: Set as preferred.

In the **Repository access** section, select **Only select repositories**, then choose your app's
repository.

In the **Permissions** section :

* Click **Add permissions**.
* Under **Contents** :
    * Set **Contents** to _Read and write_.
    * Set **Metadata** to _Read-only_.

_[Here](https://github.com/user-attachments/assets/2e2d49cb-f8f7-400f-8b1d-928c8fc78adc) is a
screenshot of my setup for the `release` utility._

Once done, click **Generate token**. Then create a _.env_ file at the root of your project folder
and add your Github token :

```env
GITHUB_PAT=github_pat_...
```

The token can also be given using the `GITHUB_PAT` (or `GITHUB_TOKEN`) environment variable.
If none of them is defined, `release` will try to use the [Github CLI](https://cli.github.com)
token (`gh auth token`).

> [!CAUTION]  
> This token should **never be shared**. Be sure to exclude the `.env` file from version control (
> e.g., by adding it to your `.gitignore`).

### Example

This utility is already in use in some of my apps and projects. Feel free to check out their
_CHANGELOG.md_, _pubspec.yaml_, and release pages :

* [Open Authenticator](https://github.com/Skyost/OpenAuthenticator)
* [Scriny](https://github.com/Skyost/Scriny)
* [Beerstory](https://github.com/Skyost/Beerstory)

## License

This project is licensed under
the [MIT License](https://github.com/Skyost/DartRelease/blob/main/LICENSE).

## Contributions

There are many ways to contribute to this project :

* [Fork it](https://github.com/Skyost/DartRelease/fork) on Github.
* [Submit an issue](https://github.com/Skyost/DartRelease/issues/new/choose) for a feature request
  or bug report.
* [Donate](https://paypal.me/Skyost) to support the developer.
