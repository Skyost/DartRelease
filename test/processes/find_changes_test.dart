import 'dart:io';

import 'package:pub_semver/pub_semver.dart';
import 'package:release/release.dart';
import 'package:test/test.dart';

import '../support/scripted_cmd.dart';

void main() {
  group('ConventionalCommitWithHash', () {
    for (final int length in [4, 7, 8, 12, 40, 64]) {
      test('preserves a $length-character hash and its conventional commit', () {
        final String hash = 'abcdef0123456789' * 4;
        final String abbreviation = hash.substring(0, length);

        final ConventionalCommitWithHash? commit = ConventionalCommitWithHash.tryParse('$abbreviation feat(cli)!: replace release flow');

        expect(commit, isNotNull);
        expect(commit!.hash, abbreviation);
        expect(commit.type, 'feat');
        expect(commit.scopes, ['cli']);
        expect(commit.description, 'replace release flow');
        expect(commit.isBreakingChange, isTrue);
      });
    }

    test('rejects missing or invalid hashes and missing messages', () {
      for (final String line in ['', 'feat: add release command', 'abcdef0', 'abcdef0 ', 'abcdef0z feat: invalid hash', ' abcdef0 feat: invalid prefix']) {
        expect(ConventionalCommitWithHash.tryParse(line), isNull, reason: line);
      }
    });
  });

  group('FindChangesProcess', () {
    for (final bool tagExists in [false, true]) {
      test('suggests 0.1.0 after ${tagExists ? 'finding' : 'creating'} the initial tag', () async {
        final cmd = _InitialReleaseCmd(tagExists: tagExists);
        final result = await const FindChangesProcess().run(cmd, []);
        final entry = (result as ReleaseProcessResultSuccess<ChangeLogEntry>).value;

        expect(entry.isInitialRelease, isTrue);
        expect(entry.filter(ignoredTypes: ['chore']).isInitialRelease, isTrue);
        final versionResult = await const NewVersionProcess().run(cmd, [
          PubspecContent.fromYaml({'version': '1.0.0'}, ''),
          entry,
        ]);
        expect((versionResult as ReleaseProcessResultSuccess<NewVersion>).value.version.toString(), '0.1.0');
      });
    }

    test('reads changes with Git automatic hash lengths', () async {
      final ReleaseProcessResult result = await const FindChangesProcess().run(
        const _GitLogCmd(output: '2bdce524 chore(release): Updated release utility.\n'),
        [],
      );

      expect(result, isA<ReleaseProcessResultSuccess<ChangeLogEntry>>());
      final ChangeLogEntry entry = (result as ReleaseProcessResultSuccess<ChangeLogEntry>).value;
      expect(entry.changeCount, 1);
      expect(entry['chore']?.single.hash, '2bdce524');
      expect(entry.filter(ignoredHashes: ['2bdce524']).isEmpty, isTrue);
    });

    test('only considers the tags matching the configured prefix', () async {
      bool tagCreated = false;
      final ScriptedCmd cmd = ScriptedCmd(
        answers: ['y'],
        onRun: (executable, arguments) => switch (arguments.first) {
          'describe' => ProcessResult(0, arguments.contains('--match=v[0-9]*.[0-9]*.[0-9]*') && tagCreated ? 0 : 128, 'v0.0.0\n', ''),
          'log' => ProcessResult(0, 0, 'abcdef0 feat: Add something.\n', ''),
          'tag' => ProcessResult(0, (tagCreated = true) ? 0 : 1, '', ''),
          _ => ProcessResult(0, 0, '', ''),
        },
      );
      final ReleaseProcessResult result = await const FindChangesProcess().run(cmd, [
        PubspecContent.fromYaml({
          'version': '0.0.1',
          'release': {
            'git': {'tagPrefix': 'v'},
          },
        }, ''),
      ]);

      expect((result as ReleaseProcessResultSuccess<ChangeLogEntry>).value.isInitialRelease, isTrue);
      expect(cmd.commands, contains(equals(['git', 'tag', '-a', 'v0.0.0', 'abcdef0', '-m', 'First commit.'])));
    });

    test('reports a failed Git log instead of succeeding with no changes', () async {
      final ReleaseProcessResult result = await const FindChangesProcess().run(
        const _GitLogCmd(exitCode: 128, errorOutput: 'fatal: invalid revision range'),
        [],
      );

      expect(result, isA<ReleaseProcessResultError>());
      expect((result as ReleaseProcessResultError).error.toString(), contains('fatal: invalid revision range'));
    });
  });

  group('ChangeLogEntry', () {
    test('parses conventional commits from git log output', () {
      ChangeLogEntry entry = ChangeLogEntry.parseGitLog('''
abcdef0 feat: add release command
abcdef1 fix(cli): handle missing changelog
not a conventional commit
abcdef2 docs: update readme
''');

      expect(entry.changeCount, 3);
      expect(entry.types, containsAll(['feat', 'fix', 'docs']));
      expect(entry['feat']?.single.description, 'add release command');
      expect(entry['fix']?.single.scopes, ['cli']);
    });

    test('bumps patch and build number without breaking changes', () {
      ChangeLogEntry entry = ChangeLogEntry.parseGitLog('abcdef0 fix: handle missing changelog');

      Version version = entry.bumpVersion(Version.parse('1.2.3+4'));

      expect(version.toString(), '1.2.4+5');
    });

    test('increments the build number for the initial release', () {
      final entry = ChangeLogEntry(isInitialRelease: true);

      expect(entry.bumpVersion(Version.parse('0.0.1+4')).toString(), '0.1.0+5');
    });

    test('bumps major, resets minor and patch, and increments build number for breaking changes', () {
      ChangeLogEntry entry = ChangeLogEntry.parseGitLog('abcdef0 feat!: replace release flow');

      Version version = entry.bumpVersion(Version.parse('1.2.3+4'));

      expect(version.toString(), '2.0.0+5');
    });

    test('bumps minor and resets patch for breaking changes before 1.0.0', () {
      ChangeLogEntry entry = ChangeLogEntry.parseGitLog('abcdef0 feat!: replace release flow');

      expect(entry.bumpVersion(Version.parse('0.2.3')).toString(), '0.3.0');
    });

    test('bumps minor on features only when configured, and only after 1.0.0', () {
      ChangeLogEntry entry = ChangeLogEntry.parseGitLog('abcdef0 feat: add release command\nabcdef1 fix: fix something');

      expect(entry.bumpVersion(Version.parse('1.2.3')).toString(), '1.2.4');
      expect(entry.bumpVersion(Version.parse('1.2.3'), bumpMinorOnFeature: true).toString(), '1.3.0');
      expect(entry.bumpVersion(Version.parse('0.2.3'), bumpMinorOnFeature: true).toString(), '0.2.4');
      expect(ChangeLogEntry.parseGitLog('abcdef1 fix: fix something').bumpVersion(Version.parse('1.2.3'), bumpMinorOnFeature: true).toString(), '1.2.4');
    });

    test('only increments the last component of the build, if it is a number', () {
      ChangeLogEntry entry = ChangeLogEntry.parseGitLog('abcdef0 fix: fix something');

      expect(entry.bumpVersion(Version.parse('1.2.3+1.9')).toString(), '1.2.4+1.10');
      expect(entry.bumpVersion(Version.parse('1.2.3+abc')).toString(), '1.2.4+abc');
      expect(entry.bumpVersion(Version.parse('1.2.3')).toString(), '1.2.4');
    });

    test('reads full commit messages, including breaking change footers', () {
      ChangeLogEntry entry = ChangeLogEntry.parseGitLog(
        'abcdef0 feat(cli): add release command\n\nSome body.\n\nBREAKING CHANGE: The old command has been removed.\n\x1e\n'
        'abcdef1 fix: fix something\n\x1e\n'
        'abcdef2 Merge branch \'dev\'\n\x1e\n',
      );

      expect(entry.changeCount, 2);
      expect(entry['feat']?.single.isBreakingChange, isTrue);
      expect(entry['feat']?.single.description, 'add release command');
      expect(entry['feat']?.single.hash, 'abcdef0');
      expect(entry['fix']?.single.isBreakingChange, isFalse);
    });

    test('keeps distinct commits with identical descriptions, including breaking changes', () {
      final entry = ChangeLogEntry.parseGitLog('''
abcdef0 feat(ui): cleanup
abcdef1 feat(api)!: cleanup
abcdef1 feat(api)!: cleanup
''');
      expect(entry.changeCount, 2);
      expect(entry.breakingChangeCount, 1);
      expect(entry.bumpVersion(Version.parse('1.2.3')).toString(), '2.0.0');
      expect(entry.filter(ignoredScopes: ['ui'])['feat']!.single.hash, 'abcdef1');
    });

    test('counts breaking commits, not types', () {
      ChangeLogEntry entry = ChangeLogEntry.parseGitLog('abcdef0 feat!: first\nabcdef1 feat!: second\nabcdef2 fix: third');

      expect(entry.breakingChangeCount, 2);
      expect(entry.changeCount, 3);
    });

    test('orders the known types first, then the unknown ones alphabetically', () {
      ChangeLogEntry entry = ChangeLogEntry.parseGitLog('abcdef0 perf: a\nabcdef1 fix: b\nabcdef2 build: c\nabcdef3 feat: d\nabcdef4 ci: e');

      expect(entry.types, ['feat', 'fix', 'ci', 'build', 'perf']);
    });

    test('ignores commits using abbreviated or full hashes', () {
      ChangeLogEntry entry = ChangeLogEntry.parseGitLog('abcdef0 feat: first\n0123456 fix: second\nfedcba9 fix: third');

      ChangeLogEntry filtered = entry.filter(ignoredHashes: ['ABCD', '0123456789abcdef', 'fed']);

      expect(filtered.changeCount, 1);
      expect(filtered['fix']?.single.description, 'third');
    });
  });
}

class _InitialReleaseCmd extends Cmd {
  bool tagExists;

  _InitialReleaseCmd({required this.tagExists}) : super(verbose: false);

  @override
  bool askQuestion(String question, {bool defaultAnswer = true}) => true;

  @override
  String? readLine() => 'Y';

  @override
  Future<ProcessResult> run({required String executable, List<String> arguments = const []}) async {
    expect(executable, 'git');
    if (arguments.first == 'describe') {
      return ProcessResult(0, tagExists ? 0 : 128, tagExists ? '0.0.0\n' : '', '');
    }
    if (arguments.first == 'tag') {
      expect(arguments, ['tag', '-a', '0.0.0', 'abcdef0', '-m', 'First commit.']);
      tagExists = true;
      return ProcessResult(0, 0, '', '');
    }
    expect(arguments.first, 'log');
    expect(arguments, tagExists ? ['log', '0.0.0..HEAD', '--format=${ChangeLogEntry.gitLogFormat}'] : ['log', '--oneline', '--reverse']);
    return ProcessResult(0, 0, 'abcdef0 chore: Initial commit.\n', '');
  }
}

/// Supplies Git output without modifying a repository or creating a release.
class _GitLogCmd extends Cmd {
  /// Commit log returned by Git.
  final String output;

  /// Exit status of the Git log command.
  final int exitCode;

  /// Diagnostic output from a failed Git log command.
  final String errorOutput;

  /// Creates a command runner with a known tag and configurable commit log.
  const _GitLogCmd({this.output = '', this.exitCode = 0, this.errorOutput = ''}) : super(verbose: false);

  @override
  Future<ProcessResult> run({required String executable, List<String> arguments = const []}) async {
    expect(executable, 'git');
    if (arguments.first == 'describe') {
      return ProcessResult(0, 0, '0.0.16\n', '');
    }
    expect(arguments, ['log', '0.0.16..HEAD', '--format=${ChangeLogEntry.gitLogFormat}']);
    return ProcessResult(0, exitCode, output, errorOutput);
  }
}
