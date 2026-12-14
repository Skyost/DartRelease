import 'dart:async';
import 'dart:io';

import 'package:release/src/processes/process.dart';
import 'package:release/src/processes/read_pubspec.dart';
import 'package:release/src/utils/cmd.dart';

/// A process that asks the user to publish to pub.dev.
class PubPublishProcess with ReleaseProcess, PubspecDependantReleaseProcess {
  /// Creates a new [PubPublishProcess] instance.
  const PubPublishProcess();

  @override
  String get id => 'pub-publish';

  @override
  Future<ReleaseProcessResult> runWithPubspec(Cmd cmd, List<ReleaseProcessResultValue> previousValues, PubspecContent pubspecContent) async {
    if (pubspecContent.publishTo == 'none') {
      return const ReleaseProcessResultCancelled();
    }

    bool publish = cmd.askQuestion('Do you want to publish the new version on pub.dev ?');
    if (!publish) {
      return const ReleaseProcessResultCancelled();
    }

    if (readOptions(previousValues).dryRun) {
      cmd.dryRun('Would run `dart pub publish`.');
      return const ReleaseProcessResultSuccess(
        value: PubPublished(),
      );
    }
    cmd.info('Publishing...');
    ProcessResult result = await cmd.run(
      executable: 'dart',
      arguments: ['pub', 'publish', '-f'],
    );
    if (result.exitCode != 0) {
      return ReleaseProcessResultError(error: '`dart pub publish` failed.');
    }
    cmd.success('Done.');
    String? name = pubspecContent.name;
    if (name != null && name.isNotEmpty) {
      Uri hostUrl = Uri.parse(pubspecContent.publishTo ?? 'https://pub.dev');
      Uri packageUrl = hostUrl.replace(
        pathSegments: [
          ...hostUrl.pathSegments.where((segment) => segment.isNotEmpty),
          'packages',
          name,
        ],
      );
      cmd.success('Package : $packageUrl.');
    }
    return const ReleaseProcessResultSuccess(
      value: PubPublished(),
    );
  }
}

/// The result of the [PubPublishProcess].
class PubPublished with ReleaseProcessResultValue {
  /// Creates a new [PubPublished] instance.
  const PubPublished();
}
