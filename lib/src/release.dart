import 'package:release/src/processes/commit_push.dart';
import 'package:release/src/processes/process.dart';
import 'package:release/src/release_options.dart';
import 'package:release/src/utils/cmd.dart';
import 'package:release/src/utils/files.dart';

/// The `release` utility main class.
class Release {
  /// Whether to print verbose output.
  final bool verbose;

  /// The processes to run.
  final List<ReleaseProcess> processes;

  /// The release options.
  final ReleaseOptions options;

  /// Called when a process result is received.
  final void Function(ReleaseProcess process, ReleaseProcessResult result)? onResult;

  /// Creates a new [Release] instance.
  const Release({
    this.verbose = false,
    this.processes = ReleaseProcess.allProcesses,
    this.options = const ReleaseOptions(),
    this.onResult,
  });

  /// Runs the release process.
  /// Returns `false` if a process has failed.
  Future<bool> release() async {
    Cmd cmd = Cmd(verbose: verbose, assumeYes: options.assumeYes);
    if (options.dryRun) {
      cmd.warning('Dry run : nothing will be modified.');
    }
    List<ReleaseProcessResultValue> results = [options];
    bool success = true;
    for (ReleaseProcess process in processes) {
      ReleaseProcessResult result;
      try {
        result = await process.run(cmd, results);
      } catch (ex, stackTrace) {
        result = ReleaseProcessResultError(error: ex, stackTrace: stackTrace);
      }
      onResult?.call(process, result);
      switch (result) {
        case ReleaseProcessResultSuccess(:ReleaseProcessResultValue value):
          results.add(value);
        case ReleaseProcessResultCancelled(:bool stop):
          if (stop) {
            return success;
          }
        case ReleaseProcessResultError(:bool stop, :final partialResult):
          success = false;
          if (partialResult != null) {
            results.add(partialResult);
          }
          if (stop) {
            _rollback(cmd, results);
            return success;
          }
      }
    }
    if (!success) {
      _rollback(cmd, results);
    }
    return success;
  }

  /// Restores the files modified by the processes, if they have not been committed.
  void _rollback(Cmd cmd, List<ReleaseProcessResultValue> results) {
    if (results.whereType<CommitPushResult>().any((result) => result.committed)) {
      return;
    }
    Map<String, String?> originalContents = {};
    for (ReleaseProcessModifiedFiles result in results.whereType<ReleaseProcessModifiedFiles>().toList().reversed) {
      originalContents.addAll(result.originalContents);
    }
    if (originalContents.isEmpty) {
      return;
    }
    cmd.info('Restoring the modified files (${originalContents.keys.join(', ')})...');
    try {
      restoreFiles(originalContents);
      cmd.success('Done.');
    } catch (ex) {
      cmd.error('Cannot restore the modified files : $ex');
    }
  }
}
