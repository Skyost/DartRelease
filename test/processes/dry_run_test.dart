import 'dart:io';

import 'package:pub_semver/pub_semver.dart';
import 'package:release/release.dart';
import 'package:test/test.dart';

import '../support/scripted_cmd.dart';
import '../support/working_directory.dart';

void main() {
  late Directory tempDirectory;

  setUp(() {
    tempDirectory = Directory.systemTemp.createTempSync('release_dry_run_test_');
  });

  tearDown(() {
    tempDirectory.deleteSync(recursive: true);
  });

  const ReleaseOptions options = ReleaseOptions(dryRun: true);

  PubspecContent pubspecContent() => PubspecContent.fromYaml({
    'version': '1.0.0',
    'repository': 'https://github.com/Skyost/DartRelease',
    'release': {
      'flatpakPath': 'app.metainfo.xml',
      'snapcraftPath': 'snapcraft.yaml',
    },
  }, 'version: 1.0.0\n');

  test(
    'does not modify any file',
    () => runInDirectory(tempDirectory, () async {
      const String flatpak = '<?xml version="1.0" encoding="UTF-8"?>\n<component>\n  <releases>\n  </releases>\n</component>\n';
      File('app.metainfo.xml').writeAsStringSync(flatpak);
      File('snapcraft.yaml').writeAsStringSync('version: 1.0.0\n');
      File('pubspec.yaml').writeAsStringSync('version: 1.0.0\n');
      final ScriptedCmd cmd = ScriptedCmd();
      final List<ReleaseProcessResultValue> values = [
        options,
        pubspecContent(),
        ChangeLogEntry.parseGitLog('abcdef0 feat: Add something.'),
        NewVersion(version: Version.parse('1.1.0')),
        const IgnoredScopesTypesHashes(scopes: [], types: [], hashes: []),
      ];

      for (final ReleaseProcess process in const [WriteChangelogProcess(), UpdatePubspecProcess(), UpdateFlatpakProcess(), UpdateSnapcraftProcess()]) {
        final ReleaseProcessResult result = await process.run(cmd, values);
        expect(result, isA<ReleaseProcessResultSuccess>(), reason: process.id);
        values.add((result as ReleaseProcessResultSuccess).value);
      }

      expect(File('CHANGELOG.md').existsSync(), isFalse);
      expect(File('pubspec.yaml').readAsStringSync(), 'version: 1.0.0\n');
      expect(File('snapcraft.yaml').readAsStringSync(), 'version: 1.0.0\n');
      expect(File('app.metainfo.xml').readAsStringSync(), flatpak);
      expect(cmd.commands, isEmpty);
      expect(cmd.messages.where((message) => message.startsWith('[Dry run]')), hasLength(4));
    }),
  );

  test(
    'does not run any Git command that modifies the repository, nor publishes anything',
    () => runInDirectory(tempDirectory, () async {
      final ScriptedCmd cmd = ScriptedCmd(answers: ['y', 'y', 'y', 'y', 'y']);
      final List<ReleaseProcessResultValue> values = [
        options,
        pubspecContent(),
        NewVersion(version: Version.parse('1.1.0')),
        const MarkdownEntryContent(content: ''),
      ];

      for (final ReleaseProcess process in const [CommitAndPushProcess(), CreateGithubReleaseProcess(), CreateTagProcess(), PubPublishProcess()]) {
        final ReleaseProcessResult result = await process.run(cmd, values);
        if (result is ReleaseProcessResultSuccess) {
          values.add(result.value);
        }
      }

      expect(cmd.commands.where((command) => command.first != 'gh'), isEmpty);
      expect(values.whereType<CommitPushResult>().single.pushed, isTrue);
      expect(values.whereType<GithubReleaseCreated>().single.tagName, '1.1.0');
      expect(values.whereType<PubPublished>(), hasLength(1));
    }),
  );

  test(
    'does not create the initial tag',
    () => runInDirectory(tempDirectory, () async {
      final ScriptedCmd cmd = ScriptedCmd(
        answers: ['y'],
        onRun: (executable, arguments) => switch (arguments.first) {
          'describe' => ProcessResult(0, 128, '', ''),
          'log' when arguments.contains('--reverse') => ProcessResult(0, 0, 'abcdef0 chore: Initial commit.\nabcdef1 feat: Add something.\n', ''),
          'log' => ProcessResult(0, 0, 'abcdef1 feat: Add something.\n', ''),
          _ => throw StateError('Unexpected command : $arguments.'),
        },
      );

      final ReleaseProcessResult result = await const FindChangesProcess().run(cmd, [options]);

      final ChangeLogEntry entry = (result as ReleaseProcessResultSuccess<ChangeLogEntry>).value;
      expect(entry.isInitialRelease, isTrue);
      expect(cmd.commands.last, ['git', 'log', 'abcdef0..HEAD', '--format=${ChangeLogEntry.gitLogFormat}']);
    }),
  );
}
