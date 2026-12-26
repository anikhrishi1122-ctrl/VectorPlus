// VERSIONS FILE V1
// Older copies of a design, newest first.
import 'dart:convert';

List<Map<String, dynamic>> readVersions(String? stored) {
  try {
    return [
      for (final v in jsonDecode(stored ?? '[]') as List)
        Map<String, dynamic>.from(v as Map)
    ];
  } catch (_) {
    return [];
  }
}

/// Keeps [doc] as a version. Gives the new text to store, or null when
/// nothing changed since the newest version.
/// label: what the person sees. 'Saved' ones are removed last.
String? addVersion(String? stored, String doc, int now, String label,
    {int most = 10, int maxChars = 8 * 1024 * 1024}) {
  String art(String d) => jsonEncode(jsonDecode(d)['s']);
  final list = readVersions(stored);
  if (list.isNotEmpty &&
      label != 'Saved' &&
      art(list.first['d'] as String) == art(doc)) {
    return null;
  }
  list.insert(0, {'t': now, 'n': label, 'd': doc});
  int size() => list.fold(0, (a, v) => a + (v['d'] as String).length);
  // photos make copies big, so the total size has a limit too
  while (list.length > 1 && (list.length > most || size() > maxChars)) {
    var drop = list.lastIndexWhere((v) => v['n'] != 'Saved');
    if (drop < 1) drop = list.length - 1;
    list.removeAt(drop);
  }
  return jsonEncode(list);
}
