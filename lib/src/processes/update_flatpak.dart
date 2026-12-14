import 'dart:io';

import 'package:release/src/processes/ask_ignored_scopes_types_hashes.dart';
import 'package:release/src/processes/find_changes.dart';
import 'package:release/src/processes/new_version.dart';
import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/read_pubspec.dart';
import 'package:release/src/utils/cmd.dart';
import 'package:release/src/utils/version.dart';
import 'package:xml/xml.dart';

/// A process that updates the flatpak.yaml file.
class UpdateFlatpakProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [UpdateFlatpakProcess] instance.
  const UpdateFlatpakProcess();

  @override
  String get id => 'update-flatpak';

  @override
  ReleaseProcessResult runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) {
    IgnoredScopesTypesHashes? ignoredScopesTypesHashes = findValue<IgnoredScopesTypesHashes>(previousValues);
    NewVersion? newVersion = findValue<NewVersion>(previousValues);
    if (ignoredScopesTypesHashes == null || newVersion == null) {
      return const ReleaseProcessResultCancelled();
    }
    _UpdateFlatpakProcessConfig config = _readConfig(pubspecContent);
    File flatpakFile = File(config.flatpakPath);
    if (!flatpakFile.existsSync()) {
      return const ReleaseProcessResultCancelled();
    }

    if (!readOptions(previousValues).dryRun) {
      cmd.info('Updating "${config.flatpakPath}"...');
    }

    ChangeLogEntry? changeLogEntry = findValue<ChangeLogEntry>(previousValues)?.filter(
      ignoredScopes: ignoredScopesTypesHashes.scopes,
      ignoredTypes: ignoredScopesTypesHashes.types,
      ignoredHashes: ignoredScopesTypesHashes.hashes,
    );
    String? githubRepository = readGithubRepository(pubspecContent);
    String formatDate(DateTime date) {
      String month = date.month.toString().padLeft(2, '0');
      String day = date.day.toString().padLeft(2, '0');
      return '${date.year}-$month-$day';
    }

    XmlElement release = XmlElement(
      const XmlName.parts('release'),
      [
        XmlAttribute(const XmlName.parts('version'), newVersion.version.buildName(includePreRelease: true)),
        XmlAttribute(const XmlName.parts('date'), formatDate(DateTime.now())),
      ],
      [
        if (githubRepository != null)
          XmlElement(
            const XmlName.parts('url'),
            [
              XmlAttribute(const XmlName.parts('type'), 'details'),
            ],
            [
              XmlText('https://github.com/$githubRepository/releases/tag/${newVersion.version.buildTagName(prefix: readGitConfig(pubspecContent).tagPrefix)}'),
            ],
          ),
        if (changeLogEntry != null && !changeLogEntry.isEmpty)
          XmlElement(
            const XmlName.parts('description'),
            [
              XmlAttribute(const XmlName.parts('type'), 'changelog'),
            ],
            [
              _generateDescription(
                changeLogEntry: changeLogEntry,
              ),
            ],
          ),
      ],
    );

    String originalContent = flatpakFile.readAsStringSync();
    XmlDocument document = XmlDocument.parse(originalContent);
    _insertRelease(document, release);

    String newContent = document.toXmlString();
    if (readOptions(previousValues).dryRun) {
      cmd.dryRun('Would add the following release to "${config.flatpakPath}" :\n${release.toXmlString(pretty: true)}');
    } else {
      flatpakFile.writeAsStringSync(newContent);
      cmd.success('Done.');
    }

    return ReleaseProcessResultSuccess(
      value: FlatpakUpdated(
        flatpakPath: config.flatpakPath,
        newContent: newContent,
        originalContents: readOptions(previousValues).dryRun ? const {} : {config.flatpakPath: originalContent},
      ),
    );
  }

  /// Reads the process configuration from the pubspec.yaml file.
  _UpdateFlatpakProcessConfig _readConfig(PubspecContent pubspecContent) => _UpdateFlatpakProcessConfig.fromYaml(readConfig(pubspecContent));

  /// Inserts the [release] element at the top of the `releases` element of the [document]
  /// (creating it if needed), while preserving the existing formatting.
  void _insertRelease(XmlDocument document, XmlElement release) {
    XmlElement root = document.rootElement;
    String rootIndentation = _readIndentation(root) ?? '';
    XmlElement? releases = root.findElements('releases').firstOrNull;
    if (releases == null) {
      String releasesIndentation = _readIndentation(root.childElements.firstOrNull) ?? '$rootIndentation  ';
      String releaseIndentation = '$releasesIndentation${_readIndentationUnit(rootIndentation, releasesIndentation)}';
      releases = XmlElement(
        const XmlName.parts('releases'),
        [],
        [
          XmlText('\n$releaseIndentation'),
          _format(release, releaseIndentation, _readIndentationUnit(rootIndentation, releasesIndentation)),
          XmlText('\n$releasesIndentation'),
        ],
      );
      List<XmlNode> nodes = [XmlText('\n$releasesIndentation'), releases];
      XmlNode? lastChild = root.children.lastOrNull;
      if (lastChild is XmlText && lastChild.value.trim().isEmpty) {
        root.children.insertAll(root.children.length - 1, nodes);
      } else {
        root.children.addAll([...nodes, XmlText('\n$rootIndentation')]);
      }
      return;
    }

    String releasesIndentation = _readIndentation(releases) ?? '$rootIndentation  ';
    XmlElement? firstRelease = releases.childElements.firstOrNull;
    String? releaseIndentation = _readIndentation(firstRelease);
    String unit = releaseIndentation == null ? _readIndentationUnit(rootIndentation, releasesIndentation) : _readIndentationUnit(releasesIndentation, releaseIndentation);
    if (firstRelease == null || releaseIndentation == null) {
      releaseIndentation = '$releasesIndentation$unit';
      releases.children.insertAll(0, [
        XmlText('\n$releaseIndentation'),
        _format(release, releaseIndentation, unit),
        if (firstRelease == null) XmlText('\n$releasesIndentation'),
      ]);
      return;
    }
    releases.children.insertAll(releases.children.indexOf(firstRelease), [
      _format(release, releaseIndentation, unit),
      XmlText('\n$releaseIndentation'),
    ]);
  }

  /// Reads the indentation of the given [node], using the whitespace that precedes it.
  /// Returns `null` if it cannot be determined.
  String? _readIndentation(XmlNode? node) {
    XmlNode? previous = node?.previousSibling;
    if (previous is! XmlText || !previous.value.contains('\n')) {
      return null;
    }
    String indentation = previous.value.substring(previous.value.lastIndexOf('\n') + 1);
    return indentation.trim().isEmpty ? indentation : null;
  }

  /// Reads the indentation unit, using the [parentIndentation] and the [childIndentation].
  /// Defaults to two spaces.
  String _readIndentationUnit(String parentIndentation, String childIndentation) {
    if (childIndentation.length > parentIndentation.length && childIndentation.startsWith(parentIndentation)) {
      return childIndentation.substring(parentIndentation.length);
    }
    return '  ';
  }

  /// Formats the [element], so that it can be inserted at the given [indentation].
  XmlElement _format(XmlElement element, String indentation, String unit) {
    String formatted = element.toXmlString(pretty: true, indent: unit).replaceAll('\n', '\n$indentation');
    return XmlDocumentFragment.parse(formatted).firstElementChild!.copy();
  }

  /// Generates the description of a given changelog entry.
  XmlElement _generateDescription({
    required ChangeLogEntry changeLogEntry,
  }) {
    List<XmlElement> result = [];
    for (String type in changeLogEntry.types) {
      for (ConventionalCommitWithHash entry in changeLogEntry[type]!) {
        if (entry.description != null) {
          result.add(
            XmlElement(
              const XmlName.parts('li'),
              [],
              [
                XmlText(entry.description!),
              ],
            ),
          );
        }
      }
    }
    return XmlElement(
      const XmlName.parts('ul'),
      [],
      result,
    );
  }
}

/// Holds the process configuration fields.
class _UpdateFlatpakProcessConfig {
  /// The path to the flatpak metadata file.
  ///
  /// Defaults to `./flatpak/app.metainfo.xml`.
  final String flatpakPath;

  /// Creates a new [_UpdateFlatpakProcessConfig] instance.
  const _UpdateFlatpakProcessConfig({
    required this.flatpakPath,
  });

  /// Creates a [_UpdateFlatpakProcessConfig] from a YAML config.
  factory _UpdateFlatpakProcessConfig.fromYaml(Map releaseConfig) => _UpdateFlatpakProcessConfig(
    flatpakPath: releaseConfig['flatpakPath'] ?? './flatpak/app.metainfo.xml',
  );
}

/// The result of the [UpdateFlatpakProcess].
class FlatpakUpdated with ReleaseProcessResultValue, ReleaseProcessModifiedFiles {
  /// The path to the flatpak metadata file.
  final String flatpakPath;

  /// The new content of the flatpak.yaml file.
  final String newContent;

  @override
  List<String> get modifiedFiles => [flatpakPath];

  @override
  final Map<String, String?> originalContents;

  /// Creates a new [FlatpakUpdated] instance.
  const FlatpakUpdated({
    required this.flatpakPath,
    required this.newContent,
    this.originalContents = const {},
  });
}
