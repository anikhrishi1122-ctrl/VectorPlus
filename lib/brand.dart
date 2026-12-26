// BRAND FILE V1
// The person's own templates and brand kit (logo, colours, font).
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'editor.dart';

class Brand {
  List<int> colors = [];
  String font = '';
  List<dynamic> logo = []; // the logo's shapes, as saved text

  static Future<Brand> load() async {
    final prefs = await SharedPreferences.getInstance();
    final out = Brand();
    try {
      final j = jsonDecode(prefs.getString('brand') ?? '{}') as Map;
      out.colors = [for (final c in j['colors'] ?? []) c as int];
      out.font = j['font'] as String? ?? '';
      out.logo = j['logo'] as List? ?? [];
    } catch (_) {
      // a damaged kit starts again empty
    }
    return out;
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'brand', jsonEncode({'colors': colors, 'font': font, 'logo': logo}));
  }

  Future<List<Shape>> logoShapes() async => logo.isEmpty
      ? []
      : (await readDoc(
              'brand', jsonEncode({'w': 1, 'h': 1, 'time': 0, 's': logo})))
          .shapes;
}

/// A saved template: a design with a name.
typedef Mine = ({String key, String name, Doc doc});

Future<List<Mine>> loadMine() async {
  final prefs = await SharedPreferences.getInstance();
  final out = <Mine>[];
  for (final key in prefs.getKeys().where((k) => k.startsWith('tpl_'))) {
    try {
      final text = prefs.getString(key)!;
      out.add((
        key: key,
        name: jsonDecode(text)['name'] as String? ?? 'Template',
        doc: await readDoc(key, text),
      ));
    } catch (_) {
      // one damaged template must not hide the others
    }
  }
  out.sort((a, b) => b.doc.time.compareTo(a.doc.time));
  return out;
}

/// Asks for a name; null when the box is closed.
Future<String?> askName(BuildContext context, String title, String first) {
  var name = first;
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: first,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'নাম'),
        onChanged: (v) => name = v,
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.pop(c, name.trim()),
            child: const Text('Save')),
      ],
    ),
  );
}
