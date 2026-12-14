import 'dart:convert';
import 'dart:io';

/// A simple command line utility.
class Cmd {
  /// Whether to print verbose output.
  final bool verbose;

  /// Whether to answer "yes" to every question, without asking the user.
  final bool assumeYes;

  /// Creates a new command line utility instance.
  const Cmd({
    required this.verbose,
    this.assumeYes = false,
  });

  /// Writes a progress or informational message in cyan.
  void info(Object? message) => stdout.writeln(_colorize(message, 36, stdout));

  /// Writes a success message in green.
  void success(Object? message) => stdout.writeln(_colorize(message, 32, stdout));

  /// Writes a warning in yellow.
  void warning(Object? message) => stdout.writeln(_colorize(message, 33, stdout));

  /// Writes an error to stderr in red.
  void error(Object? message) => stderr.writeln(_colorize(message, 31, stderr));

  /// Writes what would be done, in dry run mode.
  void dryRun(Object? message) => info('[Dry run] $message');

  /// Writes a bold prompt without a trailing newline.
  void prompt(String message) => stdout.write(_colorize(message, 1, stdout));

  /// Uses ANSI styling only on supported terminals, respecting `NO_COLOR`.
  String _colorize(Object? message, int code, Stdout output) {
    if (Platform.environment.containsKey('NO_COLOR') || Platform.environment['TERM'] == 'dumb' || !output.hasTerminal || !output.supportsAnsiEscapes) {
      return '$message';
    }
    return '\x1B[${code}m$message\x1B[0m';
  }

  /// Runs a command.
  Future<ProcessResult> run({
    required String executable,
    List<String> arguments = const [],
  }) async {
    if (verbose) {
      info('> "$executable ${arguments.join(' ')}"...');
    }
    ProcessResult result = await runSilent(executable: executable, arguments: arguments);
    if (verbose) {
      if (result.stdout.toString().isNotEmpty) {
        stdout.writeln(result.stdout);
      }
      if (result.exitCode != 0) {
        // A nonzero status can be an expected answer, e.g. a missing Git tag.
        // The calling process decides whether the command failed.
        info('Exit code: ${result.exitCode}.');
        if (result.stderr.toString().isNotEmpty) {
          stderr.writeln(result.stderr);
        }
      }
    }
    return result;
  }

  /// Runs a command without logging its arguments or output, even in verbose mode.
  Future<ProcessResult> runSilent({
    required String executable,
    List<String> arguments = const [],
  }) => Process.run(
    executable,
    arguments,
    runInShell: Platform.isWindows,
    stderrEncoding: utf8,
    stdoutEncoding: utf8,
  );

  /// Reads a line from [stdin].
  String? readLine() => stdin.readLineSync(encoding: utf8)?.trim();

  /// Asks a Y/N question, defaulting to yes on an empty line.
  bool askQuestion(String question) => askQuestionWithDefault(question, defaultAnswer: true);

  /// Asks a Y/N question with an explicit default.
  ///
  /// If [assumeYes] is `true`, the answer is always "yes".
  /// Otherwise, an empty answer selects [defaultAnswer]. When [stdin] is closed (eg. in a
  /// non-interactive environment), the answer is always "no", so that nothing
  /// is done without an explicit consent.
  bool askQuestionWithDefault(String question, {required bool defaultAnswer}) {
    if (assumeYes) {
      info('$question Yes.');
      return true;
    }
    String choices = defaultAnswer ? '(Y/n)' : '(y/N)';
    while (true) {
      prompt('$question $choices ');
      String? input = readLine()?.toUpperCase();
      if (input == null) {
        stdout.writeln();
        return false;
      }
      switch (input) {
        case '':
          return defaultAnswer;
        case 'Y' || 'YES':
          return true;
        case 'N' || 'NO':
          return false;
      }
      error('I have some trouble understanding your answer.');
    }
  }
}
