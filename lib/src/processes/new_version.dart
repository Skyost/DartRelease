import 'package:pub_semver/pub_semver.dart';
import 'package:release/src/processes/find_changes.dart';
import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/read_pubspec.dart';
import 'package:release/src/release_options.dart';
import 'package:release/src/utils/cmd.dart';
import 'package:release/src/utils/git.dart';
import 'package:release/src/utils/version.dart';

/// A process that asks the user for a new version.
class NewVersionProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [NewVersionProcess] instance.
  const NewVersionProcess();

  @override
  String get id => 'new-version';

  @override
  ReleaseProcessResult runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) {
    ChangeLogEntry? changeLogEntry = findValue<ChangeLogEntry>(previousValues);
    if (changeLogEntry == null) {
      return const ReleaseProcessResultCancelled();
    }
    _NewVersionProcessConfig config = _readConfig(pubspecContent);
    Version newVersion = changeLogEntry.bumpVersion(pubspecContent.version, bumpMinorOnFeature: config.bumpMinorOnFeature);
    ReleaseOptions options = readOptions(previousValues);
    if (options.version != null || options.assumeYes) {
      newVersion = options.version ?? newVersion;
      cmd.info('New version is "$newVersion".');
      return ReleaseProcessResultSuccess(
        value: NewVersion(
          version: newVersion,
        ),
      );
    }
    while (true) {
      cmd.prompt('Proposed new version is "$newVersion", enter "Y" to continue or type a new version proposal. Type "N" to cancel. ');
      String? input = cmd.readLine();
      if (input == null || input.toUpperCase() == 'N') {
        return const ReleaseProcessResultCancelled(stop: true);
      }
      if (input.isEmpty || input.toUpperCase() == 'Y') {
        break;
      }
      try {
        newVersion = Version.parse(input);
        break;
      } on FormatException {
        cmd.error('"$input" is not a valid version.');
      }
    }
    return ReleaseProcessResultSuccess(
      value: NewVersion(
        version: newVersion,
      ),
    );
  }

  /// Reads the process configuration from the pubspec.yaml file.
  _NewVersionProcessConfig _readConfig(PubspecContent pubspecContent) => _NewVersionProcessConfig.fromYaml(readConfig(pubspecContent));
}

/// Holds the process configuration fields.
class _NewVersionProcessConfig {
  /// Whether a feature should bump the minor version (only after `1.0.0`).
  ///
  /// Read from the `bumpMinorOnFeature` field in the `version` section of the `release` section
  /// of the pubspec.yaml file.
  /// Defaults to `false`.
  final bool bumpMinorOnFeature;

  /// Creates a new [_NewVersionProcessConfig] instance.
  const _NewVersionProcessConfig({
    required this.bumpMinorOnFeature,
  });

  /// Creates a [_NewVersionProcessConfig] from a YAML config.
  factory _NewVersionProcessConfig.fromYaml(Map releaseConfig) {
    Map version = releaseConfig['version'] ?? {};
    return _NewVersionProcessConfig(
      bumpMinorOnFeature: version['bumpMinorOnFeature'] ?? false,
    );
  }
}

/// The result of the [NewVersionProcess].
class NewVersion with ReleaseProcessResultValue {
  /// The new version.
  final Version version;

  /// Creates a new [NewVersion] instance.
  const NewVersion({
    required this.version,
  });
}

/// Checks the chosen tag before writing any release files.
class CheckTagProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  const CheckTagProcess();

  @override
  String get id => 'check-tag';

  @override
  Future<ReleaseProcessResult> runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) async {
    final version = findValue<NewVersion>(previousValues);
    if (version == null) {
      return const ReleaseProcessResultCancelled();
    }
    final config = readGitConfig(pubspecContent);
    final tag = version.version.buildTagName(prefix: config.tagPrefix);
    final conflict = await Git(cmd: cmd).tagConflict(tag, config.remoteName);
    if (conflict != null) {
      return ReleaseProcessResultError(error: conflict);
    }
    return const ReleaseProcessResultSuccess(value: TagChecked());
  }
}

/// The release tag is available.
class TagChecked with ReleaseProcessResultValue {
  const TagChecked();
}
