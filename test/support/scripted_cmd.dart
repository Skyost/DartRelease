import 'dart:io';

import 'package:release/release.dart';

/// A [Cmd] that reads its answers from a predefined list and records the commands it runs.
///
/// When the answers are exhausted, [readLine] returns `null`, as if [stdin] was closed.
class ScriptedCmd extends Cmd {
  /// The remaining answers.
  final List<String?> answers;

  /// The prompts that have been displayed.
  final List<String> prompts = [];

  /// The messages that have been displayed, whatever their level.
  final List<String> messages = [];

  /// The commands that have been run.
  final List<List<String>> commands = [];

  /// Returns a result for a given command. Defaults to a successful empty result.
  final ProcessResult Function(String executable, List<String> arguments)? onRun;

  /// Creates a new [ScriptedCmd] instance.
  ScriptedCmd({
    List<String?> answers = const [],
    this.onRun,
    super.verbose = false,
    super.assumeYes = false,
  }) : answers = List.of(answers);

  @override
  void prompt(String message) => prompts.add(message);

  @override
  void info(Object? message) => messages.add('$message');

  @override
  void success(Object? message) => messages.add('$message');

  @override
  void warning(Object? message) => messages.add('$message');

  @override
  void error(Object? message) => messages.add('$message');

  @override
  String? readLine() => answers.isEmpty ? null : answers.removeAt(0);

  @override
  Future<ProcessResult> runSilent({required String executable, List<String> arguments = const []}) async {
    commands.add([executable, ...arguments]);
    return onRun?.call(executable, arguments) ?? ProcessResult(0, 0, '', '');
  }
}
