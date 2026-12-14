import 'dart:convert';
import 'dart:io';

import 'package:dotenv/dotenv.dart';
import 'package:http/http.dart' as http;
import 'package:release/src/processes/commit_push.dart';
import 'package:release/src/processes/new_version.dart';
import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/read_pubspec.dart';
import 'package:release/src/processes/write_changelog.dart';
import 'package:release/src/utils/cmd.dart';
import 'package:release/src/utils/git.dart';
import 'package:release/src/utils/version.dart';

/// A process that asks the user to create a Github release.
class CreateGithubReleaseProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [CreateGithubReleaseProcess] instance.
  const CreateGithubReleaseProcess();

  @override
  String get id => 'create-github-release';

  @override
  Future<ReleaseProcessResult> runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) async {
    NewVersion? newVersion = findValue<NewVersion>(previousValues);
    if (newVersion == null) {
      return const ReleaseProcessResultCancelled();
    }

    String? repository = readGithubRepository(pubspecContent);
    if (repository == null) {
      return const ReleaseProcessResultCancelled();
    }

    CommitPushResult? commitPushResult = findValue<CommitPushResult>(previousValues);
    if (commitPushResult != null && !commitPushResult.pushed) {
      cmd.warning('Changes have not been pushed, skipping the Github release.');
      return const ReleaseProcessResultCancelled();
    }

    bool createRelease = cmd.askQuestion('Do you want to create a Github release ?');
    if (!createRelease) {
      return const ReleaseProcessResultCancelled();
    }

    DotEnv env = DotEnv()..load();
    String token = env.getOrElse('GITHUB_PAT', () => '');
    if (token.isEmpty) {
      return ReleaseProcessResultError(error: 'Cannot find GITHUB_PAT in .env.', stop: false);
    }

    Git git = Git(cmd: cmd);
    String? commitHash = await git.findCurrentCommitHash();
    String tagName = newVersion.version.buildTagName(prefix: readGitConfig(pubspecContent).tagPrefix);
    cmd.info('Creating a release on Github...');
    http.Response response = await http.post(
      Uri(
        scheme: 'https',
        host: 'api.github.com',
        path: 'repos/$repository/releases',
      ),
      headers: {
        HttpHeaders.acceptHeader: 'application/vnd.github+json',
        HttpHeaders.authorizationHeader: 'Bearer $token',
        'X-GitHub-Api-Version': '2022-11-28',
      },
      body: jsonEncode({
        'tag_name': tagName,
        'target_commitish': ?commitHash,
        'name': 'v${newVersion.version.buildName(includePreRelease: true)}',
        'body': findValue<MarkdownEntryContent>(previousValues)?.content ?? '',
        'prerelease': newVersion.version.isPreRelease,
      }),
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      return ReleaseProcessResultError(
        error: 'An error occurred while creating the Github release (status code : ${response.statusCode}).${_readErrorMessage(response)}',
        stop: false,
      );
    }
    cmd.success('Done.');
    Map<String, dynamic> release = jsonDecode(response.body);
    cmd.success('Github release : ${release['html_url']}.');
    cmd.info('Fetching tags...');
    bool fetchResult = await git.fetch(['--tags']);
    if (fetchResult) {
      cmd.success('Done.');
    } else {
      cmd.warning('Release published, but fetching tags failed.');
    }
    return ReleaseProcessResultSuccess(
      value: GithubReleaseCreated(
        tagName: tagName,
        fetchResult: fetchResult,
      ),
    );
  }

  /// Reads the error message returned by the Github API, if any.
  String _readErrorMessage(http.Response response) {
    try {
      Map<String, dynamic> body = jsonDecode(response.body);
      List<String> messages = [
        if (body['message'] is String) body['message'],
        if (body['errors'] is List)
          for (dynamic error in body['errors'])
            if (error is Map && error['message'] is String) error['message'] else if (error is Map && error['code'] is String) '${error['field'] ?? error['resource']} : ${error['code']}',
      ];
      return messages.isEmpty ? '' : ' ${messages.join(' ')}';
    } catch (_) {
      return '';
    }
  }
}

/// The result of the [CreateGithubReleaseProcess].
class GithubReleaseCreated with ReleaseProcessResultValue {
  /// The name of the tag created along with the release.
  final String tagName;

  /// Whether the tags were fetched.
  final bool fetchResult;

  /// Creates a new [GithubReleaseCreated] instance.
  const GithubReleaseCreated({
    required this.tagName,
    required this.fetchResult,
  });
}
