import 'package:release/src/processes/processes.dart';
import 'package:release/src/utils/cmd.dart';
import 'package:release/src/utils/git.dart';

/// A process that asks the user to commit and push the changes.
class CommitAndPushProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [CommitAndPushProcess] instance.
  const CommitAndPushProcess();

  @override
  String get id => 'commit-and-push';

  @override
  Future<ReleaseProcessResult> runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) async {
    bool hasPubspecChanged = findValue<PubspecUpdated>(previousValues) != null;
    FlatpakUpdated? flatpakUpdated = findValue<FlatpakUpdated>(previousValues);
    SnapcraftUpdated? snapcraftUpdated = findValue<SnapcraftUpdated>(previousValues);
    bool hasChangelogChanged = findValue<MarkdownEntryContent>(previousValues) != null;
    if (!hasPubspecChanged && flatpakUpdated == null && snapcraftUpdated == null && !hasChangelogChanged) {
      return const ReleaseProcessResultCancelled();
    }

    bool commit = cmd.askQuestion('Do you want to commit the changes ?');
    if (!commit) {
      return const ReleaseProcessResultCancelled();
    }

    _CommitAndPushProcessConfig config = _readConfig(pubspecContent);
    GitConfig gitConfig = readGitConfig(pubspecContent);
    List<String> files = [
      if (hasPubspecChanged) ...[
        'pubspec.yaml',
        'pubspec.lock',
      ],
      if (flatpakUpdated != null) flatpakUpdated.flatpakPath,
      if (snapcraftUpdated != null) snapcraftUpdated.snapcraftPath,
      if (hasChangelogChanged) 'CHANGELOG.md',
    ];
    if (readOptions(previousValues).dryRun) {
      cmd.dryRun('Would commit ${files.join(', ')} with the message "${config.newVersionCommitMessage}".');
      bool push = cmd.askQuestion('Do you want to push the changes ?');
      if (push) {
        cmd.dryRun('Would push "${gitConfig.pushRefspec}" to "${gitConfig.remoteName}".');
      }
      return ReleaseProcessResultSuccess(
        value: CommitPushResult(
          committed: true,
          pushed: push,
        ),
      );
    }
    cmd.info('Committing changes...');
    Git git = Git(cmd: cmd);
    bool commitResult = await git.commit(
      files: files,
      message: config.newVersionCommitMessage,
    );
    if (!commitResult) {
      return ReleaseProcessResultError(error: 'Commit failed.');
    }
    const committed = CommitPushResult(committed: true, pushed: false);
    try {
      cmd.success('Done.');
      final hash = await git.findCurrentCommitHash();
      if (hash == null) {
        return ReleaseProcessResultError(error: 'Cannot determine the release commit.', partialResult: committed);
      }
      if (!cmd.askQuestion('Do you want to push the changes ?')) {
        return ReleaseProcessResultSuccess(value: CommitPushResult(committed: true, pushed: false, commitHash: hash));
      }
      final branch = gitConfig.branch ?? await git.findCurrentBranch();
      if (branch == null) {
        return ReleaseProcessResultError(error: 'Cannot determine the branch to push.', partialResult: committed);
      }
      final refspec = '$hash:refs/heads/$branch';
      cmd.info('Pushing...');
      if (!await git.push(remote: gitConfig.remoteName, refspec: refspec)) {
        return ReleaseProcessResultError(
          error: 'Push failed. The release commit is still available locally. Retry with `git push ${gitConfig.remoteName} $refspec`.',
          partialResult: committed,
        );
      }
      cmd.success('Done.');
      return ReleaseProcessResultSuccess(value: CommitPushResult(committed: true, pushed: true, commitHash: hash));
    } catch (error, stackTrace) {
      return ReleaseProcessResultError(error: error, stackTrace: stackTrace, partialResult: committed);
    }
  }

  /// Reads the process configuration from the pubspec.yaml file.
  _CommitAndPushProcessConfig _readConfig(PubspecContent pubspecContent) => _CommitAndPushProcessConfig.fromYaml(readConfig(pubspecContent));
}

/// Holds the process configuration fields.
class _CommitAndPushProcessConfig {
  /// The commit message for the new version.
  /// Should be a conventional commit message.
  ///
  /// Read from the `newVersionCommitMessage` field in the `git` section
  /// of the `release` section of the pubspec.yaml file.
  /// Defaults to `chore(version): Updated version and changelog.`.
  final String newVersionCommitMessage;

  /// Creates a new [_CommitAndPushProcessConfig] instance.
  const _CommitAndPushProcessConfig({
    required this.newVersionCommitMessage,
  });

  /// Creates a [_CommitAndPushProcessConfig] from a YAML config.
  factory _CommitAndPushProcessConfig.fromYaml(Map releaseConfig) {
    Map git = releaseConfig['git'] ?? {};
    return _CommitAndPushProcessConfig(
      newVersionCommitMessage: git['newVersionCommitMessage'] ?? 'chore(version): Updated version and changelog.',
    );
  }
}

/// The result of the [CommitAndPushProcess].
class CommitPushResult with ReleaseProcessResultValue {
  /// Whether the changes were committed.
  final bool committed;

  /// Whether the changes were pushed.
  final bool pushed;

  /// The release commit used for the push and subsequent tags.
  final String? commitHash;

  /// Creates a new [CommitPushResult] instance.
  const CommitPushResult({
    required this.committed,
    required this.pushed,
    this.commitHash,
  });
}
