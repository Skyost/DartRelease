import 'package:pub_semver/pub_semver.dart';
import 'package:release/src/processes/process.dart';

/// The options of a release, given to every [ReleaseProcess] as the first previous value.
class ReleaseOptions with ReleaseProcessResultValue {
  /// Whether to only display what would be done, without modifying anything.
  final bool dryRun;

  /// Whether to answer "yes" to every question, and to accept every default value.
  final bool assumeYes;

  /// The new version. If `null`, it is proposed to the user.
  final Version? version;

  /// The scopes to ignore. If `null`, they are asked to the user.
  final List<String>? ignoredScopes;

  /// The types to ignore. If `null`, they are asked to the user.
  final List<String>? ignoredTypes;

  /// The hashes of the commits to ignore. If `null`, they are asked to the user.
  final List<String>? ignoredHashes;

  /// Creates a new [ReleaseOptions] instance.
  const ReleaseOptions({
    this.dryRun = false,
    this.assumeYes = false,
    this.version,
    this.ignoredScopes,
    this.ignoredTypes,
    this.ignoredHashes,
  });
}
