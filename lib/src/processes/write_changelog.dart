import 'dart:io';

import 'package:liquify/liquify.dart';
import 'package:release/src/processes/ask_ignored_scopes_types_hashes.dart';
import 'package:release/src/processes/find_changes.dart';
import 'package:release/src/processes/new_version.dart';
import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/read_pubspec.dart';
import 'package:release/src/utils/cmd.dart';
import 'package:release/src/utils/version.dart';

/// A process that writes the `CHANGELOG.md` file.
class WriteChangelogProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [WriteChangelogProcess] instance.
  const WriteChangelogProcess();

  @override
  String get id => 'write-changelog';

  @override
  ReleaseProcessResult runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) {
    ChangeLogEntry? changeLogEntry = findValue<ChangeLogEntry>(previousValues);
    IgnoredScopesTypesHashes? ignoredScopesTypesHashes = findValue<IgnoredScopesTypesHashes>(previousValues);
    NewVersion? newVersion = findValue<NewVersion>(previousValues);
    if (changeLogEntry == null || ignoredScopesTypesHashes == null || newVersion == null) {
      return const ReleaseProcessResultCancelled();
    }

    _WriteChangelogProcessConfig config = _readConfig(pubspecContent);
    String? githubRepository = readGithubRepository(pubspecContent);
    Map<String, dynamic> data = {
      'version': newVersion.version.buildName(includePreRelease: true),
      'build': newVersion.version.build,
      'date': DateTime.now(),
      'repo': ?githubRepository,
    };

    String markdownEntryTitle = Template.parse(config.markdownEntryTitleTemplate, data: data).render();
    String markdownEntryHeader =
        '''$markdownEntryTitle
${Template.parse(config.markdownEntryHeaderTemplate, data: data).render()}
''';
    String markdownEntryContent = _generateMarkdownContent(
      changeLogEntry: changeLogEntry.filter(
        ignoredScopes: ignoredScopesTypesHashes.scopes,
        ignoredTypes: ignoredScopesTypesHashes.types,
        ignoredHashes: ignoredScopesTypesHashes.hashes,
      ),
      config: config,
      data: data,
    );
    File changeLogFile = File('./CHANGELOG.md');
    String changeLogHeader = Template.parse(config.changelogHeader, data: data).render();
    String changeLogContent =
        '''$changeLogHeader

$markdownEntryHeader
$markdownEntryContent''';
    String? originalContent = changeLogFile.existsSync() ? changeLogFile.readAsStringSync() : null;
    if (originalContent != null) {
      String fileContent = originalContent;
      bool windowsLineEndings = fileContent.contains('\r\n');
      if (windowsLineEndings) {
        fileContent = fileContent.replaceAll('\r\n', '\n');
      }
      if (!fileContent.startsWith(changeLogHeader)) {
        return ReleaseProcessResultError(
          error: 'Current changelog does not start with the expected header ("$changeLogHeader"). If you have changed it in the configuration, please reflect the changes in the changelog file.',
        );
      }
      String previousEntries = fileContent.substring(changeLogHeader.length).replaceFirst(RegExp(r'^\n+'), '');
      if (previousEntries.isNotEmpty) {
        changeLogContent = '''$changeLogContent
$previousEntries''';
      }
      if (windowsLineEndings) {
        changeLogContent = changeLogContent.replaceAll('\n', '\r\n');
      }
    }
    if (readOptions(previousValues).dryRun) {
      cmd.dryRun('Would write the following entry to "CHANGELOG.md" :\n$markdownEntryHeader\n$markdownEntryContent');
      return ReleaseProcessResultSuccess(
        value: MarkdownEntryContent(
          content: markdownEntryContent,
        ),
      );
    }
    cmd.info('Writing changelog content...');
    changeLogFile.writeAsStringSync(changeLogContent);
    cmd.success('Done.');
    return ReleaseProcessResultSuccess(
      value: MarkdownEntryContent(
        content: markdownEntryContent,
        originalContents: {changeLogFile.path: originalContent},
      ),
    );
  }

  /// Generates the Markdown content corresponding to this entry.
  String _generateMarkdownContent({
    required ChangeLogEntry changeLogEntry,
    required _WriteChangelogProcessConfig config,
    required Map<String, dynamic> data,
  }) {
    String result = '';
    for (String type in changeLogEntry.types) {
      for (ConventionalCommitWithHash entry in changeLogEntry[type]!) {
        result += Template.parse(
          config.markdownEntryListItemTemplate,
          data: {
            ...data,
            'breaking': entry.isBreakingChange,
            'type': type,
            'description': entry.description,
            'hash': entry.hash,
          },
        ).render();
        result += '\n';
      }
    }
    if (result.trim().isEmpty) {
      String template = changeLogEntry.isInitialRelease ? config.markdownEntryInitialTemplate : config.markdownEntryEmptyTemplate;
      return '${Template.parse(template, data: data).render()}\n';
    }
    return result;
  }

  /// Reads the process configuration from the pubspec.yaml file.
  _WriteChangelogProcessConfig _readConfig(PubspecContent pubspecContent) => _WriteChangelogProcessConfig.fromYaml(readConfig(pubspecContent));
}

/// Holds the process configuration fields.
class _WriteChangelogProcessConfig {
  /// The changelog header.
  /// Should be a Markdown heading 1 level title.
  ///
  /// Read from the `header` field in the `changelog` section
  /// of the `release` section of the pubspec.yaml file.
  /// Defaults to `# 📰 Changelog`.
  final String changelogHeader;

  /// The template for the title of a changelog entry.
  /// Parsed with the following data :
  /// - `version`: The version of the changelog entry.
  /// - `build`: The build number of the changelog entry.
  /// - `date`: The date of the changelog entry.
  /// - `repo`: The Github repository, which is [githubRepository].
  ///
  /// Read from the `title` field in the `entry` section of the `changelog` section
  /// of the `release` section of the pubspec.yaml file.
  /// Defaults to `## v{{ version }}`.
  final String markdownEntryTitleTemplate;

  /// The template for the header of a changelog entry.
  /// Parsed with the following data :
  /// - `version`: The version of the changelog entry.
  /// - `build`: The build number of the changelog entry.
  /// - `date`: The date of the changelog entry.
  /// - `repo`: The Github repository, which is [githubRepository].
  ///
  /// Read from the `header` field in the `entry` section of the `changelog` section
  /// of the `release` section of the pubspec.yaml file.
  /// Defaults to `Released on {{ date | date: "MMMM d, yyyy" }}.`.
  final String markdownEntryHeaderTemplate;

  /// The template for a list item of a changelog entry.
  /// Parsed with the following data :
  /// - `version`: The version of the changelog entry.
  /// - `build`: The build number of the changelog entry.
  /// - `date`: The date of the changelog entry.
  /// - `repo`: The Github repository, which is [githubRepository].
  /// - `breaking`: Whether the changelog entry is a breaking change.
  /// - `type`: The type of the changelog entry.
  /// - `description`: The description of the changelog entry.
  /// - `hash`: The hash of the changelog entry.
  ///
  /// Read from the `item` field in the `entry` section of the `changelog` section
  /// of the `release` section of the pubspec.yaml file.
  /// Defaults to `* **{% if breaking %}BREAKING {% endif %}{{ type | upcase }}**: {{ description }} ({% if repo %}[#{{ hash }}](https://github.com/{{ repo }}/commit/{{ hash }}){% else %}#{{ hash }}{% endif %})`.
  final String markdownEntryListItemTemplate;

  /// The Liquid template used when no release notes remain after filtering.
  /// Uses the same data as [markdownEntryHeaderTemplate].
  /// Read from `release.changelog.entry.empty` in the pubspec.yaml file.
  /// Defaults to `No release note found for this version.`.
  final String markdownEntryEmptyTemplate;

  /// The Liquid template used for an initial release with no release notes.
  /// Uses the same data as [markdownEntryHeaderTemplate].
  /// Read from `release.changelog.entry.initial` in the pubspec.yaml file.
  /// Defaults to `**Initial release**.`.
  final String markdownEntryInitialTemplate;

  /// Creates a new [_WriteChangelogProcessConfig] instance.
  const _WriteChangelogProcessConfig({
    required this.changelogHeader,
    required this.markdownEntryTitleTemplate,
    required this.markdownEntryHeaderTemplate,
    required this.markdownEntryListItemTemplate,
    required this.markdownEntryEmptyTemplate,
    required this.markdownEntryInitialTemplate,
  });

  /// Creates a [_WriteChangelogProcessConfig] from a YAML config.
  factory _WriteChangelogProcessConfig.fromYaml(Map releaseConfig) {
    Map changelog = releaseConfig['changelog'] ?? {};
    Map changelogEntry = changelog['entry'] ?? {};
    return _WriteChangelogProcessConfig(
      changelogHeader: changelog['header'] ?? '# 📰 Changelog',
      markdownEntryTitleTemplate: changelogEntry['title'] ?? '## v{{ version }}',
      markdownEntryHeaderTemplate: changelogEntry['header'] ?? 'Released on {{ date | date: "MMMM d, yyyy" }}.',
      markdownEntryEmptyTemplate: changelogEntry['empty'] ?? 'No release note found for this version.',
      markdownEntryInitialTemplate: changelogEntry['initial'] ?? '**Initial release**.',
      markdownEntryListItemTemplate:
          changelogEntry['item'] ??
          '* **{% if breaking %}BREAKING {% endif %}{{ type | upcase }}**: {{ description }} ({% if repo %}[#{{ hash }}](https://github.com/{{ repo }}/commit/{{ hash }}){% else %}#{{ hash }}{% endif %})',
    );
  }
}

/// The result of the [WriteChangelogProcess].
class MarkdownEntryContent with ReleaseProcessResultValue, ReleaseProcessModifiedFiles {
  /// The content of the entry.
  final String content;

  @override
  List<String> get modifiedFiles => const ['CHANGELOG.md'];

  @override
  final Map<String, String?> originalContents;

  /// Creates a new [MarkdownEntryContent] instance.
  const MarkdownEntryContent({
    required this.content,
    this.originalContents = const {},
  });
}
