import 'dart:io';

import 'package:pub_semver/pub_semver.dart';
import 'package:release/release.dart';
import 'package:test/test.dart';

import 'support/working_directory.dart';

void main() {
  group('Release rollback', () {
    late Directory tempDirectory;

    setUp(() {
      tempDirectory = Directory.systemTemp.createTempSync('release_rollback_test_');
    });

    tearDown(() {
      tempDirectory.deleteSync(recursive: true);
    });

    /// Runs a release that writes the changelog, runs the [processes], and then fails.
    Future<bool> release({List<ReleaseProcess> processes = const []}) => Release(
      processes: [
        const _ValuesProcess(),
        const WriteChangelogProcess(),
        ...processes,
        const _FailingProcess(),
      ],
    ).release();

    test(
      'restores the modified files when the release fails',
      () => runInDirectory(tempDirectory, () async {
        File('CHANGELOG.md').writeAsStringSync('# 📰 Changelog\n\n## v1.0.0\nOld entry.\n');

        expect(await release(), isFalse);
        expect(File('CHANGELOG.md').readAsStringSync(), '# 📰 Changelog\n\n## v1.0.0\nOld entry.\n');
      }),
    );

    test(
      'deletes the created files when the release fails',
      () => runInDirectory(tempDirectory, () async {
        expect(await release(), isFalse);
        expect(File('CHANGELOG.md').existsSync(), isFalse);
      }),
    );

    test(
      'does not restore anything once the changes have been committed',
      () => runInDirectory(tempDirectory, () async {
        expect(await release(processes: const [_CommitProcess()]), isFalse);
        expect(File('CHANGELOG.md').readAsStringSync(), contains('## v1.1.0'));
      }),
    );
  });
}

/// Provides the values needed by the [WriteChangelogProcess].
class _ValuesProcess with ReleaseProcess {
  const _ValuesProcess();

  @override
  String get id => 'values';

  @override
  ReleaseProcessResult run(Cmd cmd, List<ReleaseProcessResultValue> previousValues) {
    previousValues.addAll([
      PubspecContent.fromYaml({'version': '1.0.0'}, ''),
      ChangeLogEntry.parseGitLog('abcdef0 feat: Add something.'),
      const IgnoredScopesTypesHashes(scopes: [], types: [], hashes: []),
    ]);
    return ReleaseProcessResultSuccess(value: NewVersion(version: Version.parse('1.1.0')));
  }
}

/// Simulates a commit.
class _CommitProcess with ReleaseProcess {
  const _CommitProcess();

  @override
  String get id => 'commit';

  @override
  ReleaseProcessResult run(Cmd cmd, List<ReleaseProcessResultValue> previousValues) => const ReleaseProcessResultSuccess(
    value: CommitPushResult(committed: true, pushed: false),
  );
}

/// Always fails.
class _FailingProcess with ReleaseProcess {
  const _FailingProcess();

  @override
  String get id => 'failing';

  @override
  ReleaseProcessResult run(Cmd cmd, List<ReleaseProcessResultValue> previousValues) => ReleaseProcessResultError(error: 'Failure.');
}
