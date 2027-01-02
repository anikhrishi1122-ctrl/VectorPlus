// BIN FILE V3
// Recycle bin: deleted designs are kept for 30 days.
import 'dart:convert';
import 'package:flutter/material.dart' hide Thumb; // ours is in main.dart
import 'backup.dart';
import 'editor.dart';
import 'lang.dart';
import 'look.dart';
import 'main.dart';
import 'store.dart';

const binDays = 30;
const _dayMs = 86400000;

// bin_<time>|<id> holds the design, binv_<time>|<id> its older copies
int _timeOf(String mark) => int.parse(mark.substring(0, mark.indexOf('|')));
String _idOf(String mark) => mark.substring(mark.indexOf('|') + 1);

List<String> binMarks(Store prefs) => [
      for (final k in prefs.getKeys())
        if (k.startsWith('bin_')) k.substring(4)
    ]..sort((a, b) => _timeOf(b).compareTo(_timeOf(a)));

/// Moves a design to the bin. False: it could not be written, so the design
/// stays where it was.
Future<bool> moveToBin(String id) async {
  final prefs = await Store.getInstance();
  final doc = prefs.getString('doc_$id');
  if (doc == null) return false;
  final root = projectOf(id);
  final others = prefs.getKeys().any((k) =>
      k.startsWith('doc_') &&
      k != 'doc_$id' &&
      projectOf(k.substring(4)) == root);
  final mark = '${DateTime.now().millisecondsSinceEpoch}|$id';
  final written = await prefs.setString(
      'bin_$mark',
      jsonEncode({
        'doc': doc,
        'name': prefs.getString('name_$id'),
        'project': prefs.getString('name_$root'),
        'guides': prefs.getString('guides_$id'),
      }));
  if (!written) {
    await prefs.remove('bin_$mark');
    return false;
  }
  try {
    final versions = await prefs.read('ver_$id');
    if (versions != null && await prefs.setString('binv_$mark', versions)) {
      await prefs.remove('ver_$id');
    }
  } catch (_) {
    // copies that cannot be read stay where they are
  }
  await prefs.remove('doc_$id');
  await prefs.remove('guides_$id');
  // the first page's name is also the name of the other pages
  if (!(id == root && others)) await prefs.remove('name_$id');
  if (!others && id != root) await prefs.remove('name_$root');
  return true;
}

/// Puts a design back. A page whose number was taken meanwhile gets a new one.
Future<bool> restoreFromBin(String mark) async {
  final prefs = await Store.getInstance();
  final text = await prefs.read('bin_$mark');
  if (text == null) return false;
  final item = jsonDecode(text) as Map<String, dynamic>;
  var id = _idOf(mark);
  final root = projectOf(id);
  if (prefs.containsKey('doc_$id')) {
    var last = 1;
    for (final k in prefs.getKeys()) {
      if (k.startsWith('doc_') &&
          projectOf(k.substring(4)) == root &&
          pageOf(k.substring(4)) > last) {
        last = pageOf(k.substring(4));
      }
    }
    id = '${root}_p${last + 1}';
  }
  if (!await prefs.setString('doc_$id', item['doc'] as String)) return false;
  Future<void> put(String key, Object? value) async {
    if (value is String && !prefs.containsKey(key)) {
      await prefs.setString(key, value);
    }
  }

  await put('name_$id', item['name']);
  if (id != root) await put('name_$root', item['project']);
  await put('guides_$id', item['guides']);
  try {
    await put('ver_$id', await prefs.read('binv_$mark'));
  } catch (_) {
    // the design is back even when its older copies cannot be read
  }
  await removeFromBin(mark);
  return true;
}

Future<void> removeFromBin(String mark) async {
  final prefs = await Store.getInstance();
  await prefs.remove('bin_$mark');
  await prefs.remove('binv_$mark');
}

/// Removes what has been in the bin for more than 30 days.
Future<void> purgeBin() async {
  final prefs = await Store.getInstance();
  final oldest = DateTime.now().millisecondsSinceEpoch - binDays * _dayMs;
  for (final mark in binMarks(prefs)) {
    if (_timeOf(mark) < oldest) await removeFromBin(mark);
  }
}

class BinScreen extends StatefulWidget {
  const BinScreen({super.key});

  @override
  State<BinScreen> createState() => _BinScreenState();
}

class _BinScreenState extends State<BinScreen> {
  List<(String, String, Doc?)>? items; // (mark, name, design)
  bool busy = false; // a second tap must wait

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    await purgeBin();
    final prefs = await Store.getInstance();
    final list = <(String, String, Doc?)>[];
    for (final mark in binMarks(prefs)) {
      final id = _idOf(mark);
      var name = '';
      Doc? doc;
      try {
        final item = jsonDecode((await prefs.read('bin_$mark'))!);
        doc = await readDoc(id, item['doc'] as String, photos: false);
        name = (item['name'] ?? item['project'] ?? '') as String;
        if (name.isEmpty) name = '${doc.w.toInt()} × ${doc.h.toInt()}';
        if (pageOf(id) > 1) name = '$name · Page ${pageOf(id)}';
      } catch (_) {
        name = both('Damaged design', 'নষ্ট ডিজাইন');
      }
      list.add((mark, name, doc));
    }
    if (mounted) setState(() => items = list);
  }

  Future<void> restore(String mark) async {
    if (busy) return;
    busy = true;
    var ok = false;
    try {
      ok = await restoreFromBin(mark);
    } catch (_) {}
    await load();
    busy = false;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(noteBar(
          context,
          ok
              ? both('Restored', 'ফেরত এসেছে')
              : both('Could not restore', 'ফেরত আনা গেল না')));
    }
  }

  Future<void> remove(String mark, String name) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(both(
            'Delete "$name" forever?', '"$name" চিরতরে মুছে ফেলবেন?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Delete'),
                  style: const TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (yes != true || busy) return;
    busy = true;
    await removeFromBin(mark);
    await load();
    busy = false;
  }

  Future<void> empty() async {
    final count = items?.length ?? 0;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(both('Delete all $count designs forever?',
            'বিনের $countটি ডিজাইন চিরতরে মুছে ফেলবেন?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Delete'),
                  style: const TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (yes != true || busy || !mounted) return;
    busy = true;
    // only what was listed, not what arrives meanwhile
    final marks = [for (final item in items ?? []) item.$1 as String];
    setState(() => items = null); // shows the loading circle
    for (final mark in marks) {
      await removeFromBin(mark);
    }
    await load();
    busy = false;
  }

  String left(String mark) {
    final past = DateTime.now().millisecondsSinceEpoch - _timeOf(mark);
    final days = (binDays - past ~/ _dayMs).clamp(1, binDays);
    return both('$days days left', '$days দিন বাকি');
  }

  @override
  Widget build(BuildContext context) {
    final list = items;
    return Scaffold(
      appBar: AppBar(
        title: Text(both('Recycle bin', 'রিসাইকেল বিন')),
        actions: [
          if (list != null && list.isNotEmpty)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
              onPressed: empty,
              icon: const Icon(Icons.delete_sweep),
              label: Text(both('Delete all', 'সব মুছুন')),
            ),
        ],
      ),
      body: list == null
          ? Center(child: CircularProgressIndicator(color: look.accent))
          : list.isEmpty
              ? Center(child: Text(both('The bin is empty', 'বিন খালি')))
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                      16, 12, 16, 16 + MediaQuery.paddingOf(context).bottom),
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final (mark, name, doc) = list[i];
                    return Card(
                      color: look.panel,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(children: [
                          SizedBox(
                            width: 56,
                            height: 48,
                            child: doc == null
                                ? const Icon(Icons.broken_image_outlined)
                                : FittedBox(
                                    child: SizedBox(
                                        width: doc.w,
                                        height: doc.h,
                                        child: ColoredBox(
                                            color: doc.clear
                                                ? Colors.white10
                                                : Colors.white,
                                            child: Thumb(doc.shapes,
                                                key: ValueKey(mark))))),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                                Text(left(mark),
                                    style: const TextStyle(
                                        fontSize: 12, color: Colors.white54)),
                              ],
                            ),
                          ),
                          if (doc != null)
                            IconButton(
                                icon: Icon(Icons.restore, color: look.accent),
                                tooltip: both('Restore', 'ফেরত'),
                                onPressed: () => restore(mark)),
                          IconButton(
                              icon: const Icon(Icons.delete_forever,
                                  color: Colors.redAccent),
                              tooltip: tr('Delete'),
                              onPressed: () => remove(mark, name)),
                        ]),
                      ),
                    );
                  },
                ),
    );
  }
}
