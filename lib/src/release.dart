import 'package:release/src/processes/commit_push.dart';
import 'package:release/src/processes/create_github_release.dart';
import 'package:release/src/processes/create_tag.dart';
import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/pub_publish.dart';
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
            _handleFailure(cmd, results);
            return success;
          }
      }
    }
    if (!success) {
      _handleFailure(cmd, results);
    }
    return success;
  }

  /// Reports completed work after a partial release, or restores uncommitted files.
  void _handleFailure(Cmd cmd, List<ReleaseProcessResultValue> results) {
    if (options.dryRun) {
      return;
    }
    List<String> completed = [
      for (CommitPushResult commit in results.whereType<CommitPushResult>())
        if (commit.committed) commit.pushed ? 'Commit pushed' : 'Commit created locally',
      for (GithubReleaseCreated release in results.whereType<GithubReleaseCreated>()) release.tagName.isEmpty ? 'GitHub release created' : 'GitHub release ${release.tagName} created',
      for (TagCreated tag in results.whereType<TagCreated>()) 'Tag ${tag.name} ${tag.pushed ? 'pushed' : 'created locally'}',
      if (results.whereType<PubPublished>().isNotEmpty) 'Package published',
    ];
    if (completed.isNotEmpty) {
      cmd.warning('Release incomplete. Already completed: ${completed.join(', ')}.');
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
