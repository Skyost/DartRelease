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
  }) => ScriptedCmd(
    onRun: (executable, arguments) => switch ([executable, ...arguments].join(' ')) {
      'git status --porcelain --untracked-files=no' => ProcessResult(0, 0, status, ''),
      'git rev-parse --abbrev-ref HEAD' => ProcessResult(0, 0, '$currentBranch\n', ''),
      String command when command.startsWith('git fetch') => ProcessResult(0, fetchExitCode, '', ''),
      String command when command.startsWith('git rev-list --count') => ProcessResult(0, 0, '$missingCommits\n', ''),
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
    ]);
  });

  test('reports every failed check at once', () async {
    final ReleaseProcessResult result = await const CheckRepositoryProcess().run(
      repository(status: ' M pubspec.yaml\n', currentBranch: 'dev', missingCommits: 2),
      [pubspecContent(branch: 'main')],
    );

    final String error = (result as ReleaseProcessResultError).error.toString();
    expect(error, contains('M pubspec.yaml'));
    expect(error, contains('The current branch is "dev"'));
    expect(error, contains('2 commits behind "origin/main"'));
    expect(error, contains('`checks`'));
  });

  test('warns about fetch failures', () async {
    final ScriptedCmd cmd = repository(fetchExitCode: 1);
    final ReleaseProcessResult result = await const CheckRepositoryProcess().run(cmd, [pubspecContent()]);

    expect(result, isA<ReleaseProcessResultSuccess<RepositoryChecked>>());
    expect(cmd.messages, contains(contains('skipping the up to date check')));
  });

  test('does not check the branch when none is configured, nor run a dry run for private packages', () async {
    final ScriptedCmd cmd = repository(currentBranch: 'dev');
    final ReleaseProcessResult result = await const CheckRepositoryProcess().run(cmd, [pubspecContent(publishTo: 'none')]);

    expect(result, isA<ReleaseProcessResultSuccess<RepositoryChecked>>());
    expect(cmd.commands, contains(equals(['git', 'fetch', 'origin', 'dev'])));
    expect(cmd.commands, isNot(contains(equals(['dart', 'pub', 'publish', '--dry-run']))));
  });

  test('a preview does not fetch or run pub', () async {
    final cmd = repository();
    final values = [pubspecContent(), const ReleaseOptions(dryRun: true)];
    await const CheckRepositoryProcess().run(cmd, values);
    await const CheckPackageProcess().run(cmd, values);
    expect(cmd.commands, [
      ['git', 'status', '--porcelain', '--untracked-files=no'],
      ['git', 'rev-parse', '--abbrev-ref', 'HEAD'],
    ]);
    expect(cmd.messages, contains(contains('Would validate')));
  });

  test('checks the prepared files before the commit', () {
    final ids = ReleaseProcess.allProcesses.map((process) => process.id).toList();
    expect(ids, containsAllInOrder(['update-pubspec', 'update-flatpak', 'update-snapcraft', 'check-package', 'commit-and-push']));
  });

  for (final code in [0, 65, 66]) {
    test('validates with warnings allowed and respects pub exit code $code', () async {
      final cmd = ScriptedCmd(onRun: (_, _) => ProcessResult(0, code, 'Package validation found a diagnostic.', ''));
      final result = await const CheckPackageProcess().run(cmd, [pubspecContent()]);
      expect(cmd.commands.single, ['dart', 'pub', 'publish', '--dry-run', '--ignore-warnings']);
      if (code == 0) {
        expect(result, isA<ReleaseProcessResultSuccess<PackageChecked>>());
        expect(cmd.messages, contains(contains('diagnostic')));
      } else {
        expect((result as ReleaseProcessResultError).error, contains('diagnostic'));
      }
    });
  }

  group('modified files warning', () {
    String output(List<String> files, {String other = ''}) => [
      'Package validation found the following potential issue${other.isEmpty ? '' : 's'}:',
      '* ${files.length} checked-in files are modified in git.',
      '',
      '  Usually you want to publish from a clean git state.',
      '',
      '  Modified files:',
      '',
      for (final file in files) '  $file',
      '',
      '  Run `git status` for more information.',
      if (other.isNotEmpty) '* $other',
      '',
      'Package has 1 warning.',
    ].join('\n');

    final previousValues = [
      pubspecContent(),
      const PubspecUpdated(newContent: '', originalContents: {}),
      const MarkdownEntryContent(content: '', originalContents: {}),
      const FlatpakUpdated(flatpakPath: './flatpak/app.yaml', newContent: '', originalContents: {}),
    ];

    Future<List<String>> check(String stdout) async {
      final cmd = ScriptedCmd(onRun: (_, _) => ProcessResult(0, 0, stdout, ''));
      expect(await const CheckPackageProcess().run(cmd, previousValues), isA<ReleaseProcessResultSuccess<PackageChecked>>());
      return cmd.messages;
    }

    test('is hidden when only the files written by the release are modified', () async {
      expect(await check(output(['CHANGELOG.md', 'pubspec.yaml', 'flatpak/app.yaml'])), isNot(contains(contains('Modified files'))));
    });

    test('is kept when another file is modified', () async {
      expect(await check(output(['CHANGELOG.md', 'lib/main.dart'])), contains(contains('lib/main.dart')));
    });

    test('is kept along with the other issues', () async {
      expect(await check(output(['CHANGELOG.md'], other: 'Your package is quite large.')), contains(contains('quite large')));
    });
  });

  test('skips validation for private packages and disabled checks', () async {
    final cmd = ScriptedCmd();
    for (final content in [
      pubspecContent(publishTo: 'none'),
      pubspecContent(checks: false),
      pubspecContent(checks: {'pubPublishDryRun': false}),
    ]) {
      expect(await const CheckPackageProcess().run(cmd, [content]), isA<ReleaseProcessResultCancelled>());
    }
    expect(cmd.commands, isEmpty);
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
