import 'dart:io';

import 'package:args/args.dart';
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
  try {
    results = parser.parse(args);
    String? wantedProcesses = results.option('processes');
    processes = wantedProcesses == null ? ReleaseProcess.allProcesses : ReleaseProcess.parseIds(wantedProcesses);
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
