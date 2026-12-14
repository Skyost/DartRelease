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
    if (commitPushResult == null || !commitPushResult.committed || !commitPushResult.pushed) {
      cmd.warning('Changes have not been pushed, skipping the Github release.');
      return const ReleaseProcessResultCancelled();
    }

    bool createRelease = cmd.askQuestion('Do you want to create a Github release ?');
    if (!createRelease) {
      return const ReleaseProcessResultCancelled();
    }

    String tagName = newVersion.version.buildTagName(prefix: readGitConfig(pubspecContent).tagPrefix);
    if (readOptions(previousValues).dryRun) {
      cmd.dryRun('Would create the "$tagName" Github ${newVersion.version.isPreRelease ? 'pre-release' : 'release'} on "$repository".');
      return ReleaseProcessResultSuccess(
        value: GithubReleaseCreated(
          tagName: tagName,
          fetchResult: false,
        ),
      );
    }
    String? commitHash = commitPushResult.commitHash;
    if (commitHash == null || commitHash.isEmpty) {
      return ReleaseProcessResultError(error: 'Cannot determine which release commit was pushed.');
    }
    String? token = await _readGithubToken(cmd);
    if (token == null) {
      return ReleaseProcessResultError(
        error: 'Cannot find any Github token. Please put a GITHUB_PAT in your .env file, set the GITHUB_PAT (or GITHUB_TOKEN) environment variable, or log in using the Github CLI.',
        stop: false,
      );
    }

    Git git = Git(cmd: cmd);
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
        'target_commitish': commitHash,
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
    bool fetchResult = await git.fetch(['--tags', readGitConfig(pubspecContent).remoteName]);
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

  /// Reads the Github token, from the following sources (by order of priority) :
  /// - The `GITHUB_PAT` or `GITHUB_TOKEN` variables of the `.env` file.
  /// - The `GITHUB_PAT` or `GITHUB_TOKEN` environment variables.
  /// - The Github CLI (`gh auth token`).
  Future<String?> _readGithubToken(Cmd cmd) async {
    DotEnv env = DotEnv(includePlatformEnvironment: true, quiet: true)..load();
    for (String variable in ['GITHUB_PAT', 'GITHUB_TOKEN']) {
      String? token = env[variable]?.trim();
      if (token != null && token.isNotEmpty) {
        return token;
      }
    }
    try {
      ProcessResult result = await cmd.runSilent(
        executable: 'gh',
        arguments: ['auth', 'token'],
      );
      String token = result.stdout.toString().trim();
      return result.exitCode == 0 && token.isNotEmpty ? token : null;
    } on ProcessException {
      return null;
    }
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
  /// The name of the tag created along with the release, if supplied.
  final String tagName;

  /// Whether the tags were fetched.
  final bool fetchResult;

  /// Creates a new [GithubReleaseCreated] instance.
  const GithubReleaseCreated({
    this.tagName = '',
    required this.fetchResult,
  });
}
