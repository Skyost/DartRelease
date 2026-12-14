import 'dart:io';

import 'package:pub_semver/pub_semver.dart';
import 'package:release/release.dart';
import 'package:test/test.dart';

import '../support/scripted_cmd.dart';

void main() {
  test('accepts the result constructors from 0.2.0', () {
    final tag = TagCreated(version: Version.parse('1.2.3-rc.1+4'));
    const release = GithubReleaseCreated(fetchResult: true);
    expect(tag.name, '1.2.3-rc.1');
    expect(release.fetchResult, isTrue);
  });

  PubspecContent pubspecContent({String? tagPrefix}) => PubspecContent.fromYaml({
    'version': '1.0.0',
    if (tagPrefix != null)
      'release': {
        'git': {'tagPrefix': tagPrefix, 'remoteName': 'upstream'},
      },
  }, '');

  test('is not proposed when the changes have not been committed', () async {
    for (final List<ReleaseProcessResultValue> values in [
      [pubspecContent(), NewVersion(version: Version.parse('1.2.3'))],
      [pubspecContent(), NewVersion(version: Version.parse('1.2.3')), const CommitPushResult(committed: false, pushed: false)],
    ]) {
      final ScriptedCmd cmd = ScriptedCmd(answers: ['y', 'y']);
      expect(await const CreateTagProcess().run(cmd, values), isA<ReleaseProcessResultCancelled>());
      expect(cmd.commands, isEmpty);
    }
  });

  test('is not proposed when a Github release has been created', () async {
    final ScriptedCmd cmd = ScriptedCmd(answers: ['y', 'y']);
    final ReleaseProcessResult result = await const CreateTagProcess().run(cmd, [
      pubspecContent(),
      NewVersion(version: Version.parse('1.2.3')),
      const CommitPushResult(committed: true, pushed: true),
      const GithubReleaseCreated(tagName: '1.2.3', fetchResult: true),
    ]);
    expect(result, isA<ReleaseProcessResultCancelled>());
    expect(cmd.commands, isEmpty);
  });

  test('creates a local tag, with the same name as the Github release would have', () async {
    final ScriptedCmd cmd = ScriptedCmd(answers: ['y']);
    final ReleaseProcessResult result = await const CreateTagProcess().run(cmd, [
      pubspecContent(),
      NewVersion(version: Version.parse('2.0.0-beta.1+3')),
      const CommitPushResult(committed: true, pushed: false, commitHash: 'abc1234'),
    ]);

    final TagCreated tag = (result as ReleaseProcessResultSuccess<TagCreated>).value;
    expect(tag.name, '2.0.0-beta.1');
    expect(tag.pushed, isFalse);
    expect(cmd.commands, [
      ['git', 'tag', '-a', '2.0.0-beta.1', 'abc1234', '-m', 'v2.0.0-beta.1'],
    ]);
  });

  test('creates and pushes the tag when the changes have been pushed', () async {
    final ScriptedCmd cmd = ScriptedCmd(answers: ['y', 'y']);
    final ReleaseProcessResult result = await const CreateTagProcess().run(cmd, [
      pubspecContent(tagPrefix: 'v'),
      NewVersion(version: Version.parse('1.2.3')),
      const CommitPushResult(committed: true, pushed: true),
    ]);

    expect((result as ReleaseProcessResultSuccess<TagCreated>).value.pushed, isTrue);
    expect(cmd.commands, [
      ['git', 'tag', '-a', 'v1.2.3', '-m', 'v1.2.3'],
      ['git', 'push', 'upstream', 'refs/tags/v1.2.3'],
    ]);
  });

  test('reports a failed tag creation', () async {
    final ScriptedCmd cmd = ScriptedCmd(answers: ['y'], onRun: (executable, arguments) => ProcessResult(0, 128, '', 'fatal: tag already exists'));
    final ReleaseProcessResult result = await const CreateTagProcess().run(cmd, [
      pubspecContent(),
      NewVersion(version: Version.parse('1.2.3')),
      const CommitPushResult(committed: true, pushed: false),
    ]);
    expect(result, isA<ReleaseProcessResultError>());
  });
}
