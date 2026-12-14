import 'package:release/release.dart';
import 'package:test/test.dart';

import '../support/scripted_cmd.dart';

void main() {
  PubspecContent pubspec() => PubspecContent.fromYaml({
    'version': '1.0.0',
    'release': {
      'changelog': {
        'defaultIgnoredScopes': ['docs'],
        'defaultIgnoredTypes': ['test'],
      },
    },
  }, '');

  Future<IgnoredScopesTypesHashes> run(List<String?> answers) async {
    final result = await const AskIgnoredScopesTypesHashesProcess().run(ScriptedCmd(answers: answers), [
      pubspec(),
      ChangeLogEntry.parseGitLog('abcdef0 feat: Add something.\nabcdef1 fix: Fix something.'),
    ]);
    return (result as ReleaseProcessResultSuccess<IgnoredScopesTypesHashes>).value;
  }

  test('keeps the defaults on an empty answer, "Y" or a closed stdin', () async {
    for (final List<String?> answers in [
      ['', '', ''],
      ['y', 'Y', 'n'],
      [],
    ]) {
      final value = await run(answers);
      expect(value.scopes, ['docs'], reason: '$answers');
      expect(value.types, ['test'], reason: '$answers');
      expect(value.hashes, isEmpty, reason: '$answers');
    }
  });

  test('keeps the case of the entered scopes and types', () async {
    final value = await run(['Docs, deps ,', 'chore,ci', 'n']);
    expect(value.scopes, ['Docs', 'deps']);
    expect(value.types, ['chore', 'ci']);
  });

  test('clears the defaults with "none"', () async {
    final value = await run(['none', 'NONE', 'n']);
    expect(value.scopes, isEmpty);
    expect(value.types, isEmpty);
  });

  test('reads the hashes to ignore', () async {
    final value = await run(['', '', 'y', '#abcdef0, abcdef1,']);
    expect(value.hashes, ['abcdef0', 'abcdef1']);
  });
}
