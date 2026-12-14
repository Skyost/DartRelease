import 'package:test/test.dart';

import '../support/scripted_cmd.dart';

void main() {
  group('Cmd.askQuestion', () {
    test('accepts yes and no answers, whatever their case', () {
      for (final String answer in ['y', 'Y', 'yes', 'YES']) {
        expect(ScriptedCmd(answers: [answer]).askQuestion('Question ?'), isTrue, reason: answer);
      }
      for (final String answer in ['n', 'N', 'no', 'NO']) {
        expect(ScriptedCmd(answers: [answer]).askQuestion('Question ?'), isFalse, reason: answer);
      }
    });

    test('uses the default answer when the input is empty', () {
      expect(ScriptedCmd(answers: ['']).askQuestion('Question ?'), isTrue);
      expect(ScriptedCmd(answers: ['']).askQuestionWithDefault('Question ?', defaultAnswer: false), isFalse);
    });

    test('asks again until the answer is understood', () {
      final cmd = ScriptedCmd(answers: ['maybe', 'n']);
      expect(cmd.askQuestion('Question ?'), isFalse);
      expect(cmd.prompts, hasLength(2));
    });

    test('answers yes without asking in non-interactive mode', () {
      final ScriptedCmd cmd = ScriptedCmd(assumeYes: true);
      expect(cmd.askQuestionWithDefault('Question ?', defaultAnswer: false), isTrue);
      expect(cmd.prompts, isEmpty);
    });

    test('answers no when stdin is closed', () {
      expect(ScriptedCmd().askQuestion('Question ?'), isFalse);
    });
  });
}
