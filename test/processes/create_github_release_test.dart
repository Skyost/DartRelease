import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:release/release.dart';
import 'package:test/test.dart';

import '../support/scripted_cmd.dart';
import '../support/recording_stdout.dart';

void main() {
  test('skips the Github release when no repository is configured', () async {
    ReleaseProcessResult result = await const CreateGithubReleaseProcess().run(
      const _FailingQuestionCmd(),
      [
        PubspecContent.fromYaml({'version': '1.0.0'}, ''),
        NewVersion(version: Version.parse('1.2.3')),
      ],
    );

    expect(result, isA<ReleaseProcessResultCancelled>());
  });

  test('skips the Github release after declining the commit', () async {
    final result = await const CreateGithubReleaseProcess().run(const _FailingQuestionCmd(), [
      _pubspecContent(),
      NewVersion(version: Version.parse('1.2.3')),
    ]);
    expect(result, isA<ReleaseProcessResultCancelled>());
  });

  test('skips the Github release when the changes have not been pushed', () async {
    ReleaseProcessResult result = await const CreateGithubReleaseProcess().run(
      const _FailingQuestionCmd(),
      [
        _pubspecContent(),
        NewVersion(version: Version.parse('1.2.3')),
        const CommitPushResult(committed: true, pushed: false),
      ],
    );

    expect(result, isA<ReleaseProcessResultCancelled>());
  });

  for (final int status in [201, 404]) {
    test('only displays a Github release link after successful publication (HTTP $status)', () async {
      const String url = 'https://github.com/Skyost/DartRelease/releases/tag/1.2.3';
      final _GithubReleaseRun run = await _runGithubRelease(
        status: status,
        responseBody: {'html_url': url},
        previousValues: [
          _pubspecContent(),
          NewVersion(version: Version.parse('1.2.3')),
          const MarkdownEntryContent(content: '**Initial release**.\n'),
        ],
      );

      expect(run.request['body'], '**Initial release**.\n');
      if (status == 201) {
        expect(run.result, isA<ReleaseProcessResultSuccess<GithubReleaseCreated>>());
        expect(run.cmd.messages, contains('Github release : $url.'));
        expect(run.cmd.commands, contains(equals(['git', 'fetch', '--tags', 'origin'])));
      } else {
        expect(run.result, isA<ReleaseProcessResultError>());
        expect(run.cmd.messages.join('\n'), isNot(contains(url)));
        expect(run.cmd.commands, isNot(contains(equals(['git', 'fetch', '--tags', 'origin']))));
      }
    });
  }

  test('targets the pushed commit and uses the same tag name as the other processes', () async {
    final _GithubReleaseRun run = await _runGithubRelease(
      previousValues: [
        _pubspecContent(tagPrefix: 'v'),
        NewVersion(version: Version.parse('1.2.3+4')),
      ],
    );

    expect(run.request['tag_name'], 'v1.2.3');
    expect(run.request['name'], 'v1.2.3');
    expect(run.request['target_commitish'], _commitHash);
    expect(run.request['prerelease'], isFalse);
    expect((run.result as ReleaseProcessResultSuccess<GithubReleaseCreated>).value.tagName, 'v1.2.3');
  });

  test('marks pre-releases as such and keeps them in the tag name', () async {
    final _GithubReleaseRun run = await _runGithubRelease(
      previousValues: [
        _pubspecContent(),
        NewVersion(version: Version.parse('2.0.0-beta.1+5')),
      ],
    );

    expect(run.request['tag_name'], '2.0.0-beta.1');
    expect(run.request['name'], 'v2.0.0-beta.1');
    expect(run.request['prerelease'], isTrue);
  });

  test('reads the Github token from the .env file first', () async {
    final _GithubReleaseRun run = await _runGithubRelease(
      env: 'GITHUB_TOKEN=test-token\n',
      previousValues: [
        _pubspecContent(),
        NewVersion(version: Version.parse('1.2.3')),
      ],
    );

    expect(run.result, isA<ReleaseProcessResultSuccess>());
    expect(run.cmd.commands, isNot(contains(equals(['gh', 'auth', 'token']))));
  });

  test(
    'falls back to the Github CLI token',
    () async {
      final output = RecordingStdout();
      final _GithubReleaseRun run = await IOOverrides.runZoned(
        () => _runGithubRelease(
          env: null,
          verbose: true,
          previousValues: [
            _pubspecContent(),
            NewVersion(version: Version.parse('1.2.3')),
          ],
        ),
        stdout: () => output,
        stderr: () => output,
      );

      expect(run.result, isA<ReleaseProcessResultSuccess>());
      expect(run.cmd.commands.first, ['gh', 'auth', 'token']);
      expect(output.output.toString(), isNot(contains('test-token')));
      expect(run.cmd.messages.join('\n'), isNot(contains('test-token')));
    },
    skip: Platform.environment.containsKey('GITHUB_PAT') || Platform.environment.containsKey('GITHUB_TOKEN') ? 'A Github token is defined in the environment.' : false,
  );

  test('reports the Github error message without stopping the release', () async {
    final _GithubReleaseRun run = await _runGithubRelease(
      status: 422,
      responseBody: {
        'message': 'Validation Failed',
        'errors': [
          {'resource': 'Release', 'code': 'already_exists', 'field': 'tag_name'},
        ],
      },
      previousValues: [
        _pubspecContent(),
        NewVersion(version: Version.parse('1.2.3')),
      ],
    );

    final ReleaseProcessResultError error = run.result as ReleaseProcessResultError;
    expect(error.stop, isFalse);
    expect(error.error.toString(), allOf(contains('422'), contains('Validation Failed'), contains('tag_name : already_exists')));
  });
}

/// A fake commit hash.
const String _commitHash = '0123456789abcdef0123456789abcdef01234567';

/// Runs the [CreateGithubReleaseProcess] against a mocked Github API.
Future<_GithubReleaseRun> _runGithubRelease({
  int status = 201,
  bool verbose = false,
  Map<String, dynamic> responseBody = const {'html_url': 'https://github.com/Skyost/DartRelease/releases/tag/1.2.3'},
  String? env = 'GITHUB_PAT=test-token\n',
  required List<ReleaseProcessResultValue> previousValues,
}) async {
  final Directory directory = Directory.systemTemp.createTempSync('release_github_test_');
  addTearDown(() => directory.deleteSync(recursive: true));
  final File envFile = File('${directory.path}/.env');
  if (env != null) {
    envFile.writeAsStringSync(env);
  }
  final ScriptedCmd cmd = ScriptedCmd(
    verbose: verbose,
    answers: ['y'],
    onRun: (executable, arguments) => ProcessResult(
      0,
      0,
      switch (arguments.first) {
        'auth' => 'test-token\n',
        _ => '',
      },
      '',
    ),
  );
  Map<String, dynamic> request = {};
  final ReleaseProcessResult result = await IOOverrides.runZoned(
    () => http.runWithClient(
      () async => const CreateGithubReleaseProcess().run(cmd, [
        ...previousValues,
        const CommitPushResult(committed: true, pushed: true, commitHash: _commitHash),
      ]),
      () => MockClient((httpRequest) async {
        expect(httpRequest.method, 'POST');
        expect(httpRequest.url.toString(), 'https://api.github.com/repos/Skyost/DartRelease/releases');
        expect(httpRequest.headers['Authorization'], 'Bearer test-token');
        request = jsonDecode(httpRequest.body);
        return http.Response(jsonEncode(responseBody), status);
      }),
    ),
    createFile: (path) {
      expect(path, '.env');
      return envFile;
    },
  );
  return _GithubReleaseRun(result: result, request: request, cmd: cmd);
}

/// The result of [_runGithubRelease].
class _GithubReleaseRun {
  /// The process result.
  final ReleaseProcessResult result;

  /// The JSON body sent to the Github API.
  final Map<String, dynamic> request;

  /// The command used to run the process.
  final ScriptedCmd cmd;

  /// Creates a new [_GithubReleaseRun] instance.
  const _GithubReleaseRun({
    required this.result,
    required this.request,
    required this.cmd,
  });
}

/// Creates a pubspec content pointing to the DartRelease repository.
PubspecContent _pubspecContent({String? tagPrefix}) => PubspecContent.fromYaml(
  {
    'version': '1.0.0',
    'repository': 'https://github.com/Skyost/DartRelease',
    if (tagPrefix != null)
      'release': {
        'git': {'tagPrefix': tagPrefix},
      },
  },
  '',
);

/// A [Cmd] that fails if a question is asked.
class _FailingQuestionCmd extends Cmd {
  const _FailingQuestionCmd() : super(verbose: false);

  @override
  bool askQuestion(String question, {bool defaultAnswer = true}) => throw StateError('Unexpected question: $question');
}
