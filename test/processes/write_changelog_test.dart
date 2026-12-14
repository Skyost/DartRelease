import 'dart:io';

import 'package:pub_semver/pub_semver.dart';
import 'package:release/release.dart';
import 'package:test/test.dart';

import '../support/working_directory.dart';

void main() {
  group('WriteChangelogProcess', () {
    late Directory tempDirectory;

    setUp(() {
      tempDirectory = Directory.systemTemp.createTempSync('release_write_changelog_test_');
    });

    tearDown(() {
      tempDirectory.deleteSync(recursive: true);
    });

    test(
      'writes a changelog entry and filters ignored scopes and types',
      () => runInDirectory(tempDirectory, () async {
        ChangeLogEntry changeLogEntry = ChangeLogEntry.parseGitLog('''
abcdef012345 feat: add release command
abcdef1 fix(internal): keep this internal
abcdef2 test: add coverage
''');

        ReleaseProcessResult result = await const WriteChangelogProcess().run(
          const Cmd(verbose: false),
          [
            _pubspecContent(),
            changeLogEntry,
            const IgnoredScopesTypesHashes(scopes: ['internal'], types: ['test'], hashes: []),
            NewVersion(version: Version.parse('1.2.3+4')),
          ],
        );

        expect(result, isA<ReleaseProcessResultSuccess<MarkdownEntryContent>>());

        File changelog = File('CHANGELOG.md');
        expect(changelog.existsSync(), isTrue);

        String content = changelog.readAsStringSync();
        expect(content, startsWith('# 📰 Changelog\n\n## v1.2.3'));
        expect(content, contains('add release command'));
        expect(content, contains('https://github.com/Skyost/DartRelease/commit/abcdef012345'));
        expect(content, isNot(contains('keep this internal')));
        expect(content, isNot(contains('add coverage')));
      }),
    );

    test(
      'keeps the prerelease suffix but omits build metadata from the title',
      () => runInDirectory(tempDirectory, () async {
        await const WriteChangelogProcess().run(const Cmd(verbose: false), [
          _pubspecContent(),
          ChangeLogEntry(),
          const IgnoredScopesTypesHashes(scopes: [], types: [], hashes: []),
          NewVersion(version: Version.parse('1.3.0-rc.1+abc.17')),
        ]);
        expect(File('CHANGELOG.md').readAsStringSync(), contains('## v1.3.0-rc.1\n'));
      }),
    );

    test(
      'cancels when required previous process values are missing',
      () => runInDirectory(tempDirectory, () async {
        ReleaseProcessResult result = await const WriteChangelogProcess().run(
          const Cmd(verbose: false),
          [_pubspecContent()],
        );

        expect(result, isA<ReleaseProcessResultCancelled>());
      }),
    );

    test(
      'writes a fallback when all commits are ignored',
      () => runInDirectory(tempDirectory, () async {
        final result = await const WriteChangelogProcess().run(const Cmd(verbose: false), [
          _pubspecContent(),
          ChangeLogEntry.parseGitLog('abcdef0 test: Add coverage.'),
          const IgnoredScopesTypesHashes(scopes: [], types: ['test'], hashes: []),
          NewVersion(version: Version.parse('1.2.3')),
        ]);

        final content = (result as ReleaseProcessResultSuccess<MarkdownEntryContent>).value.content;
        expect(content, 'No release note found for this version.\n');
        expect(File('CHANGELOG.md').readAsStringSync(), contains(content));
      }),
    );

    test(
      'renders a configurable fallback without a Github repository',
      () => runInDirectory(tempDirectory, () async {
        final result = await const WriteChangelogProcess().run(const Cmd(verbose: false), [
          PubspecContent.fromYaml({
            'version': '1.0.0',
            'release': {
              'changelog': {
                'entry': {'empty': 'No notes for {{ version }}.'},
              },
            },
          }, ''),
          ChangeLogEntry(),
          const IgnoredScopesTypesHashes(scopes: [], types: [], hashes: []),
          NewVersion(version: Version.parse('1.2.3')),
        ]);

        final content = (result as ReleaseProcessResultSuccess<MarkdownEntryContent>).value.content;
        expect(content, 'No notes for 1.2.3.\n');
        expect(File('CHANGELOG.md').readAsStringSync(), contains(content));
      }),
    );

    test(
      'uses the initial release fallback after filtering',
      () => runInDirectory(tempDirectory, () async {
        final result = await const WriteChangelogProcess().run(const Cmd(verbose: false), [
          _pubspecContent(),
          ChangeLogEntry.parseGitLog('abcdef0 test: Add coverage.', isInitialRelease: true),
          const IgnoredScopesTypesHashes(scopes: [], types: ['test'], hashes: []),
          NewVersion(version: Version.parse('0.1.0')),
        ]);

        expect((result as ReleaseProcessResultSuccess<MarkdownEntryContent>).value.content, '**Initial release**.\n');
        expect(File('CHANGELOG.md').readAsStringSync(), contains('**Initial release**.\n'));
      }),
    );

    test(
      'renders the configured initial fallback even when a changelog already exists',
      () => runInDirectory(tempDirectory, () async {
        File('CHANGELOG.md').writeAsStringSync('# 📰 Changelog\n\nExisting content.\n');
        final result = await const WriteChangelogProcess().run(const Cmd(verbose: false), [
          PubspecContent.fromYaml({
            'version': '0.0.1',
            'release': {
              'changelog': {
                'entry': {'initial': 'First release: {{ version }}.', 'empty': 'No notes.'},
              },
            },
          }, ''),
          ChangeLogEntry(isInitialRelease: true),
          const IgnoredScopesTypesHashes(scopes: [], types: [], hashes: []),
          NewVersion(version: Version.parse('0.1.0')),
        ]);

        expect((result as ReleaseProcessResultSuccess<MarkdownEntryContent>).value.content, 'First release: 0.1.0.\n');
        expect(File('CHANGELOG.md').readAsStringSync(), endsWith('Existing content.\n'));
      }),
    );

    test(
      'keeps release notes when the initial release has visible commits',
      () => runInDirectory(tempDirectory, () async {
        final result = await const WriteChangelogProcess().run(const Cmd(verbose: false), [
          _pubspecContent(),
          ChangeLogEntry.parseGitLog('abcdef0 feat: Add release command.', isInitialRelease: true),
          const IgnoredScopesTypesHashes(scopes: [], types: [], hashes: []),
          NewVersion(version: Version.parse('0.1.0')),
        ]);

        final content = (result as ReleaseProcessResultSuccess<MarkdownEntryContent>).value.content;
        expect(content, contains('Add release command.'));
        expect(content, isNot(contains('**Initial release**.')));
      }),
    );

    group('with an existing changelog', () {
      Future<ReleaseProcessResult> write() async => const WriteChangelogProcess().run(const Cmd(verbose: false), [
        _pubspecContent(),
        ChangeLogEntry.parseGitLog('abcdef0 feat: Add release command.'),
        const IgnoredScopesTypesHashes(scopes: [], types: [], hashes: []),
        NewVersion(version: Version.parse('1.1.0')),
      ]);

      for (final String separator in ['\n', '\n\n', '\n\n\n']) {
        test(
          'keeps the previous entries when the header is followed by ${separator.length} line break(s)',
          () => runInDirectory(tempDirectory, () async {
            File('CHANGELOG.md').writeAsStringSync('# 📰 Changelog$separator## v1.0.0\nOld entry.\n');
            expect(await write(), isA<ReleaseProcessResultSuccess>());
            final content = File('CHANGELOG.md').readAsStringSync();
            expect(content, startsWith('# 📰 Changelog\n\n## v1.1.0\n'));
            expect(content, endsWith('Add release command. ([#abcdef0](https://github.com/Skyost/DartRelease/commit/abcdef0))\n\n## v1.0.0\nOld entry.\n'));
          }),
        );
      }

      test(
        'keeps Windows line endings',
        () => runInDirectory(tempDirectory, () async {
          File('CHANGELOG.md').writeAsStringSync('# 📰 Changelog\r\n\r\n## v1.0.0\r\nOld entry.\r\n');
          expect(await write(), isA<ReleaseProcessResultSuccess>());
          final content = File('CHANGELOG.md').readAsStringSync();
          expect(content, startsWith('# 📰 Changelog\r\n\r\n## v1.1.0\r\n'));
          expect(content, endsWith('\r\n\r\n## v1.0.0\r\nOld entry.\r\n'));
          expect(content.replaceAll('\r\n', ''), isNot(contains('\n')));
        }),
      );

      test(
        'works when the changelog only contains its header',
        () => runInDirectory(tempDirectory, () async {
          File('CHANGELOG.md').writeAsStringSync('# 📰 Changelog');
          expect(await write(), isA<ReleaseProcessResultSuccess>());
          expect(File('CHANGELOG.md').readAsStringSync(), startsWith('# 📰 Changelog\n\n## v1.1.0\n'));
        }),
      );

      for (final String content in ['# Another header\n\n## v1.0.0\nOld entry.\n', '# 📰', '']) {
        test(
          'fails without modifying a changelog that does not start with the header (${content.length} chars)',
          () => runInDirectory(tempDirectory, () async {
            File('CHANGELOG.md').writeAsStringSync(content);
            expect(await write(), isA<ReleaseProcessResultError>());
            expect(File('CHANGELOG.md').readAsStringSync(), content);
          }),
        );
      }
    });
  });
}

PubspecContent _pubspecContent() => PubspecContent.fromYaml(
  {
    'version': '1.0.0',
    'repository': 'https://github.com/Skyost/DartRelease',
  },
  '',
);
