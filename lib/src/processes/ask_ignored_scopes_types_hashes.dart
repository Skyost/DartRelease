import 'package:release/src/processes/processes.dart';
import 'package:release/src/utils/cmd.dart';

/// A process that asks the user to enter a comma separated list of scopes, types and hashes to ignore.
class AskIgnoredScopesTypesHashesProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [AskIgnoredScopesTypesHashesProcess] instance.
  const AskIgnoredScopesTypesHashesProcess();

  @override
  String get id => 'ask-ignored-scopes-types-hashes';

  @override
  ReleaseProcessResult runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) {
    _AskIgnoredScopesAndTypesProcessConfig config = _readConfig(pubspecContent);
    List<String> scopes = _askList(cmd, 'scopes', config.defaultIgnoredScopes);
    List<String> types = _askList(cmd, 'types', config.defaultIgnoredTypes);

    List<String> hashes = [];
    bool hideCommits = cmd.askQuestion('Do you want to ignore some other specific commits ?');
    if (hideCommits) {
      ChangeLogEntry? changeLogEntry = findValue<ChangeLogEntry>(previousValues)?.filter(
        ignoredScopes: scopes,
        ignoredTypes: types,
      );
      if (changeLogEntry != null) {
        cmd.info('Here are the commits :');
        for (String type in changeLogEntry.types) {
          for (ConventionalCommitWithHash commit in changeLogEntry[type]!) {
            String message = '#${commit.hash} ${commit.isBreakingChange ? 'BREAKING ' : ''}${type.toUpperCase()} ${commit.description}';
            if (commit.isBreakingChange) {
              cmd.warning(message);
            } else {
              cmd.info(message);
            }
          }
        }
      }
      cmd.info('Please enter a comma separated list of hashes to hide.');
      String? input = cmd.readLine();
      if (input != null) {
        hashes = parseCommaSeparatedHashes(input);
        if (hashes.isNotEmpty) {
          cmd.info('${hashes.length} ${hashes.length > 1 ? 'commits' : 'commit'} will be hidden.');
        }
      }
    }

    return ReleaseProcessResultSuccess(
      value: IgnoredScopesTypesHashes(
        scopes: scopes,
        types: types,
        hashes: hashes,
      ),
    );
  }

  /// Asks the user for a comma separated list of [what] to ignore.
  ///
  /// An empty answer (or "Y") keeps the [defaultValue], "none" clears it.
  /// Otherwise, the answer replaces the [defaultValue], keeping its case.
  List<String> _askList(Cmd cmd, String what, List<String> defaultValue) {
    cmd.prompt('Enter a comma separated list of $what to ignore (default is "${defaultValue.join(', ')}"), "none" to ignore nothing or "Y" to continue. ');
    String? input = cmd.readLine();
    if (input == null || input.isEmpty || input.toUpperCase() == 'Y') {
      return defaultValue;
    }
    if (input.toLowerCase() == 'none') {
      return [];
    }
    return parseCommaSeparatedList(input);
  }

  /// Reads the process configuration from the pubspec.yaml file.
  _AskIgnoredScopesAndTypesProcessConfig _readConfig(PubspecContent pubspecContent) => _AskIgnoredScopesAndTypesProcessConfig.fromYaml(readConfig(pubspecContent));
}

/// Parses a comma separated list, trimming and removing empty values.
List<String> parseCommaSeparatedList(String input) => [
  for (String value in input.split(','))
    if (value.trim().isNotEmpty) value.trim(),
];

/// Parses a comma separated list of commit hashes, removing the optional leading `#`.
List<String> parseCommaSeparatedHashes(String input) => [
  for (String hash in parseCommaSeparatedList(input)) hash.startsWith('#') ? hash.substring(1) : hash,
];

/// Holds the process configuration fields.
class _AskIgnoredScopesAndTypesProcessConfig {
  /// The default ignored scopes.
  /// These scopes will be ignored when generating the changelog.
  ///
  /// Read from the `defaultIgnoredScopes` field in the `changelog` section
  /// of the `release` section of the pubspec.yaml file.
  /// Defaults to `['docs', 'version', 'deps']`.
  final List<String> defaultIgnoredScopes;

  /// The default ignored types.
  /// These types will be ignored when generating the changelog.
  ///
  /// Read from the `defaultIgnoredTypes` field in the `changelog` section
  /// of the `release` section of the pubspec.yaml file.
  /// Defaults to `['test']`.
  final List<String> defaultIgnoredTypes;

  /// Creates a new [_AskIgnoredScopesAndTypesProcessConfig] instance.
  const _AskIgnoredScopesAndTypesProcessConfig({
    required this.defaultIgnoredScopes,
    required this.defaultIgnoredTypes,
  });

  /// Creates a [_AskIgnoredScopesAndTypesProcessConfig] from a YAML config.
  factory _AskIgnoredScopesAndTypesProcessConfig.fromYaml(Map releaseConfig) {
    Map changelog = releaseConfig['changelog'] ?? {};
    return _AskIgnoredScopesAndTypesProcessConfig(
      defaultIgnoredScopes: changelog['defaultIgnoredScopes']?.cast<String>() ?? ['docs', 'version', 'deps'],
      defaultIgnoredTypes: changelog['defaultIgnoredTypes']?.cast<String>() ?? ['test'],
    );
  }
}

/// The result of the [AskIgnoredScopesTypesHashesProcess].
class IgnoredScopesTypesHashes with ReleaseProcessResultValue {
  /// The scopes to ignore.
  final List<String> scopes;

  /// The types to ignore.
  final List<String> types;

  /// The hashes to ignore.
  final List<String> hashes;

  /// Creates a new [IgnoredScopesTypesHashes] instance.
  const IgnoredScopesTypesHashes({
    required this.scopes,
    required this.types,
    required this.hashes,
  });
}
