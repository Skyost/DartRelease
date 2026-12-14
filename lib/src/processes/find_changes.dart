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
    if (lastTag == null) {
      bool createInitialTag = cmd.askQuestion('Cannot find any tag. Do you want to create an initial "$initialTag" tag on the first commit ?');
      if (!createInitialTag) {
        return const ReleaseProcessResultCancelled(stop: true);
      }
      cmd.info('Creating initial tag...');
      bool initialTagCreated = await git.createInitialTag(initialTag);
      if (!initialTagCreated) {
        return ReleaseProcessResultError(error: 'Initial tag creation failed.');
      }
      lastTag = await git.findLastTag(prefix: tagPrefix);
      if (lastTag == null) {
        return ReleaseProcessResultError(error: 'Cannot find last tag.');
      }
    }
    cmd.info('Last tag is "$lastTag".');
    ProcessResult result = await cmd.run(
      executable: 'git',
      arguments: ['log', '$lastTag..HEAD', '--oneline'],
    );
    if (result.exitCode != 0) {
      return ReleaseProcessResultError(error: 'Failed to read Git changes (${result.exitCode}): ${result.stderr}');
    }
    ChangeLogEntry changeLogEntry = ChangeLogEntry.parseGitLog(result.stdout, isInitialRelease: lastTag == initialTag);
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

  /// Parses a git log and returns a changelog entry.
  static ChangeLogEntry parseGitLog(String gitLog, {bool isInitialRelease = false}) {
    ChangeLogEntry result = ChangeLogEntry(isInitialRelease: isInitialRelease);
    List<String> lines = gitLog.split('\n');
    for (String line in lines) {
      ConventionalCommitWithHash? commit = ConventionalCommitWithHash.tryParse(line);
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
        if (commitWithHash.description == commit.description) {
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
    if (aIndex == -1) {
      if (bIndex == -1) {
        return a.compareTo(b);
      }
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
  Version bumpVersion(Version version) {
    int? buildNumber = int.tryParse(version.build.join());
    bool hasBreakingChange = this.hasBreakingChange;
    return Version(
      isInitialRelease ? 0 : version.major,
      isInitialRelease ? 1 : (hasBreakingChange ? (version.minor + 1) : version.minor),
      isInitialRelease || hasBreakingChange ? 0 : (version.patch + 1),
      build: buildNumber == null ? null : (buildNumber + 1).toString(),
    );
  }

  /// Returns the number of breaking changes.
  int get breakingChangeCount => _subEntries.values.where((commits) => commits.any((commit) => commit.isBreakingChange)).length;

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
        if (ignoredHashes.contains(entry.hash) || entry.scopes.firstWhere(ignoredScopes.contains, orElse: () => '').isNotEmpty) {
          continue;
        }
        result._subEntries[type] ??= [];
        result._subEntries[type]!.add(entry);
      }
      // result.subEntries[type]!.sort(_compareConventionalCommits);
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

  /// Tries to parse a git log line.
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
