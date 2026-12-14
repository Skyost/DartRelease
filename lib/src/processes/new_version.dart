import 'package:pub_semver/pub_semver.dart';
import 'package:release/src/processes/find_changes.dart';
import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/read_pubspec.dart';
import 'package:release/src/utils/cmd.dart';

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
    Version newVersion = changeLogEntry.bumpVersion(pubspecContent.version);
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
