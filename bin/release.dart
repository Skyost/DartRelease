import 'dart:io';

import 'package:args/args.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:release/release.dart';

/// This utility :
/// - Gets what has been committed since the latest version.
/// - Generates a changelog.
/// - Bumps the version.
/// - Makes a git tag.
/// - Commits and pushes the changes.
/// - Creates a Github release.
Future<void> main(List<String> args) async {
  ArgParser parser = ArgParser();
  parser.addOption(
    'processes',
    abbr: 'p',
    help: 'Comma separated list of processes to run. If not specified, all processes will be run.\nAvailable processes : ${ReleaseProcess.allProcesses.map((process) => process.id).join(', ')}.',
    valueHelp: 'ids',
  );
  parser.addFlag(
    'dry-run',
    help: 'Only displays what would be done, without modifying anything.',
    negatable: false,
  );
  parser.addFlag(
    'yes',
    abbr: 'y',
    help: 'Answers "yes" to every question and accepts the default values (non-interactive mode).',
    negatable: false,
  );
  parser.addOption(
    'version',
    help: 'The new version. If not specified, a version is proposed based on the changes.',
  );
  parser.addOption(
    'ignore-scopes',
    help: 'Comma separated list of commit scopes to ignore in the changelog. If not specified, they are asked (or read from the configuration).',
  );
  parser.addOption(
    'ignore-types',
    help: 'Comma separated list of commit types to ignore in the changelog. If not specified, they are asked (or read from the configuration).',
  );
  parser.addOption(
    'ignore-hashes',
    help: 'Comma separated list of commit hashes to ignore in the changelog.',
  );
  parser.addFlag(
    'verbose',
    abbr: 'v',
    help: 'Shows more detailed logs.',
  );
  parser.addFlag(
    'help',
    abbr: 'h',
    help: 'Prints this help message.',
    negatable: false,
  );

  Cmd cmd = const Cmd(verbose: false);
  ArgResults results;
  List<ReleaseProcess> processes;
  ReleaseOptions options;
  try {
    results = parser.parse(args);
    String? wantedProcesses = results.option('processes');
    processes = wantedProcesses == null ? ReleaseProcess.allProcesses : ReleaseProcess.parseIds(wantedProcesses);
    String? version = results.option('version');
    options = ReleaseOptions(
      dryRun: results.flag('dry-run'),
      assumeYes: results.flag('yes'),
      version: version == null ? null : _parseVersion(version),
      ignoredScopes: results.option('ignore-scopes')?.parseCommaSeparatedList(),
      ignoredTypes: results.option('ignore-types')?.parseCommaSeparatedList(),
      ignoredHashes: results.option('ignore-hashes')?.parseCommaSeparatedHashes(),
    );
  } on FormatException catch (ex) {
    _printUsageError(cmd, ex.message, parser);
    return;
  } on ArgumentError catch (ex) {
    _printUsageError(cmd, ex.message, parser);
    return;
  }

  if (results.flag('help')) {
    stdout.writeln(parser.usage);
    return;
  }

  bool verbose = results.flag('verbose');
  Release release = Release(
    verbose: verbose,
    processes: processes,
    options: options,
    onResult: (process, result) {
      if (result is ReleaseProcessResultError) {
        cmd.error('An error occurred during the execution of the "${process.id}" process.');
        cmd.error(result.error);
        if (verbose) {
          stderr.writeln(result.stackTrace);
        }
      }
    },
  );
  if (!await release.release()) {
    exitCode = 1;
  }
}

/// Prints an usage error and sets the exit code accordingly.
void _printUsageError(Cmd cmd, Object? message, ArgParser parser) {
  cmd.error(message);
  stderr.writeln(parser.usage);
  exitCode = 64;
}

/// Parses the given [version], throwing a [FormatException] with an explicit message if it is invalid.
Version _parseVersion(String version) {
  try {
    return Version.parse(version);
  } on FormatException {
    throw FormatException('Invalid version : "$version".');
  }
}
