import 'dart:io';

import 'package:release/src/processes/new_version.dart';
import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/read_pubspec.dart';
import 'package:release/src/utils/cmd.dart';
import 'package:release/src/utils/version.dart';
import 'package:yaml_edit/yaml_edit.dart';

/// A process that updates the snapcraft.yaml file.
class UpdateSnapcraftProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [UpdateSnapcraftProcess] instance.
  const UpdateSnapcraftProcess();

  @override
  String get id => 'update-snapcraft';

  @override
  ReleaseProcessResult runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) {
    NewVersion? newVersion = findValue<NewVersion>(previousValues);
    if (newVersion == null) {
      return const ReleaseProcessResultCancelled();
    }
    _UpdateSnapcraftProcessConfig config = _readConfig(pubspecContent);
    File snapcraftFile = File(config.snapcraftPath);
    if (!snapcraftFile.existsSync()) {
      return const ReleaseProcessResultCancelled();
    }

    String version = newVersion.version.buildName(includePreRelease: true);
    String originalContent = snapcraftFile.readAsStringSync();
    YamlEditor editor = YamlEditor(originalContent);
    editor.update(['version'], version);
    String newContent = editor.toString();
    if (readOptions(previousValues).dryRun) {
      cmd.dryRun('Would write version "$version" to "${config.snapcraftPath}".');
    } else {
      cmd.info('Writing version to "${config.snapcraftPath}"...');
      snapcraftFile.writeAsStringSync(newContent);
      cmd.success('Done.');
    }

    return ReleaseProcessResultSuccess(
      value: SnapcraftUpdated(
        snapcraftPath: config.snapcraftPath,
        newContent: newContent,
        originalContents: readOptions(previousValues).dryRun ? const {} : {config.snapcraftPath: originalContent},
      ),
    );
  }

  /// Reads the process configuration from the pubspec.yaml file.
  _UpdateSnapcraftProcessConfig _readConfig(PubspecContent pubspecContent) => _UpdateSnapcraftProcessConfig.fromYaml(readConfig(pubspecContent));
}

/// Holds the process configuration fields.
class _UpdateSnapcraftProcessConfig {
  /// The path to the snapcraft.yaml file.
  ///
  /// Defaults to `./snap/snapcraft.yaml`.
  final String snapcraftPath;

  /// Creates a new [_UpdateSnapcraftProcessConfig] instance.
  const _UpdateSnapcraftProcessConfig({
    required this.snapcraftPath,
  });

  /// Creates a [_UpdateSnapcraftProcessConfig] from a YAML config.
  factory _UpdateSnapcraftProcessConfig.fromYaml(Map releaseConfig) => _UpdateSnapcraftProcessConfig(
    snapcraftPath: releaseConfig['snapcraftPath'] ?? './snap/snapcraft.yaml',
  );
}

/// The result of the [UpdateSnapcraftProcess].
class SnapcraftUpdated with ReleaseProcessResultValue, ReleaseProcessModifiedFiles {
  /// The path to the snapcraft.yaml file.
  final String snapcraftPath;

  /// The new content of the snapcraft.yaml file.
  final String newContent;

  @override
  List<String> get modifiedFiles => [snapcraftPath];

  @override
  final Map<String, String?> originalContents;

  /// Creates a new [SnapcraftUpdated] instance.
  const SnapcraftUpdated({
    required this.snapcraftPath,
    required this.newContent,
    this.originalContents = const {},
  });
}
