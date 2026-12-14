import 'dart:io';

import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/read_pubspec.dart';
import 'package:release/src/utils/cmd.dart';
import 'package:release/src/utils/git.dart';

/// A process that checks that everything is ready for a release, before modifying anything.
class CheckRepositoryProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [CheckRepositoryProcess] instance.
  const CheckRepositoryProcess();

  @override
  String get id => 'check-repository';

  @override
  Future<ReleaseProcessResult> runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) async {
    _CheckRepositoryProcessConfig config = _readConfig(pubspecContent);
    if (!config.cleanWorkingTree && !config.branch && !config.upToDate) {
      return const ReleaseProcessResultCancelled();
    }

    cmd.info('Checking that everything is ready for a release...');
    Git git = Git(cmd: cmd);
    GitConfig gitConfig = readGitConfig(pubspecContent);
    List<String> errors = [];

    if (config.cleanWorkingTree) {
      List<String>? uncommittedChanges = await git.listUncommittedChanges();
      if (uncommittedChanges == null) {
        errors.add('Cannot read the status of the Git repository.');
      } else if (uncommittedChanges.isNotEmpty) {
        errors.add('The working tree has uncommitted changes (${uncommittedChanges.join(', ')}). Please commit or stash them first.');
      }
    }

    String? currentBranch = await git.findCurrentBranch();
    if (config.branch && gitConfig.branch != null && currentBranch != gitConfig.branch) {
      errors.add('The current branch is "${currentBranch ?? 'unknown'}", but releases should be made from "${gitConfig.branch}".');
    }

    if (config.upToDate) {
      String? branch = gitConfig.branch ?? currentBranch;
      if (branch == null) {
        cmd.warning('Cannot determine the current branch, skipping the up to date check.');
      } else if (readOptions(previousValues).dryRun) {
        cmd.dryRun('Would fetch "$branch" from "${gitConfig.remoteName}" and check for missing commits.');
      } else if (!await git.fetch([gitConfig.remoteName, branch])) {
        cmd.warning('Cannot fetch "$branch" from "${gitConfig.remoteName}", skipping the up to date check.');
      } else {
        int? missingCommits = await git.countMissingCommits('${gitConfig.remoteName}/$branch');
        if (missingCommits != null && missingCommits > 0) {
          errors.add('The current branch is $missingCommits ${missingCommits == 1 ? 'commit' : 'commits'} behind "${gitConfig.remoteName}/$branch". Please pull the changes first.');
        }
      }
    }

    if (errors.isNotEmpty) {
      return ReleaseProcessResultError(
        error: '${errors.join('\n')}\nThese checks can be disabled in the `checks` section of the `release` section of the pubspec.yaml file.',
      );
    }
    cmd.success('Done.');
    return const ReleaseProcessResultSuccess(
      value: RepositoryChecked(),
    );
  }

  /// Reads the process configuration from the pubspec.yaml file.
  _CheckRepositoryProcessConfig _readConfig(PubspecContent pubspecContent) => _CheckRepositoryProcessConfig.fromYaml(readConfig(pubspecContent));
}

/// Holds the process configuration fields.
///
/// All checks can be disabled at once by setting the `checks` field of the `release` section
/// of the pubspec.yaml file to `false`.
class _CheckRepositoryProcessConfig {
  /// Whether to check that the working tree has no uncommitted changes.
  ///
  /// Read from the `cleanWorkingTree` field in the `checks` section of the `release` section
  /// of the pubspec.yaml file.
  /// Defaults to `true`.
  final bool cleanWorkingTree;

  /// Whether to check that the current branch is the configured one (see [GitConfig.branch]).
  /// Has no effect if no branch is configured.
  ///
  /// Read from the `branch` field in the `checks` section of the `release` section
  /// of the pubspec.yaml file.
  /// Defaults to `true`.
  final bool branch;

  /// Whether to check that the current branch is up to date with the remote one.
  ///
  /// Read from the `upToDate` field in the `checks` section of the `release` section
  /// of the pubspec.yaml file.
  /// Defaults to `true`.
  final bool upToDate;

  /// Whether to run `dart pub publish --dry-run` (only if the package is publishable).
  ///
  /// Read from the `pubPublishDryRun` field in the `checks` section of the `release` section
  /// of the pubspec.yaml file.
  /// Defaults to `true`.
  final bool pubPublishDryRun;

  /// Creates a new [_CheckRepositoryProcessConfig] instance.
  const _CheckRepositoryProcessConfig({
    this.cleanWorkingTree = true,
    this.branch = true,
    this.upToDate = true,
    this.pubPublishDryRun = true,
  });

  /// Creates a [_CheckRepositoryProcessConfig] from a YAML config.
  factory _CheckRepositoryProcessConfig.fromYaml(Map releaseConfig) {
    dynamic checks = releaseConfig['checks'];
    if (checks == false) {
      return const _CheckRepositoryProcessConfig(
        cleanWorkingTree: false,
        branch: false,
        upToDate: false,
        pubPublishDryRun: false,
      );
    }
    if (checks is! Map) {
      return const _CheckRepositoryProcessConfig();
    }
    return _CheckRepositoryProcessConfig(
      cleanWorkingTree: checks['cleanWorkingTree'] ?? true,
      branch: checks['branch'] ?? true,
      upToDate: checks['upToDate'] ?? true,
      pubPublishDryRun: checks['pubPublishDryRun'] ?? true,
    );
  }
}

/// The result of the [CheckRepositoryProcess].
class RepositoryChecked with ReleaseProcessResultValue {
  /// Creates a new [RepositoryChecked] instance.
  const RepositoryChecked();
}

/// Checks the prepared package after the local edits and before the Git commit.
class CheckPackageProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [CheckPackageProcess] instance.
  const CheckPackageProcess();

  @override
  String get id => 'check-package';

  @override
  Future<ReleaseProcessResult> runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) async {
    _CheckRepositoryProcessConfig config = _CheckRepositoryProcessConfig.fromYaml(readConfig(pubspecContent));
    if (!config.pubPublishDryRun || pubspecContent.publishTo == 'none') {
      return const ReleaseProcessResultCancelled();
    }
    // Pub resolves dependencies even during a dry run and may rewrite pubspec.lock.
    if (readOptions(previousValues).dryRun) {
      cmd.dryRun('Would validate the prepared package with `dart pub publish --dry-run --ignore-warnings`.');
      return const ReleaseProcessResultCancelled();
    }
    cmd.info('Checking the prepared package...');
    ProcessResult result = await cmd.run(
      executable: 'dart',
      arguments: ['pub', 'publish', '--dry-run', '--ignore-warnings'],
    );
    String output = _readOutput(result);
    if (result.exitCode != 0) {
      return ReleaseProcessResultError(error: '`dart pub publish --dry-run` failed (${result.exitCode}).\n$output');
    }
    if (output.startsWith('Package validation found') && !_onlyReportsReleaseFiles(output, previousValues)) {
      cmd.warning(output);
    }
    cmd.success('Done.');
    return const ReleaseProcessResultSuccess(value: PackageChecked());
  }

  /// Reads the output of `dart pub publish --dry-run`, keeping only the validation part (if any).
  String _readOutput(ProcessResult result) {
    String output = [result.stdout.toString().trim(), result.stderr.toString().trim()].where((output) => output.isNotEmpty).join('\n');
    int validationIndex = output.indexOf('Package validation found');
    return validationIndex == -1 ? output : output.substring(validationIndex);
  }

  /// Whether the only issue reported by pub is about checked-in files that have been modified by the previous processes.
  /// These files are expected to be modified at this point, as they are only committed later.
  /// If the output cannot be parsed, returns `false` so that it is still reported.
  bool _onlyReportsReleaseFiles(String output, List<ReleaseProcessResultValue> previousValues) {
    Set<String> releaseFiles = {
      for (ReleaseProcessModifiedFiles value in previousValues.whereType<ReleaseProcessModifiedFiles>())
        for (String file in value.modifiedFiles) _normalizePath(file),
    };
    List<String> lines = output.split('\n');
    List<int> issues = [
      for (int i = 0; i < lines.length; i++)
        if (lines[i].startsWith('* ')) i,
    ];
    if (issues.length != 1 || !lines[issues.single].contains('modified in git')) {
      return false;
    }
    int filesIndex = lines.indexWhere((String line) => line.trim() == 'Modified files:', issues.single);
    if (filesIndex == -1) {
      return false;
    }
    List<String> modifiedFiles = lines
        .skip(filesIndex + 1)
        .skipWhile((String line) => line.trim().isEmpty)
        .takeWhile((String line) => line.trim().isNotEmpty)
        .map((String line) => _normalizePath(line.trim()))
        .toList();
    return modifiedFiles.isNotEmpty && modifiedFiles.every(releaseFiles.contains);
  }

  /// Normalizes the given relative [path], so that it can be compared with the paths listed by pub.
  String _normalizePath(String path) {
    String normalized = path.replaceAll('\\', '/');
    while (normalized.startsWith('./')) {
      normalized = normalized.substring(2);
    }
    return normalized;
  }
}

/// The prepared package passed pub's publish validation.
class PackageChecked with ReleaseProcessResultValue {
  const PackageChecked();
}
