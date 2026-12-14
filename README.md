# 📦 `release` utility

[![Pub Likes](https://img.shields.io/pub/likes/release?style=flat-square)](https://pub.dev/packages/release/score)
[![Pub Points](https://img.shields.io/pub/points/release?style=flat-square)](https://pub.dev/packages/release/score)
[![MIT License](https://img.shields.io/badge/License-MIT-yellow.svg?style=flat-square)](#license)

`release` is a small command-line tool that releases your Dart and Flutter apps in one command.
Based on your [Conventional Commits](https://conventionalcommits.org), it :

* checks that your repository is ready for a release ;
* proposes a new version and writes your _CHANGELOG.md_ ;
* updates _pubspec.yaml_ (and your Snapcraft / Flatpak files, if any) ;
* commits, pushes and creates a Github release (or a tag) ;
* publishes your package to [pub.dev](https://pub.dev).

Every step is confirmed by you, and almost everything is configurable.

## Getting started

Add `release` to your dev dependencies :

```shell
dart pub add dev:release
```

Then, from the root of your project :

```shell
# See what would be done, without modifying anything.
dart run release --dry-run

# Release !
dart run release
```

<details>

<summary>Example output</summary>

```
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

To create Github releases, put a [Github token](https://github.com/Skyost/DartRelease/blob/main/DOCUMENTATION.md#github-releases)
in a _.env_ file (`GITHUB_PAT=...`), or simply log in using the [Github CLI](https://cli.github.com).

## Configuration

Everything is optional, and goes in a `release` section of your _pubspec.yaml_. For example :

```yaml
release:
  changelog:
    header: '# 📰 my_app changelog'
    defaultIgnoredScopes: ['docs', 'version', 'deps']
  git:
    branch: 'main'
    tagPrefix: 'v'
```

## Documentation

The [documentation](https://github.com/Skyost/DartRelease/blob/main/DOCUMENTATION.md) covers :

* [how a release works](https://github.com/Skyost/DartRelease/blob/main/DOCUMENTATION.md#how-it-works), step by step ;
* [the command-line options](https://github.com/Skyost/DartRelease/blob/main/DOCUMENTATION.md#command-line-options),
  including the non-interactive mode for CIs ;
* [every configuration field](https://github.com/Skyost/DartRelease/blob/main/DOCUMENTATION.md#configuration) ;
* [how to use `release` from your code](https://github.com/Skyost/DartRelease/blob/main/DOCUMENTATION.md#usage-from-code),
  and how to add your own steps.

`release` is already used by some of my projects, such as [Open Authenticator](https://github.com/Skyost/OpenAuthenticator),
[Scriny](https://github.com/Skyost/Scriny) and [Beerstory](https://github.com/Skyost/Beerstory).

## License

This project is licensed under the [MIT License](https://github.com/Skyost/DartRelease/blob/main/LICENSE).

## Contributions

You can [fork it](https://github.com/Skyost/DartRelease/fork), [submit an issue](https://github.com/Skyost/DartRelease/issues/new/choose)
or [donate](https://paypal.me/Skyost) to support the developer.
