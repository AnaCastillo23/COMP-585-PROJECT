String initialsFor(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return _initial(parts.first);
  return _initial(parts.first) + _initial(parts.last);
}

/// "Mehrdad Rakhshieh" -> "Mehrdad R."
String shortName(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return 'User';
  if (parts.length == 1) return parts.first;
  return '${parts.first} ${_initial(parts.last)}.';
}

String _initial(String word) =>
    String.fromCharCode(word.runes.first).toUpperCase();
