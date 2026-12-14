import 'package:release/src/processes/process.dart';
import 'package:release/src/utils/cmd.dart';

/// The `release` utility main class.
class Release {
  /// Whether to print verbose output.
  final bool verbose;

  /// The processes to run.
  final List<ReleaseProcess> processes;

  /// Called when a process result is received.
  final void Function(ReleaseProcess process, ReleaseProcessResult result)? onResult;

  /// Creates a new [Release] instance.
  const Release({
    this.verbose = false,
    this.processes = ReleaseProcess.allProcesses,
    this.onResult,
  });

  /// Runs the release process.
  /// Returns `false` if a process has failed.
  Future<bool> release() async {
    Cmd cmd = Cmd(verbose: verbose);
    List<ReleaseProcessResultValue> results = [];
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
        case ReleaseProcessResultError(:bool stop):
          success = false;
          if (stop) {
            return success;
          }
      }
    }
    return success;
  }
}
