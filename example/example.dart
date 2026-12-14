import 'dart:io';

import 'package:release/release.dart';

/// Runs a release from your own code, with an additional custom process.
///
/// Add `release` as a dependency (not only a dev dependency), then run this file
/// from the root of your package : `dart run tool/release.dart`.
Future<void> main(List<String> args) async {
  Release release = Release(
    processes: [
      // Use the default processes, and insert ours right after the pubspec.yaml update.
      for (ReleaseProcess process in ReleaseProcess.allProcesses) ...[
        process,
        if (process is UpdatePubspecProcess) const WriteVersionFileProcess(),
      ],
    ],
    options: ReleaseOptions(
      // Only display what would be done.
      dryRun: args.contains('--dry-run'),
    ),
    onResult: (process, result) {
      if (result is ReleaseProcessResultError) {
        stderr.writeln('The "${process.id}" process has failed : ${result.error}');
      }
    },
  );
  if (!await release.release()) {
    exitCode = 1;
  }
}

/// A process that writes the new version to `lib/src/version.dart`.
///
/// Mixing in [PubspecDependantReleaseProcess] gives access to the pubspec.yaml content
/// (and to the `release` section, using [readConfig]).
class WriteVersionFileProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [WriteVersionFileProcess] instance.
  const WriteVersionFileProcess();

  @override
  String get id => 'write-version-file';

  @override
  ReleaseProcessResult runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) {
    // Values returned by the previous processes can be read using `findValue`.
    NewVersion? newVersion = findValue<NewVersion>(previousValues);
    if (newVersion == null) {
      // Skip this process, without stopping the release.
      return const ReleaseProcessResultCancelled();
    }

    // Reads an optional `versionFile` field in the `release` section of the pubspec.yaml file.
    String path = readConfig(pubspecContent)['versionFile'] ?? 'lib/src/version.dart';
    File file = File(path);
    String content = "/// The package version.\nconst String packageVersion = '${newVersion.version}';\n";
    if (readOptions(previousValues).dryRun) {
      cmd.dryRun('Would write version "${newVersion.version}" to "$path".');
      return ReleaseProcessResultSuccess(value: VersionFileWritten(path: path));
    }

    cmd.info('Writing version to "$path"...');
    String? originalContent = file.existsSync() ? file.readAsStringSync() : null;
    file
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    cmd.success('Done.');
    return ReleaseProcessResultSuccess(
      value: VersionFileWritten(
        path: path,
        // Allows the file to be restored if the release fails before being committed.
        originalContents: {path: originalContent},
      ),
    );
  }
}

/// The result of the [WriteVersionFileProcess], available to the next processes.
///
/// Mixing in [ReleaseProcessModifiedFiles] allows the file to be committed by the
/// [CommitAndPushProcess], and to be restored if the release fails before.
class VersionFileWritten with ReleaseProcessResultValue, ReleaseProcessModifiedFiles {
  /// The path of the version file.
  final String path;

  @override
  List<String> get modifiedFiles => [path];

  @override
  final Map<String, String?> originalContents;

  /// Creates a new [VersionFileWritten] instance.
  const VersionFileWritten({
    required this.path,
    this.originalContents = const {},
  });
}
