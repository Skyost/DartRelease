import 'dart:io';

import 'package:test/test.dart';

/// Exercises the actual CLI with private packages and local-only Git remotes.
void main() {
  late Directory directory;
  late Directory remote;
  late File pubspec;
  late String original;

  Future<ProcessResult> run(String executable, List<String> arguments) => Process.run(
    executable,
    arguments,
    workingDirectory: directory.path,
    environment: {
      'GIT_ALLOW_PROTOCOL': 'file',
      'GIT_CONFIG_NOSYSTEM': '1',
      'GIT_CONFIG_GLOBAL': '${directory.path}/.git/no-global-config',
      'DART_SUPPRESS_ANALYTICS': 'true',
    },
    runInShell: Platform.isWindows,
  );

  Future<String> git(List<String> arguments) async {
    final result = await run('git', arguments);
    expect(result.exitCode, 0, reason: '${arguments.join(' ')}\n${result.stderr}');
    return result.stdout.toString().trim();
  }

  Future<ProcessResult> release([List<String> args = const []]) => run('dart', [
    '--packages=${File('.dart_tool/package_config.json').absolute.path}',
    File('bin/release.dart').absolute.path,
    '--yes',
    ...args,
  ]);

  Future<void> reject(String hook) async {
    final file = File('${directory.path}/.git/hooks/$hook');
    file.writeAsStringSync('#!/bin/sh\nexit 1\n');
    if (!Platform.isWindows) {
      expect((await run('chmod', ['+x', file.path])).exitCode, 0);
    }
  }

  setUp(() async {
    final root = Directory.systemTemp.createTempSync('release_git_test_');
    addTearDown(() => root.deleteSync(recursive: true));
    directory = Directory('${root.path}/work')..createSync();
    remote = Directory('${root.path}/remote.git');
    await git(['init', '-b', 'main']);
    await git(['config', 'user.name', 'Release Test']);
    await git(['config', 'user.email', 'release@example.invalid']);
    await git(['config', 'core.autocrlf', 'false']);
    await git(['init', '--bare', remote.path]);
    await git(['remote', 'add', 'origin', remote.path]);
    original = 'name: sample\nversion: 1.2.3\npublish_to: none\nenvironment:\n  sdk: ^3.12.0\n';
    pubspec = File('${directory.path}/pubspec.yaml')..writeAsStringSync(original);
    File('${directory.path}/.gitignore').writeAsStringSync('.dart_tool/\npubspec.lock\n');
    await git(['add', '.']);
    await git(['commit', '-m', 'chore: Initial commit.']);
    await git(['tag', '1.2.3']);
    await git(['commit', '--allow-empty', '-m', 'fix: Fixed a bug.']);
    await git(['push', 'origin', 'main', '--tags']);
  });

  test('a rejected commit restores the release paths and keeps unrelated staged work', () async {
    await reject('pre-commit');
    File('${directory.path}/other.txt').writeAsStringSync('unrelated');
    await git(['add', 'other.txt']);
    final result = await release(['-p', 'read-pubspec,find-changes,new-version,ask-ignored-scopes-types-hashes,write-changelog,update-pubspec,commit-and-push']);
    expect(result.exitCode, 1);
    expect(result.stderr, contains('Commit failed.'));
    expect(pubspec.readAsStringSync(), original);
    expect(await git(['status', '--porcelain']), 'A  other.txt');
    expect(await git(['show', ':other.txt']), 'unrelated');
  });

  test('a rejected push keeps the release commit and a clean working tree', () async {
    await reject('pre-push');
    final result = await release();
    expect(result.exitCode, 1);
    expect(result.stderr, contains('Push failed.'));
    expect(await git(['show', 'HEAD:pubspec.yaml']), contains('version: 1.2.4'));
    expect(await git(['show', 'origin/main:pubspec.yaml']), contains('version: 1.2.3'));
    expect(await git(['status', '--porcelain']), isEmpty);
    expect(await git(['tag']), '1.2.3');
  });
}
