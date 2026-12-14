import 'dart:io';

/// Restores the given [originalContents], by path.
/// A `null` content means that the file did not exist, and should therefore be deleted.
void restoreFiles(Map<String, String?> originalContents) {
  for (MapEntry<String, String?> entry in originalContents.entries) {
    File file = File(entry.key);
    String? content = entry.value;
    if (content != null) {
      file.writeAsStringSync(content);
    } else if (file.existsSync()) {
      file.deleteSync();
    }
  }
}
