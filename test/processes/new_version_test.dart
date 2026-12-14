import 'package:pub_semver/pub_semver.dart';
import 'package:release/release.dart';
import 'package:test/test.dart';

import '../support/scripted_cmd.dart';

void main() {
  Future<ReleaseProcessResult> run(List<String?> answers) async => const NewVersionProcess().run(ScriptedCmd(answers: answers), [
    PubspecContent.fromYaml({'version': '1.0.0'}, ''),
    ChangeLogEntry.parseGitLog('abcdef0 fix: Fix something.'),
  ]);

  Version? version(ReleaseProcessResult result) => result is ReleaseProcessResultSuccess<NewVersion> ? result.value.version : null;

  test('accepts the proposed version with "Y" or an empty answer', () async {
    expect(version(await run(['y'])), Version.parse('1.0.1'));
    expect(version(await run(['Y'])), Version.parse('1.0.1'));
    expect(version(await run([''])), Version.parse('1.0.1'));
  });

  test('keeps the case of a custom version', () async {
    expect(version(await run(['2.0.0-beta.1'])).toString(), '2.0.0-beta.1');
  });

  test('asks again when the version is invalid', () async {
    expect(version(await run(['not a version', '1.1.0'])), Version.parse('1.1.0'));
  });

  test('uses the version given in the options, without asking', () async {
    final ReleaseProcessResult result = await const NewVersionProcess().run(ScriptedCmd(), [
      ReleaseOptions(version: Version.parse('3.0.0')),
      PubspecContent.fromYaml({'version': '1.0.0'}, ''),
      ChangeLogEntry.parseGitLog('abcdef0 fix: Fix something.'),
    ]);
    expect(version(result), Version.parse('3.0.0'));
  });

  test('accepts the proposed version without asking in non-interactive mode', () async {
    final ScriptedCmd cmd = ScriptedCmd();
    final ReleaseProcessResult result = await const NewVersionProcess().run(cmd, [
      const ReleaseOptions(assumeYes: true),
      PubspecContent.fromYaml({'version': '1.0.0'}, ''),
      ChangeLogEntry.parseGitLog('abcdef0 fix: Fix something.'),
    ]);
    expect(version(result), Version.parse('1.0.1'));
    expect(cmd.prompts, isEmpty);
  });

  test('stops the release on "N" or a closed stdin', () async {
    for (final List<String?> answers in [
      ['n'],
      ['N'],
      [],
    ]) {
      final result = await run(answers);
      expect(result, isA<ReleaseProcessResultCancelled>(), reason: '$answers');
      expect((result as ReleaseProcessResultCancelled).stop, isTrue);
    }
  });
}
