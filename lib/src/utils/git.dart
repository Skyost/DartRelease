import 'dart:io';

import 'package:release/src/utils/cmd.dart';

/// A simple Git utility.
class Git {
  /// The command line utility.
  final Cmd cmd;

  /// Creates a new Git instance.
  const Git({
    required this.cmd,
  });

  /// Finds the last tag of the current git repository.
  /// If [prefix] is not empty, only the tags starting with it are considered.
  Future<String?> findLastTag({String prefix = ''}) async {
    ProcessResult result = await cmd.run(
      executable: 'git',
      arguments: [
        'describe',
        '--tags',
        '--abbrev=0',
        if (prefix.isNotEmpty) '--match=$prefix*',
      ],
    );
    if (result.exitCode != 0) {
      return null;
    }
    String tag = result.stdout.toString().trim();
    return tag.isEmpty ? null : tag;
  }

  /// Creates the initial tag on the first commit.
  Future<bool> createInitialTag(String name) async {
    String? firstCommit = await findLastCommit(reverse: true);
    if (firstCommit == null) {
      return false;
    }
    ProcessResult result = await cmd.run(
      executable: 'git',
      arguments: ['tag', '-a', name, firstCommit, '-m', 'First commit.'],
    );
    return result.exitCode == 0;
  }

  /// Finds the last commit (or the first one, if [reverse] is `true`).
  Future<String?> findLastCommit({bool reverse = false}) async {
    ProcessResult result = await cmd.run(
      executable: 'git',
      arguments: ['log', '--oneline', if (reverse) '--reverse'],
    );
    List<String> lines = result.stdout.toString().split('\n');
    String? lastCommit = lines.isEmpty ? null : lines.first.split(' ').first.trim();
    return lastCommit?.isEmpty == true ? null : lastCommit;
  }

  /// Returns the full hash of the current commit.
  Future<String?> findCurrentCommitHash() async {
    ProcessResult result = await cmd.run(
      executable: 'git',
      arguments: ['rev-parse', 'HEAD'],
    );
    if (result.exitCode != 0) {
      return null;
    }
    String hash = result.stdout.toString().trim();
    return hash.isEmpty ? null : hash;
  }

  /// Commits the given files.
  Future<bool> commit({
    required List<String> files,
    String? message,
  }) async {
    List<String> filesToCommit = List.of(files);
    for (String file in files) {
      ProcessResult result = await cmd.run(
        executable: 'git',
        arguments: ['check-ignore', '--', file],
      );
      if (result.exitCode == 0) {
        filesToCommit.remove(file);
      } else if (result.exitCode != 1) {
        return false;
      }
    }
    if (filesToCommit.isEmpty) {
      return false;
    }
    // Keep an existing index intact even if the working tree check was disabled.
    final paths = ['--', ...filesToCommit];
    final staged = await cmd.run(
      executable: 'git',
      arguments: ['diff', '--cached', '--quiet', 'HEAD', ...paths],
    );
    if (staged.exitCode != 0) {
      cmd.error('Cannot commit release files with pre-existing staged changes.');
      return false;
    }
    bool committed = false;
    try {
      final added = await cmd.run(executable: 'git', arguments: ['add', ...paths]);
      if (added.exitCode != 0) {
        return false;
      }
      final result = await cmd.run(
        executable: 'git',
        arguments: [
          'commit',
          '--only',
          if (message != null) ...['-m', message],
          ...paths,
        ],
      );
      committed = result.exitCode == 0;
      return committed;
    } finally {
      if (!committed) {
        final reset = await cmd.run(executable: 'git', arguments: ['reset', '--quiet', 'HEAD', ...paths]);
        if (reset.exitCode != 0) {
          cmd.error('Cannot restore the Git index for ${filesToCommit.join(', ')}.');
        }
      }
    }
  }

  /// Pushes the given [refspec] (defaults to the current branch) to the [remote].
  Future<bool> push({
    String remote = 'origin',
    String refspec = 'HEAD',
  }) async {
    ProcessResult result = await cmd.run(
      executable: 'git',
      arguments: ['push', remote, refspec],
    );
    return result.exitCode == 0;
  }

  /// Creates an annotated tag named [name].
  Future<bool> tag(String name, {String? message, String? target}) async {
    ProcessResult result = await cmd.run(
      executable: 'git',
      arguments: ['tag', '-a', name, ?target, '-m', message ?? name],
    );
    return result.exitCode == 0;
  }

  /// Returns the files having uncommitted changes (untracked files excluded).
  /// Returns `null` if the status cannot be read.
  Future<List<String>?> listUncommittedChanges() async {
    ProcessResult result = await cmd.run(
      executable: 'git',
      arguments: ['status', '--porcelain', '--untracked-files=no'],
    );
    if (result.exitCode != 0) {
      return null;
    }
    return [
      for (String line in result.stdout.toString().split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];
  }

  /// Returns the name of the current branch, or `null` if it cannot be determined (eg. detached HEAD).
  Future<String?> findCurrentBranch() async {
    ProcessResult result = await cmd.run(
      executable: 'git',
      arguments: ['rev-parse', '--abbrev-ref', 'HEAD'],
    );
    String branch = result.stdout.toString().trim();
    return result.exitCode != 0 || branch.isEmpty || branch == 'HEAD' ? null : branch;
  }

  /// Counts the commits that are in [ref], but not in the current branch.
  /// Returns `null` if [ref] does not exist.
  Future<int?> countMissingCommits(String ref) async {
    ProcessResult result = await cmd.run(
      executable: 'git',
      arguments: ['rev-list', '--count', 'HEAD..$ref'],
    );
    return result.exitCode == 0 ? int.tryParse(result.stdout.toString().trim()) : null;
  }

  /// Fetches using the given [arguments].
  Future<bool> fetch(List<String> arguments) async {
    ProcessResult result = await cmd.run(
      executable: 'git',
      arguments: ['fetch', ...arguments],
    );
    return result.exitCode == 0;
  }
}

/// Holds the Git configuration fields, shared by several processes.
class GitConfig {
  /// The name of the Git remote.
  ///
  /// Read from the `remoteName` field in the `git` section of the `release` section
  /// of the pubspec.yaml file.
  /// Defaults to `origin`.
  final String remoteName;

  /// The branch to push. If `null`, the current branch is pushed.
  ///
  /// Read from the `branch` field in the `git` section of the `release` section
  /// of the pubspec.yaml file (or from the deprecated `remote` field).
  /// Defaults to `null`.
  final String? branch;

  /// The prefix of the version tags (eg. `v`).
  ///
  /// Read from the `tagPrefix` field in the `git` section of the `release` section
  /// of the pubspec.yaml file.
  /// Defaults to an empty string.
  final String tagPrefix;

  /// Creates a new [GitConfig] instance.
  const GitConfig({
    this.remoteName = 'origin',
    this.branch,
    this.tagPrefix = '',
  });

  /// Creates a [GitConfig] from a YAML config.
  factory GitConfig.fromYaml(Map releaseConfig) {
    Map git = releaseConfig['git'] ?? {};
    return GitConfig(
      remoteName: git['remoteName'] ?? 'origin',
      branch: git['branch'] ?? git['remote'],
      tagPrefix: git['tagPrefix'] ?? '',
    );
  }

  /// The refspec to push.
  String get pushRefspec => branch ?? 'HEAD';
}
