import 'package:release/src/processes/new_version.dart';
import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/read_pubspec.dart';
import 'package:release/src/utils/cmd.dart';
import 'package:release/src/utils/git.dart';
import 'package:release/src/utils/version.dart';

/// A process that checks the chosen tag before writing any release files.
class CheckTagProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [CheckTagProcess] instance.
  const CheckTagProcess();

  @override
  String get id => 'check-tag';

  @override
  Future<ReleaseProcessResult> runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) async {
    NewVersion? newVersion = findValue<NewVersion>(previousValues);
    if (newVersion == null) {
      return const ReleaseProcessResultCancelled();
    }
    GitConfig gitConfig = readGitConfig(pubspecContent);
    String tagName = newVersion.version.buildTagName(prefix: gitConfig.tagPrefix);
    String? conflict = await Git(cmd: cmd).tagConflict(tagName, gitConfig.remoteName);
    if (conflict != null) {
      return ReleaseProcessResultError(error: conflict);
    }
    return const ReleaseProcessResultSuccess(value: TagChecked());
  }
}

/// The result of the [CheckTagProcess] : the release tag is available.
class TagChecked with ReleaseProcessResultValue {
  /// Creates a new [TagChecked] instance.
  const TagChecked();
}
