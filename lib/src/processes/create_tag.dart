import 'package:pub_semver/pub_semver.dart';
import 'package:release/src/processes/commit_push.dart';
import 'package:release/src/processes/create_github_release.dart';
import 'package:release/src/processes/new_version.dart';
import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/read_pubspec.dart';
import 'package:release/src/utils/cmd.dart';
import 'package:release/src/utils/git.dart';
import 'package:release/src/utils/version.dart';

/// A process that asks the user to create a tag, if no Github release has been created.
class CreateTagProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [CreateTagProcess] instance.
  const CreateTagProcess();

  @override
  String get id => 'create-tag';

  @override
  Future<ReleaseProcessResult> runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) async {
    NewVersion? newVersion = findValue<NewVersion>(previousValues);
    CommitPushResult? commitPushResult = findValue<CommitPushResult>(previousValues);
    if (newVersion == null || commitPushResult?.committed != true || findValue<GithubReleaseCreated>(previousValues) != null) {
      return const ReleaseProcessResultCancelled();
    }
    GitConfig gitConfig = readGitConfig(pubspecContent);
    String tagName = newVersion.version.buildTagName(prefix: gitConfig.tagPrefix);
    bool createTag = cmd.askQuestion('Do you want to create the "$tagName" tag ?');
    if (!createTag) {
      return const ReleaseProcessResultCancelled();
    }
    if (readOptions(previousValues).dryRun) {
      cmd.dryRun('Would create the "$tagName" tag.');
      bool push = commitPushResult!.pushed && cmd.askQuestion('Do you want to push the tag ?');
      if (push) {
        cmd.dryRun('Would push the "$tagName" tag to "${gitConfig.remoteName}".');
      }
      return ReleaseProcessResultSuccess(
        value: TagCreated(
          version: newVersion.version,
          name: tagName,
          pushed: push,
        ),
      );
    }
    cmd.info('Creating a tag...');
    Git git = Git(cmd: cmd);
    bool tagResult = await git.tag(tagName, target: commitPushResult!.commitHash, message: 'v${newVersion.version.buildName(includePreRelease: true)}');
    if (!tagResult) {
      return ReleaseProcessResultError(error: 'Tag creation failed.');
    }
    cmd.success('Done.');
    TagCreated localTag = TagCreated(version: newVersion.version, name: tagName);
    if (!commitPushResult.pushed) {
      cmd.info('Don\'t forget to push the tag along with your changes (eg. `git push --follow-tags`).');
      return ReleaseProcessResultSuccess(value: localTag);
    }
    String ref = 'refs/tags/$tagName';
    try {
      if (!cmd.askQuestion('Do you want to push the tag ?')) {
        return ReleaseProcessResultSuccess(value: localTag);
      }
      cmd.info('Pushing the tag...');
      if (!await git.push(remote: gitConfig.remoteName, refspec: ref)) {
        return ReleaseProcessResultError(
          error: 'Tag push failed. Retry with `git push ${gitConfig.remoteName} $ref`.',
          partialResult: localTag,
        );
      }
    } catch (error, stackTrace) {
      return ReleaseProcessResultError(error: error, stackTrace: stackTrace, partialResult: localTag);
    }
    cmd.success('Done.');
    return ReleaseProcessResultSuccess(
      value: TagCreated(
        version: newVersion.version,
        name: tagName,
        pushed: true,
      ),
    );
  }
}

/// The result of the [CreateTagProcess].
class TagCreated with ReleaseProcessResultValue {
  /// The version of the tag.
  final Version version;

  /// The tag name, if given.
  final String? _name;

  /// The tag name, defaulting to the unprefixed version for older callers.
  String get name => _name ?? version.buildTagName();

  /// Whether the tag has been pushed.
  final bool pushed;

  /// Creates a new [TagCreated] instance.
  const TagCreated({
    required this.version,
    this._name,
    this.pushed = false,
  });
}
