import 'dart:io';

import 'package:release/src/processes/new_version.dart';
import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/read_pubspec.dart';
import 'package:release/src/utils/cmd.dart';
import 'package:release/src/utils/files.dart';
import 'package:yaml_edit/yaml_edit.dart';

/// A process that updates the pubspec.yaml file.
class UpdatePubspecProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [UpdatePubspecProcess] instance.
  const UpdatePubspecProcess();

  @override
  String get id => 'update-pubspec';

  @override
  Future<ReleaseProcessResult> runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) async {
    NewVersion? newVersion = findValue<NewVersion>(previousValues);
    if (newVersion == null) {
      return const ReleaseProcessResultCancelled();
    }
    YamlEditor editor = YamlEditor(pubspecContent.rawContent);
    editor.update(['version'], newVersion.version.toString());
    String newContent = editor.toString();
    if (readOptions(previousValues).dryRun) {
      cmd.dryRun('Would write version "${newVersion.version}" to "pubspec.yaml" and run `dart pub get`.');
      return ReleaseProcessResultSuccess(
        value: PubspecUpdated(
          newContent: newContent,
        ),
      );
    }
    cmd.info('Writing version to "pubspec.yaml" and running `dart pub get`...');

    File pubspecFile = File('./pubspec.yaml');
    File pubspecLockFile = File('./pubspec.lock');
    Map<String, String?> originalContents = {
      for (File file in [pubspecFile, pubspecLockFile]) file.path: file.existsSync() ? file.readAsStringSync() : null,
    };
    try {
      pubspecFile.writeAsStringSync(newContent);
      ProcessResult result = await cmd.run(executable: 'dart', arguments: ['pub', 'get']);
      if (result.exitCode != 0) {
        throw ProcessException('dart', ['pub', 'get'], result.stderr.toString().trim(), result.exitCode);
      }
    } catch (error, stackTrace) {
      restoreFiles(originalContents);
      return ReleaseProcessResultError(error: '`dart pub get` failed. $error', stackTrace: stackTrace);
    }
    cmd.success('Done.');
    return ReleaseProcessResultSuccess(
      value: PubspecUpdated(
        newContent: newContent,
        originalContents: originalContents,
      ),
    );
  }
}

/// The result of the [UpdatePubspecProcess].
class PubspecUpdated with ReleaseProcessResultValue, ReleaseProcessModifiedFiles {
  /// The new content of the pubspec.yaml file.
  final String newContent;

  @override
  List<String> get modifiedFiles => const ['pubspec.yaml', 'pubspec.lock'];

  @override
  final Map<String, String?> originalContents;

  /// Creates a new [PubspecUpdated] instance.
  const PubspecUpdated({
    required this.newContent,
    this.originalContents = const {},
  });
}
