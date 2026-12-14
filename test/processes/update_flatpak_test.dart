import 'dart:io';

import 'package:pub_semver/pub_semver.dart';
import 'package:release/release.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

void main() {
  group('UpdateFlatpakProcess', () {
    late Directory tempDirectory;

    setUp(() {
      tempDirectory = Directory.systemTemp.createTempSync('release_update_flatpak_test_');
    });

    tearDown(() {
      tempDirectory.deleteSync(recursive: true);
    });

    test('prepends a release entry with changelog content', () async {
      File flatpakFile = File('${tempDirectory.path}/app.metainfo.xml')
        ..writeAsStringSync('''
<?xml version="1.0" encoding="UTF-8"?>
<component>
  <id>com.example.Sample</id>
  <releases>
    <release version="1.0.0" date="2025-01-01" />
  </releases>
</component>
''');
      ChangeLogEntry changeLogEntry = ChangeLogEntry.parseGitLog('''
abcdef0 feat: add release command
abcdef1 fix(internal): keep this internal
abcdef2 test: add coverage
''');

      ReleaseProcessResult result = await const UpdateFlatpakProcess().run(
        const Cmd(verbose: false),
        [
          _pubspecContent(flatpakPath: flatpakFile.path),
          changeLogEntry,
          const IgnoredScopesTypesHashes(scopes: ['internal'], types: ['test'], hashes: []),
          NewVersion(version: Version.parse('1.2.3+4')),
        ],
      );

      expect(result, isA<ReleaseProcessResultSuccess<FlatpakUpdated>>());

      XmlDocument document = XmlDocument.parse(flatpakFile.readAsStringSync());
      List<XmlElement> releases = document.findAllElements('release').toList();
      expect(releases, hasLength(2));
      expect(releases.first.getAttribute('version'), '1.2.3');
      expect(releases.first.findElements('url').single.innerText, 'https://github.com/Skyost/DartRelease/releases/tag/1.2.3');
      expect(releases.first.innerXml, contains('add release command'));
      expect(releases.first.innerXml, isNot(contains('keep this internal')));
      expect(releases.first.innerXml, isNot(contains('add coverage')));
      expect(releases.last.getAttribute('version'), '1.0.0');
    });

    test('keeps the formatting of the existing file', () async {
      File flatpakFile = File('${tempDirectory.path}/app.metainfo.xml')
        ..writeAsStringSync('''
<?xml version="1.0" encoding="UTF-8"?>
<!-- A comment. -->
<component type="desktop-application">
    <id>com.example.Sample</id>
    <description><p>Some <em>formatted</em> text.</p></description>
    <releases>
        <release version="1.0.0" date="2025-01-01"/>
    </releases>
</component>
''');

      await const UpdateFlatpakProcess().run(
        const Cmd(verbose: false),
        [
          _pubspecContent(flatpakPath: flatpakFile.path, tagPrefix: 'v'),
          ChangeLogEntry.parseGitLog('abcdef0 feat: add release command'),
          const IgnoredScopesTypesHashes(scopes: [], types: [], hashes: []),
          NewVersion(version: Version.parse('1.2.3-beta.1+4')),
        ],
      );

      String content = flatpakFile.readAsStringSync();
      String date = RegExp(r'date="([0-9-]+)"').firstMatch(content)!.group(1)!;
      expect(content, '''
<?xml version="1.0" encoding="UTF-8"?>
<!-- A comment. -->
<component type="desktop-application">
    <id>com.example.Sample</id>
    <description><p>Some <em>formatted</em> text.</p></description>
    <releases>
        <release version="1.2.3-beta.1" date="$date">
            <url type="details">https://github.com/Skyost/DartRelease/releases/tag/v1.2.3-beta.1</url>
            <description type="changelog">
                <ul>
                    <li>add release command</li>
                </ul>
            </description>
        </release>
        <release version="1.0.0" date="2025-01-01"/>
    </releases>
</component>
''');
    });

    test('adds a releases element when there is none, and no empty description', () async {
      File flatpakFile = File('${tempDirectory.path}/app.metainfo.xml')
        ..writeAsStringSync('''
<?xml version="1.0" encoding="UTF-8"?>
<component>
  <id>com.example.Sample</id>
</component>
''');

      await const UpdateFlatpakProcess().run(
        const Cmd(verbose: false),
        [
          _pubspecContent(flatpakPath: flatpakFile.path),
          ChangeLogEntry.parseGitLog('abcdef0 test: add coverage'),
          const IgnoredScopesTypesHashes(scopes: [], types: ['test'], hashes: []),
          NewVersion(version: Version.parse('1.2.3')),
        ],
      );

      String content = flatpakFile.readAsStringSync();
      String date = RegExp(r'date="([0-9-]+)"').firstMatch(content)!.group(1)!;
      expect(content, '''
<?xml version="1.0" encoding="UTF-8"?>
<component>
  <id>com.example.Sample</id>
  <releases>
    <release version="1.2.3" date="$date">
      <url type="details">https://github.com/Skyost/DartRelease/releases/tag/1.2.3</url>
    </release>
  </releases>
</component>
''');
    });

    test('cancels when flatpak file does not exist', () async {
      ReleaseProcessResult result = await const UpdateFlatpakProcess().run(
        const Cmd(verbose: false),
        [
          _pubspecContent(),
          const IgnoredScopesTypesHashes(scopes: [], types: [], hashes: []),
          NewVersion(version: Version.parse('1.2.3+4')),
        ],
      );

      expect(result, isA<ReleaseProcessResultCancelled>());
    });
  });
}

PubspecContent _pubspecContent({String? flatpakPath, String? tagPrefix}) => PubspecContent.fromYaml(
  {
    'version': '1.0.0',
    'repository': 'https://github.com/Skyost/DartRelease',
    'release': {
      'flatpakPath': ?flatpakPath,
      if (tagPrefix != null) 'git': {'tagPrefix': tagPrefix},
    },
  },
  '',
);
