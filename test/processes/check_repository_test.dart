import 'dart:io';

import 'package:release/release.dart';
import 'package:test/test.dart';

import '../support/scripted_cmd.dart';

void main() {
  PubspecContent pubspecContent({Object? checks, String? branch, String? publishTo}) => PubspecContent.fromYaml({
    'version': '1.0.0',
    'publish_to': ?publishTo,
    'release': {
      'checks': ?checks,
      if (branch != null) 'git': {'branch': branch},
    },
  }, '');

  /// Simulates a repository, on the `main` branch.
  ScriptedCmd repository({
    String status = '',
    String currentBranch = 'main',
    int missingCommits = 0,
    int fetchExitCode = 0,
    int dryRunExitCode = 0,
  }) => ScriptedCmd(
    onRun: (executable, arguments) => switch ([executable, ...arguments].join(' ')) {
      'git status --porcelain --untracked-files=no' => ProcessResult(0, 0, status, ''),
      'git rev-parse --abbrev-ref HEAD' => ProcessResult(0, 0, '$currentBranch\n', ''),
      String command when command.startsWith('git fetch') => ProcessResult(0, fetchExitCode, '', ''),
      String command when command.startsWith('git rev-list --count') => ProcessResult(0, 0, '$missingCommits\n', ''),
      'dart pub publish --dry-run' => ProcessResult(0, dryRunExitCode, 'Package has 0 warnings.', ''),
      String command => throw StateError('Unexpected command : $command.'),
    },
  );

  test('passes on a clean and up to date repository', () async {
    final ScriptedCmd cmd = repository();
    final ReleaseProcessResult result = await const CheckRepositoryProcess().run(cmd, [pubspecContent(branch: 'main')]);

    expect(result, isA<ReleaseProcessResultSuccess<RepositoryChecked>>());
    expect(cmd.commands, [
      ['git', 'status', '--porcelain', '--untracked-files=no'],
      ['git', 'rev-parse', '--abbrev-ref', 'HEAD'],
      ['git', 'fetch', 'origin', 'main'],
      ['git', 'rev-list', '--count', 'HEAD..origin/main'],
      ['dart', 'pub', 'publish', '--dry-run'],
    ]);
  });

  test('reports every failed check at once', () async {
    final ReleaseProcessResult result = await const CheckRepositoryProcess().run(
      repository(status: ' M pubspec.yaml\n', currentBranch: 'dev', missingCommits: 2, dryRunExitCode: 1),
      [pubspecContent(branch: 'main')],
    );

    final String error = (result as ReleaseProcessResultError).error.toString();
    expect(error, contains('M pubspec.yaml'));
    expect(error, contains('The current branch is "dev"'));
    expect(error, contains('2 commits behind "origin/main"'));
    expect(error, contains('`dart pub publish --dry-run` has failed'));
    expect(error, contains('`checks`'));
  });

  test('only warns about pub.dev warnings and fetch failures', () async {
    final ScriptedCmd cmd = repository(dryRunExitCode: 65, fetchExitCode: 1);
    final ReleaseProcessResult result = await const CheckRepositoryProcess().run(cmd, [pubspecContent()]);

    expect(result, isA<ReleaseProcessResultSuccess<RepositoryChecked>>());
    expect(cmd.messages, contains(contains('some warnings')));
    expect(cmd.messages, contains(contains('skipping the up to date check')));
  });

  test('does not check the branch when none is configured, nor run a dry run for private packages', () async {
    final ScriptedCmd cmd = repository(currentBranch: 'dev');
    final ReleaseProcessResult result = await const CheckRepositoryProcess().run(cmd, [pubspecContent(publishTo: 'none')]);

    expect(result, isA<ReleaseProcessResultSuccess<RepositoryChecked>>());
    expect(cmd.commands, contains(equals(['git', 'fetch', 'origin', 'dev'])));
    expect(cmd.commands, isNot(contains(equals(['dart', 'pub', 'publish', '--dry-run']))));
  });

  test('can be disabled, all at once or one by one', () async {
    ScriptedCmd cmd = repository();
    expect(await const CheckRepositoryProcess().run(cmd, [pubspecContent(checks: false)]), isA<ReleaseProcessResultCancelled>());
    expect(cmd.commands, isEmpty);

    cmd = repository(status: ' M pubspec.yaml\n', missingCommits: 1);
    final ReleaseProcessResult result = await const CheckRepositoryProcess().run(cmd, [
      pubspecContent(checks: {'cleanWorkingTree': false, 'upToDate': false, 'pubPublishDryRun': false}),
    ]);
    expect(result, isA<ReleaseProcessResultSuccess<RepositoryChecked>>());
    expect(cmd.commands, [
      ['git', 'rev-parse', '--abbrev-ref', 'HEAD'],
    ]);
  });
}
