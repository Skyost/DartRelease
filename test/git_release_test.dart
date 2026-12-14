import 'dart:io';

import 'package:test/test.dart';

/// Exercises the actual CLI with private packages and local-only Git remotes.
void main() {
  late Directory directory;
  late Directory remote;
  late File pubspec;
  late String original;
  late File cli;

  setUpAll(() async {
    final build = Directory.systemTemp.createTempSync('release_cli_test_');
    addTearDown(() => build.deleteSync(recursive: true));
    cli = File('${build.path}/release.dill');
    final result = await Process.run('dart', ['compile', 'kernel', 'bin/release.dart', '-o', cli.path], runInShell: Platform.isWindows);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  });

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

  Future<ProcessResult> release([List<String> args = const []]) => run('dart', [cli.path, '--yes', ...args]);

  Future<void> reject(String hook, {String script = 'exit 1'}) async {
    final file = File('${directory.path}/.git/hooks/$hook');
    file.writeAsStringSync('#!/bin/sh\n$script\n');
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

  test('a rejected tag push reports both the pushed commit and the local tag', () async {
    await reject('pre-push', script: 'if grep -q "^refs/tags/"; then exit 1; fi');
    final result = await release();
    expect(result.exitCode, 1, reason: '${result.stdout}\n${result.stderr}');
    expect(result.stderr, contains('git push origin refs/tags/1.2.4'));
    expect(result.stdout, contains('Commit pushed, Tag 1.2.4 created locally'));
    expect(await git(['rev-list', '-1', '1.2.4']), await git(['rev-parse', 'origin/main']));
    expect(await git(['--git-dir=${remote.path}', 'tag']), '1.2.3');
    expect(await git(['status', '--porcelain']), isEmpty);
  });

  test('invalid selections fail before running even the first selected step', () async {
    await git(['tag', '-d', '1.2.3']);
    final result = await release(['--processes', 'find-changes,write-changelog']);
    expect(result.exitCode, 64);
    expect(result.stderr, contains('read-pubspec'));
    expect(result.stderr, contains('new-version'));
    expect(await git(['tag']), isEmpty);
  });

  test('an existing local tag blocks the release before any commit or push', () async {
    final head = await git(['rev-parse', 'HEAD']);
    final result = await release(['--version', '1.2.3+5']);
    expect(result.exitCode, 1);
    expect(result.stderr, contains('Tag "1.2.3" already exists locally'));
    expect(await git(['rev-parse', 'HEAD']), head);
    expect(await git(['rev-parse', 'origin/main']), head);
    expect(await git(['status', '--porcelain']), isEmpty);
  });

  test('a preview detects remote-only collisions without fetching tags or writing files', () async {
    await git(['--git-dir=${remote.path}', 'tag', '1.2.4', 'main']);
    final result = await release(['--dry-run']);
    expect(result.exitCode, 1);
    expect(result.stderr, contains('Tag "1.2.4" already exists on "origin"'));
    expect(await git(['tag']), '1.2.3');
    expect(await git(['status', '--porcelain', '--ignored']), isEmpty);
  });

  test('a verbose preview reports available tags without printing errors or changing files', () async {
    final result = await release(['--dry-run', '--verbose']);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(result.stderr, isEmpty);
    expect(result.stdout, contains('Would create the "1.2.4" tag.'));
    expect(await git(['tag']), '1.2.3');
    expect(await git(['status', '--porcelain', '--ignored']), isEmpty);
  });

  test('switching prefixes uses the current release and pushes the next tag on the correct commit', () async {
    pubspec.writeAsStringSync('${original}release:\n  git:\n    tagPrefix: v\n');
    await git(['commit', '-am', 'chore: Prefix tags.']);
    final result = await release();
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(pubspec.readAsStringSync(), contains('version: 1.2.4'));
    final head = await git(['rev-parse', 'HEAD']);
    expect(await git(['--git-dir=${remote.path}', 'rev-list', '-1', 'v1.2.4']), head);
    expect(await git(['rev-parse', 'origin/main']), head);
    expect(await git(['status', '--porcelain']), isEmpty);
  });

  test('switching prefixes ignores closer tags that only end with the current version', () async {
    pubspec.writeAsStringSync('${original}release:\n  git:\n    tagPrefix: v\n');
    await git(['commit', '-am', 'chore: Prefix tags.']);
    await git(['tag', '11.2.3']);
    final result = await release(['--dry-run']);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    expect(result.stdout, contains('1.2.4'));
    expect(result.stdout, isNot(contains('v0.0.0')));
  });
}
