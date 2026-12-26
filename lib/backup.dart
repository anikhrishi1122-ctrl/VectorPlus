// BACKUP FILE V1
// Turns saved designs into a file and back. Nothing is ever written over.
import 'dart:convert';

/// Pages of one project share a name: 123, 123_p2, 123_p3 ...
String projectOf(String id) => id.split('_p').first;

int pageOf(String id) =>
    int.tryParse(RegExp(r'_p(\d+)').firstMatch(id)?.group(1) ?? '') ?? 1;

/// The font names used by these shapes (also inside groups).
Set<String> _fontsOf(List shapes) => {
      for (final s in shapes) ...[
        if (s['fn'] is String && s['fn'] != '') s['fn'] as String,
        ..._fontsOf(s['ch'] as List? ?? const []),
      ]
    };

/// One project (all its pages, rulers lines and added fonts) as text.
/// [saved] is everything the app has stored.
String packProject(Map<String, String> saved, String id) {
  final ids = [
    for (final k in saved.keys)
      if (k.startsWith('doc_') && projectOf(k.substring(4)) == projectOf(id))
        k.substring(4)
  ]..sort((a, b) {
      final n = pageOf(a).compareTo(pageOf(b));
      return n != 0 ? n : a.compareTo(b);
    });
  final used = <String>{
    for (final i in ids) ..._fontsOf(jsonDecode(saved['doc_$i']!)['s'] as List)
  };
  return jsonEncode({
    'vectorplus_project': 1,
    'pages': [
      for (final i in ids)
        {
          'doc': saved['doc_$i'],
          'guides': saved['guides_$i'],
          'name': saved['name_$i']
        }
    ],
    'fonts': {
      for (final f in used)
        if (saved.containsKey('font_$f')) f: saved['font_$f']
    },
  });
}

/// Reads a project file and returns what must be stored to add it as a
/// NEW project. Throws if the file is damaged, so nothing is half saved.
Map<String, String> unpackProject(
    String text, Set<String> existing, int now, void Function(dynamic) check) {
  final file = jsonDecode(text);
  if (file is! Map || file['vectorplus_project'] != 1) {
    throw const FormatException('not a project file');
  }
  final pages = file['pages'] as List;
  if (pages.isEmpty) throw const FormatException('no pages');
  var id = now;
  while (existing.any(
      (k) => k.startsWith('doc_') && projectOf(k.substring(4)) == '$id')) {
    id++;
  }
  final out = <String, String>{};
  for (var i = 0; i < pages.length; i++) {
    final name = i == 0 ? '$id' : '${id}_p${i + 1}';
    final doc = jsonDecode(pages[i]['doc'] as String) as Map<String, dynamic>;
    if (doc['w'] is! num || doc['h'] is! num) {
      throw const FormatException('no page size');
    }
    for (final s in doc['s'] as List) {
      check(s);
    }
    doc['time'] = now - i; // shows first in My Document, page 1 before 2
    out['doc_$name'] = jsonEncode(doc);
    final title = pages[i]['name'];
    if (title is String) out['name_$name'] = title;
    final guides = pages[i]['guides'];
    if (guides != null) {
      final g = jsonDecode(guides as String) as List;
      if (g.length == 2 && g.every((l) => l is List)) {
        out['guides_$name'] = guides;
      }
    }
  }
  for (final f in (file['fonts'] as Map? ?? const {}).entries) {
    final key = 'font_${f.key}';
    if (!existing.contains(key)) out[key] = f.value as String;
  }
  return out;
}

/// For "Restore from backup": what to store. A project that was changed
/// after the backup is kept, and the backup one is added as a new project.
Map<String, String> planRestore(Map<String, String> saved,
    Map<String, String> backup, int now) {
  final changed = <String>{
    for (final e in backup.entries)
      if (e.key.startsWith('doc_') &&
          saved[e.key] != null &&
          saved[e.key] != e.value)
        projectOf(e.key.substring(4))
  };
  final renamed = <String, String>{};
  var id = now;
  for (final old in changed) {
    while (saved.containsKey('doc_$id') || backup.containsKey('doc_$id')) {
      id++;
    }
    renamed[old] = '${id++}';
  }
  final out = <String, String>{};
  for (final e in backup.entries) {
    final cut = e.key.indexOf('_');
    final kind = cut < 0 ? '' : e.key.substring(0, cut);
    if (kind == 'doc' || kind == 'guides' || kind == 'name') {
      final name = e.key.substring(cut + 1);
      final root = projectOf(name);
      final next = renamed[root];
      if (next != null) {
        out['${kind}_$next${name.substring(root.length)}'] = e.value;
        continue;
      }
    }
    // fonts, lines and colours already on the phone stay as they are
    if (!saved.containsKey(e.key)) out[e.key] = e.value;
  }
  return out;
}
