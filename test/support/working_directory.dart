import 'dart:io';

/// Runs the [body] as if the working directory was [directory], without changing
/// [Directory.current] (which is shared by all the tests running concurrently).
///
/// Only the files and directories created using relative paths are affected.
Future<T> runInDirectory<T>(Directory directory, Future<T> Function() body) => IOOverrides.runWithIOOverrides(body, _WorkingDirectoryOverrides(directory));

/// Resolves the relative paths against a given [directory].
final class _WorkingDirectoryOverrides extends IOOverrides {
  /// The working directory.
  final Directory directory;

  /// Creates a new [_WorkingDirectoryOverrides] instance.
  _WorkingDirectoryOverrides(this.directory);

  @override
  File createFile(String path) => super.createFile(_resolve(path));

  @override
  Directory createDirectory(String path) => super.createDirectory(_resolve(path));

  /// Resolves the given [path].
  String _resolve(String path) {
    bool isAbsolute = path.startsWith('/') || path.startsWith(r'\') || RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(path);
    return isAbsolute ? path : '${directory.path}${Platform.pathSeparator}$path';
  }
}
