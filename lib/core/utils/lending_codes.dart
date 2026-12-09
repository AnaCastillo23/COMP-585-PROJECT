/// App labels identify a record; they do not authenticate the bearer.
enum LendingCodeKind {
  student('CSUN:STUDENT:', 'student'),
  unit('CSUN:UNIT:', 'equipment unit');

  const LendingCodeKind(this.prefix, this.label);

  final String prefix;
  final String label;

  String encode(String id) => '$prefix$id';

  String? decode(String raw) {
    final value = raw.trim();
    if (value.length > 160) return null;
    if (this == unit) {
      // Accept both app-generated labels and existing EQ-0000 QR labels.
      final normalized = value.toUpperCase();
      final id = normalized.startsWith(prefix)
          ? normalized.substring(prefix.length)
          : normalized;
      return RegExp(r'^EQ-[0-9]{4}$').hasMatch(id) ? id : null;
    }

    if (!value.startsWith(prefix)) return null;
    final uid = value.substring(prefix.length);
    return RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(uid) ? uid : null;
  }
}

/// Returns and checkout both support typing either EQ-04… or just 04….
bool unitIdStartsWith(String id, String input) {
  final query = input.trim().toUpperCase();
  final code = id.toUpperCase();
  if (query.isEmpty || code.startsWith(query)) return true;
  return RegExp(r'^[0-9]+$').hasMatch(query) && code.startsWith('EQ-$query');
}

String? completeUnitId(String input) {
  final value = input.trim().toUpperCase();
  if (RegExp(r'^[0-9]{4}$').hasMatch(value)) return 'EQ-$value';
  return RegExp(r'^EQ-[0-9]{4}$').hasMatch(value) ? value : null;
}
