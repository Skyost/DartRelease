import 'dart:async';

import 'package:meta/meta.dart';
import 'package:release/src/processes/processes.dart';
import 'package:release/src/release.dart';
import 'package:release/src/release_options.dart';
import 'package:release/src/utils/cmd.dart';

/// A process that can be run by the [Release] utility.
mixin ReleaseProcess {
  /// The default processes to run.
  static const List<ReleaseProcess> allProcesses = [
    ReadPubspecProcess(),
    CheckRepositoryProcess(),
    FindChangesProcess(),
    NewVersionProcess(),
    CheckTagProcess(),
    AskIgnoredScopesTypesHashesProcess(),
    WriteChangelogProcess(),
    UpdatePubspecProcess(),
    UpdateFlatpakProcess(),
    UpdateSnapcraftProcess(),
    CheckPackageProcess(),
    CommitAndPushProcess(),
    CreateGithubReleaseProcess(),
    CreateTagProcess(),
    PubPublishProcess(),
  ];

  /// The process id.
  String get id;

  /// Runs the process.
  FutureOr<ReleaseProcessResult> run(Cmd cmd, List<ReleaseProcessResultValue> previousValues);

  /// Finds the first success value in the list.
  @protected
  T? findValue<T extends ReleaseProcessResultValue>(List<ReleaseProcessResultValue> previousValues) => previousValues.whereType<T>().firstOrNull;

  /// Reads the release options.
  @protected
  ReleaseOptions readOptions(List<ReleaseProcessResultValue> previousValues) => findValue<ReleaseOptions>(previousValues) ?? const ReleaseOptions();

  /// Finds a [ReleaseProcess] by its id.
  static ReleaseProcess? fromId(String id) {
    for (ReleaseProcess process in allProcesses) {
      if (process.id == id) {
        return process;
      }
    }
    return null;
  }

  /// Parses a comma separated list of process ids.
  ///
  /// Throws an [ArgumentError] for unknown, repeated or missing steps before
  /// any of the selected processes can change files or create tags.
  static List<ReleaseProcess> parseIds(String ids) {
    List<ReleaseProcess> result = [];
    List<String> unknownIds = [];
    for (String id in ids.split(',')) {
      String trimmed = id.trim();
      if (trimmed.isEmpty) {
        continue;
      }
      ReleaseProcess? process = fromId(trimmed);
      if (process == null) {
        unknownIds.add(trimmed);
      } else {
        result.add(process);
      }
    }
    if (unknownIds.isNotEmpty) {
      throw ArgumentError('Unknown process ${unknownIds.length == 1 ? 'id' : 'ids'} : ${unknownIds.join(', ')}. Available ids are : ${allProcesses.map((process) => process.id).join(', ')}.');
    }
    if (result.isEmpty) {
      throw ArgumentError('No process id given.');
    }
    _validateSelection(result);
    return result;
  }

  /// Validates only the built-in CLI steps. Library users may supply their own
  /// processes that produce the same result values.
  static void _validateSelection(List<ReleaseProcess> processes) {
    Set<String> selected = {};
    for (ReleaseProcess process in processes) {
      if (selected.contains(process.id)) {
        throw ArgumentError('Duplicate process "${process.id}".');
      }
      List<String> requiredIds = [
        if (process is PubspecDependantReleaseProcess) 'read-pubspec',
        ...switch (process) {
          NewVersionProcess() => ['find-changes'],
          CheckTagProcess() || UpdatePubspecProcess() || UpdateSnapcraftProcess() => ['new-version'],
          WriteChangelogProcess() || UpdateFlatpakProcess() => ['new-version', 'ask-ignored-scopes-types-hashes'],
          CreateGithubReleaseProcess() || CreateTagProcess() => ['new-version', 'commit-and-push'],
          _ => <String>[],
        },
      ];
      Iterable<String> missing = requiredIds.where((String id) => !selected.contains(id));
      if (missing.isNotEmpty) {
        throw ArgumentError('Process "${process.id}" requires these earlier steps: ${missing.join(', ')}.');
      }
      const List<String> writers = ['write-changelog', 'update-pubspec', 'update-flatpak', 'update-snapcraft'];
      if (process is CommitAndPushProcess && !writers.any(selected.contains)) {
        throw ArgumentError('Process "${process.id}" requires a previous file update (${writers.join(', ')}).');
      }
      selected.add(process.id);
    }
  }
}

/// A value used by a [ReleaseProcess].
mixin ReleaseProcessResultValue {}

/// A [ReleaseProcessResultValue] of a process that has modified some files.
/// These files are committed by the [CommitAndPushProcess], and restored if the release
/// fails before.
mixin ReleaseProcessModifiedFiles on ReleaseProcessResultValue {
  /// The paths of the modified files, that should be committed.
  List<String> get modifiedFiles;

  /// The original contents of the modified files, by path.
  /// A `null` content means that the file did not exist.
  /// Should be empty in dry run mode, as nothing has been modified.
  Map<String, String?> get originalContents;
}

/// The result of a [ReleaseProcess].
sealed class ReleaseProcessResult {
  /// Creates a new [ReleaseProcessResult] instance.
  const ReleaseProcessResult();
}

/// The result of a successful [ReleaseProcess].
class ReleaseProcessResultSuccess<T extends ReleaseProcessResultValue> extends ReleaseProcessResult {
  /// The value of the result.
  final T value;

  /// Creates a new [ReleaseProcessResultSuccess] instance.
  const ReleaseProcessResultSuccess({
    required this.value,
  });
}

/// The result of a cancelled [ReleaseProcess].
class ReleaseProcessResultCancelled extends ReleaseProcessResult {
  /// Whether the release process should stop.
  final bool stop;

  /// Creates a new [ReleaseProcessResultCancelled] instance.
  const ReleaseProcessResultCancelled({
    this.stop = false,
  });
}

/// The result of a failed [ReleaseProcess].
class ReleaseProcessResultError extends ReleaseProcessResult {
  /// Work that succeeded before a later part of the same process failed.
  final ReleaseProcessResultValue? partialResult;

  /// The error.
  final dynamic error;

  /// The stack trace.
  final StackTrace stackTrace;

  /// Whether the release process should stop.
  /// If `false`, the next processes are run, but the release is still considered as failed.
  final bool stop;

  /// Creates a new [ReleaseProcessResultError] instance.
  ReleaseProcessResultError({
    required this.error,
    this.partialResult,
    StackTrace? stackTrace,
    this.stop = true,
  }) : stackTrace = stackTrace ?? StackTrace.current;
}
