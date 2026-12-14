import 'dart:collection';
import 'dart:io';

import 'package:conventional_commit/conventional_commit.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/read_pubspec.dart';
import 'package:release/src/utils/cmd.dart';
import 'package:release/src/utils/git.dart';
import 'package:release/src/utils/version.dart';

/// A process that finds changes since the last tag.
class FindChangesProcess with ReleaseProcess {
  /// Creates a new [FindChangesProcess] instance.
  const FindChangesProcess();

  @override
  String get id => 'find-changes';

  @override
  Future<ReleaseProcessResult> run(Cmd cmd, List<ReleaseProcessResultValue> previousValues) async {
    Git git = Git(cmd: cmd);
    PubspecContent? pubspecContent = findValue<PubspecContent>(previousValues);
    String tagPrefix = GitConfig.fromYaml(pubspecContent?.releaseConfig ?? {}).tagPrefix;
    String initialTag = Version.none.buildTagName(prefix: tagPrefix);
    String? lastTag = await git.findLastTag(prefix: tagPrefix);
    if (lastTag == null && pubspecContent != null) {
      // When switching prefixes, use the existing release of this package as the baseline.
      lastTag = await git.findLastTag(currentVersion: pubspecContent.version.buildTagName());
    }
    bool isInitialRelease = lastTag == initialTag;
    if (lastTag == null) {
      bool createInitialTag = cmd.askQuestion('Cannot find any tag. Do you want to create an initial "$initialTag" tag on the first commit ?');
      if (!createInitialTag) {
        return const ReleaseProcessResultCancelled(stop: true);
      }
      isInitialRelease = true;
    }
    if (lastTag == null && readOptions(previousValues).dryRun) {
      lastTag = await git.findLastCommit(reverse: true);
      if (lastTag == null) {
        return ReleaseProcessResultError(error: 'Cannot find the first commit.');
      }
      cmd.dryRun('Would create the "$initialTag" tag on the first commit ($lastTag).');
    } else if (lastTag == null) {
      cmd.info('Creating initial tag...');
      bool initialTagCreated = await git.createInitialTag(initialTag);
      if (!initialTagCreated) {
        return ReleaseProcessResultError(error: 'Initial tag creation failed.');
      }
      lastTag = await git.findLastTag(prefix: tagPrefix);
      if (lastTag == null) {
        return ReleaseProcessResultError(error: 'Cannot find last tag.');
      }
      cmd.info('Last tag is "$lastTag".');
    } else {
      cmd.info('Last tag is "$lastTag".');
    }
    ProcessResult result = await cmd.run(
      executable: 'git',
      arguments: ['log', '$lastTag..HEAD', '--format=${ChangeLogEntry.gitLogFormat}'],
    );
    if (result.exitCode != 0) {
      return ReleaseProcessResultError(error: 'Failed to read Git changes (${result.exitCode}): ${result.stderr}');
    }
    ChangeLogEntry changeLogEntry = ChangeLogEntry.parseGitLog(result.stdout, isInitialRelease: isInitialRelease);
    if (changeLogEntry.isEmpty) {
      cmd.warning('Found no change.');
    } else {
      int changeCount = changeLogEntry.changeCount;
      int breakingChangeCount = changeLogEntry.breakingChangeCount;
      String message = 'Found $changeCount ${changeCount == 1 ? 'change' : 'changes'}. ${breakingChangeCount >= 1 ? '$breakingChangeCount breaking.' : 'No breaking change detected.'}';
      if (breakingChangeCount > 0) {
        cmd.warning(message);
      } else {
        cmd.info(message);
      }
    }
    return ReleaseProcessResultSuccess(value: changeLogEntry);
  }
}

/// A simple changelog entry, containing sub-entries.
class ChangeLogEntry with ReleaseProcessResultValue {
  /// The types, ordered.
  static const List<String> orderedTypes = [
    'feat',
    'fix',
    'chore',
    'refactor',
    'test',
    'ci',
  ];

  /// The sub-entries (ie. messages).
  final SplayTreeMap<String, List<ConventionalCommitWithHash>> _subEntries;

  /// Whether the changes are relative to the initial `0.0.0` tag.
  final bool isInitialRelease;

  /// Creates a new changelog entry instance.
  ChangeLogEntry({this.isInitialRelease = false}) : _subEntries = SplayTreeMap(_compareTypes);

  /// The separator between two commits in a git log using [gitLogFormat].
  static const String _gitLogRecordSeparator = '\x1e';

  /// The git log format, allowing to read the full commit messages (with their body and footers).
  static const String gitLogFormat = '%h %B%x1e';

  /// Parses a git log and returns a changelog entry.
  ///
  /// The git log can either use the [gitLogFormat], or the `--oneline` format.
  static ChangeLogEntry parseGitLog(String gitLog, {bool isInitialRelease = false}) {
    ChangeLogEntry result = ChangeLogEntry(isInitialRelease: isInitialRelease);
    List<String> records = gitLog.contains(_gitLogRecordSeparator) ? gitLog.split(_gitLogRecordSeparator) : gitLog.split('\n');
    for (String record in records) {
      ConventionalCommitWithHash? commit = ConventionalCommitWithHash.tryParse(record.trim());
      if (commit?.type == null || commit?.description == null) {
        continue;
      }
      result.addSubEntry(commit!);
    }
    return result;
  }

  /// Whether this entry is empty.
  bool get isEmpty => _subEntries.isEmpty;

  /// Adds a sub-entry to the list.
  void addSubEntry(ConventionalCommitWithHash commit) {
    List<ConventionalCommitWithHash>? commitsOfType = _subEntries[commit.type!];
    if (commitsOfType == null) {
      _subEntries[commit.type!] = [commit];
    } else {
      for (ConventionalCommitWithHash commitWithHash in commitsOfType) {
        if (commitWithHash.hash == commit.hash) {
          return;
        }
      }
      commitsOfType.add(commit);
      commitsOfType.sort(_compareConventionalCommits);
    }
  }

  /// Allows to compare two commit types.
  static int _compareTypes(String a, String b) {
    int aIndex = orderedTypes.indexOf(a);
    int bIndex = orderedTypes.indexOf(b);
    if (aIndex == -1 && bIndex == -1) {
      return a.compareTo(b);
    }
    if (aIndex == -1) {
      return 1;
    }
    if (bIndex == -1) {
      return -1;
    }
    return aIndex.compareTo(bIndex);
  }

  /// Compares two conventional commits based on their description.
  int _compareConventionalCommits(ConventionalCommitWithHash a, ConventionalCommitWithHash b) {
    if ((a.isBreakingChange && b.isBreakingChange) || (!a.isBreakingChange && !b.isBreakingChange)) {
      return a.description!.compareTo(b.description!);
    }
    return a.isBreakingChange ? -1 : 1;
  }

  /// Creates a new version, bumped from the current [version].
  ///
  /// * The initial release is `0.1.0`.
  /// * A breaking change bumps the major version (or the minor version, before `1.0.0`).
  /// * If [bumpMinorOnFeature] is `true`, a feature bumps the minor version (only after `1.0.0`,
  ///   as the minor version is reserved for breaking changes before).
  /// * Otherwise, the patch version is bumped.
  ///
  /// In all cases, the build number is incremented, if any.
  Version bumpVersion(Version version, {bool bumpMinorOnFeature = false}) {
    String? build = _bumpBuild(version.build);
    if (isInitialRelease) {
      return Version(0, 1, 0, build: build);
    }
    if (hasBreakingChange) {
      return version.major == 0 ? Version(0, version.minor + 1, 0, build: build) : Version(version.major + 1, 0, 0, build: build);
    }
    if (bumpMinorOnFeature && hasFeature && version.major > 0) {
      return Version(version.major, version.minor + 1, 0, build: build);
    }
    return Version(version.major, version.minor, version.patch + 1, build: build);
  }

  /// Increments the last component of the [build], if it is a number.
  static String? _bumpBuild(List<Object> build) {
    if (build.isEmpty) {
      return null;
    }
    List<Object> result = List.of(build);
    Object last = result.last;
    if (last is int) {
      result[result.length - 1] = last + 1;
    }
    return result.join('.');
  }

  /// Returns the number of breaking changes.
  int get breakingChangeCount => _subEntries.values.fold(0, (count, commits) => count + commits.where((commit) => commit.isBreakingChange).length);

  /// Whether this entry contains features.
  bool get hasFeature => _subEntries.values.any((commits) => commits.any((commit) => commit.isFeature));

  /// Returns the number of changes.
  int get changeCount => _subEntries.values.fold(0, (previousValue, element) => previousValue + element.length);

  /// Whether this entry has breaking changes.
  bool get hasBreakingChange => breakingChangeCount > 0;

  /// Filters the changelog entry.
  ChangeLogEntry filter({
    List<String> ignoredScopes = const [],
    List<String> ignoredTypes = const [],
    List<String> ignoredHashes = const [],
  }) {
    ChangeLogEntry result = ChangeLogEntry(isInitialRelease: isInitialRelease);
    for (String type in _subEntries.keys) {
      if (ignoredTypes.contains(type)) {
        continue;
      }
      for (ConventionalCommitWithHash entry in _subEntries[type]!) {
        if (ignoredHashes.any(entry.matchesHash) || entry.scopes.any(ignoredScopes.contains)) {
          continue;
        }
        result._subEntries[type] ??= [];
        result._subEntries[type]!.add(entry);
      }
    }
    return result;
  }

  /// Returns the types.
  Iterable<String> get types => _subEntries.keys;

  /// Returns the sub-entries.
  List<ConventionalCommitWithHash>? operator [](String type) => _subEntries[type]?.toList(growable: false);
}

/// Just a wrapper for a [ConventionalCommit] holding a [hash].
class ConventionalCommitWithHash {
  /// The [ConventionalCommit] instance.
  final ConventionalCommit commit;

  /// The commit hash.
  final String hash;

  /// Creates a new conventional commit
  const ConventionalCommitWithHash({
    required this.commit,
    required this.hash,
  });

  /// The minimum length of an abbreviated hash.
  static const int _minimumHashLength = 4;

  /// Tries to parse a git log line (or a git log record, containing the full commit message).
  ///
  /// Accepts abbreviated and full hashes without assuming a fixed length.
  static ConventionalCommitWithHash? tryParse(String gitLogLine) {
    final RegExpMatch? hash = RegExp(r'^([a-f0-9]+) ').firstMatch(gitLogLine);
    if (hash == null) {
      return null;
    }
    final ConventionalCommit? commit = ConventionalCommit.tryParse(gitLogLine.substring(hash.end));
    if (commit == null) {
      return null;
    }
    return ConventionalCommitWithHash(
      commit: commit,
      hash: hash.group(1)!,
    );
  }

  /// Whether this commit corresponds to the given [hash], which can be abbreviated (or longer than [this.hash]).
  bool matchesHash(String hash) {
    String lowerCaseHash = hash.toLowerCase();
    if (lowerCaseHash == this.hash) {
      return true;
    }
    return lowerCaseHash.length >= _minimumHashLength && (this.hash.startsWith(lowerCaseHash) || lowerCaseHash.startsWith(this.hash));
  }

  /// Maps to [commit.scopes].
  List<String> get scopes => commit.scopes;

  /// Maps to [commit.type].
  String? get type => commit.type;

  /// Maps to [commit.isFeature].
  bool get isFeature => commit.isFeature;

  /// Maps to [commit.isFix].
  bool get isFix => commit.isFix;

  /// Maps to [commit.isBreakingChange].
  bool get isBreakingChange => commit.isBreakingChange;

  /// Maps to [commit.breakingChangeDescription].
  String? get breakingChangeDescription => commit.breakingChangeDescription;

  /// Maps to [commit.isMergeCommit].
  bool get isMergeCommit => commit.isMergeCommit;

  /// Maps to [commit.description].
  String? get description => commit.description;

  /// Maps to [commit.header].
  String get header => commit.header;

  /// Maps to [commit.body].
  String? get body => commit.body;

  /// Maps to [commit.footers].
  List<String> get footers => commit.footers;
}
