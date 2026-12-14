import 'dart:io';

import 'package:release/release.dart';
import 'package:test/test.dart';

import '../support/scripted_cmd.dart';

void main() {
  PubspecContent pubspecContent({Map<String, dynamic>? git}) => PubspecContent.fromYaml({
    'version': '1.0.0',
    if (git != null) 'release': {'git': git},
  }, '');

  /// Simulates a repository where `pubspec.lock` is ignored.
  ProcessResult onRun(String executable, List<String> arguments) {
    if (arguments.first == 'rev-parse') {
      return ProcessResult(0, 0, arguments.contains('--abbrev-ref') ? 'candidate\n' : 'abc1234\n', '');
    }
    return ProcessResult(0, arguments.first == 'check-ignore' && arguments.last != 'pubspec.lock' ? 1 : 0, '', '');
  }

  test('does nothing when no file has been changed', () async {
    final ScriptedCmd cmd = ScriptedCmd(answers: ['y', 'y']);
    expect(await const CommitAndPushProcess().run(cmd, [pubspecContent()]), isA<ReleaseProcessResultCancelled>());
    expect(cmd.commands, isEmpty);
  });

  test('commits the changed files, except the ignored ones, and pushes the current branch', () async {
    final ScriptedCmd cmd = ScriptedCmd(answers: ['y', 'y'], onRun: onRun);
    final ReleaseProcessResult result = await const CommitAndPushProcess().run(cmd, [
      pubspecContent(),
      const PubspecUpdated(newContent: ''),
      const SnapcraftUpdated(snapcraftPath: 'snap/snapcraft.yaml', newContent: ''),
      const MarkdownEntryContent(content: ''),
    ]);

    final CommitPushResult value = (result as ReleaseProcessResultSuccess<CommitPushResult>).value;
    expect(value.committed, isTrue);
    expect(value.pushed, isTrue);
    expect(value.commitHash, 'abc1234');
    expect(cmd.commands.where((command) => command[1] != 'check-ignore'), [
      ['git', 'diff', '--cached', '--quiet', 'HEAD', '--', 'pubspec.yaml', 'snap/snapcraft.yaml', 'CHANGELOG.md'],
      ['git', 'add', '--', 'pubspec.yaml', 'snap/snapcraft.yaml', 'CHANGELOG.md'],
      ['git', 'commit', '--only', '-m', 'chore(version): Updated version and changelog.', '--', 'pubspec.yaml', 'snap/snapcraft.yaml', 'CHANGELOG.md'],
      ['git', 'rev-parse', 'HEAD'],
      ['git', 'rev-parse', '--abbrev-ref', 'HEAD'],
      ['git', 'push', 'origin', 'abc1234:refs/heads/candidate'],
    ]);
  });

  test('commits the files modified by custom processes', () async {
    final ScriptedCmd cmd = ScriptedCmd(answers: ['y', 'n'], onRun: onRun);
    await const CommitAndPushProcess().run(cmd, [
      pubspecContent(),
      const MarkdownEntryContent(content: ''),
      const _CustomFileModified(),
    ]);

    expect(cmd.commands, contains(equals(['git', 'add', '--', 'CHANGELOG.md', 'lib/src/version.dart'])));
  });

  test('uses the configured remote, branch and commit message', () async {
    final ScriptedCmd cmd = ScriptedCmd(answers: ['y', 'y'], onRun: onRun);
    await const CommitAndPushProcess().run(cmd, [
      pubspecContent(git: {'remoteName': 'upstream', 'branch': 'master', 'newVersionCommitMessage': 'chore: Release.'}),
      const MarkdownEntryContent(content: ''),
    ]);

    expect(
      cmd.commands,
      containsAll([
        ['git', 'commit', '--only', '-m', 'chore: Release.', '--', 'CHANGELOG.md'],
        ['git', 'push', 'upstream', 'abc1234:refs/heads/master'],
      ]),
    );
  });

  test('still reads the branch from the deprecated "remote" field', () async {
    final ScriptedCmd cmd = ScriptedCmd(answers: ['y', 'y'], onRun: onRun);
    await const CommitAndPushProcess().run(cmd, [
      pubspecContent(git: {'remote': 'main'}),
      const MarkdownEntryContent(content: ''),
    ]);

    expect(cmd.commands.last, ['git', 'push', 'origin', 'abc1234:refs/heads/main']);
  });

  test('commits without pushing when the user does not want to push', () async {
    final ScriptedCmd cmd = ScriptedCmd(answers: ['y', 'n'], onRun: onRun);
    final ReleaseProcessResult result = await const CommitAndPushProcess().run(cmd, [
      pubspecContent(),
      const MarkdownEntryContent(content: ''),
    ]);

    final CommitPushResult value = (result as ReleaseProcessResultSuccess<CommitPushResult>).value;
    expect(value.committed, isTrue);
    expect(value.pushed, isFalse);
    expect(cmd.commands.any((command) => command[1] == 'push'), isFalse);
  });

  test('reports a failed commit', () async {
    final ScriptedCmd cmd = ScriptedCmd(answers: ['y', 'y'], onRun: (executable, arguments) => arguments.first == 'commit' ? ProcessResult(0, 1, '', '') : onRun(executable, arguments));
    final ReleaseProcessResult result = await const CommitAndPushProcess().run(cmd, [
      pubspecContent(),
      const MarkdownEntryContent(content: ''),
    ]);
    expect(result, isA<ReleaseProcessResultError>());
    expect(cmd.commands.last, ['git', 'reset', '--quiet', 'HEAD', '--', 'CHANGELOG.md']);
  });
}

/// A file modified by a custom process.
class _CustomFileModified with ReleaseProcessResultValue, ReleaseProcessModifiedFiles {
  const _CustomFileModified();

  @override
  List<String> get modifiedFiles => const ['lib/src/version.dart'];

  @override
  Map<String, String?> get originalContents => const {};
}
