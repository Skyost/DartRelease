/// Contains some useful methods to work with [String].
extension StringUtils on String {
  /// Parses a comma separated list, trimming and removing empty values.
  List<String> parseCommaSeparatedList() => [
    for (String value in split(','))
      if (value.trim().isNotEmpty) value.trim(),
  ];

  /// Parses a comma separated list of commit hashes, removing the optional leading `#`.
  List<String> parseCommaSeparatedHashes() => [
    for (String hash in parseCommaSeparatedList()) hash.startsWith('#') ? hash.substring(1) : hash,
  ];
}
