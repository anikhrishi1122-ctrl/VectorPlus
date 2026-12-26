// VERSION 39
import 'dart:convert';
import 'package:file_selector/file_selector.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'store.dart';
import 'backup.dart';
import 'brand.dart';
import 'editor.dart';
import 'export.dart';
import 'lang.dart';
import 'look.dart';
import 'templates.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLook();
  runApp(ValueListenableBuilder<int>(
    valueListenable: lookChanged,
    builder: (context, _, __) => MaterialApp(
      title: 'VectorPlus',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: const HomeScreen(),
    ),
  ));
}

/// Everything the app has stored as text.
Map<String, String> allSaved(Store prefs) => {
      for (final k in prefs.getKeys())
        if (prefs.get(k) is String) k: prefs.getString(k)!
    };

/// Store the given items. Added fonts can be used right away.
Future<void> store(
    Store prefs, Map<String, String> items) async {
  for (final e in items.entries) {
    await prefs.setString(e.key, e.value);
    if (!e.key.startsWith('font_')) continue;
    try {
      final family = e.key.substring(5);
      final loader = FontLoader(family)
        ..addFont(Future.value(
            ByteData.sublistView(base64Decode(e.value))));
      await loader.load();
      myFonts[family] = e.value;
    } catch (_) {
      // a broken font file is skipped
    }
  }
}

String stamp() {
  final t = DateTime.now().toIso8601String();
  return '${t.substring(0, 10)}_${t.substring(11, 13)}${t.substring(14, 16)}';
}

Future<void> shareJson(String text, String name) =>
    SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(utf8.encode(text), mimeType: 'application/json')],
      fileNameOverrides: [name],
    ));

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  String? group; // which kind of template is shown, null = all
  List<Doc> docs = [];
  List<Mine> mine = [];
  Map<String, String> names = {}; // design id -> the name the person gave
  String search = '';

  @override
  void initState() {
    super.initState();
    refresh();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final prefs = await Store.getInstance();
      if (prefs.containsKey('seen_guide') || !mounted) return;
      await showGuide(context);
      await prefs.setString('seen_guide', '1');
    });
  }

  Future<void> refresh() async {
    final list = await loadDocs();
    final own = await loadMine();
    final prefs = await Store.getInstance();
    if (mounted) {
      setState(() {
        docs = list;
        mine = own;
        names = {
          for (final k in prefs.getKeys())
            if (k.startsWith('name_')) k.substring(5): prefs.getString(k)!
        };
      });
    }
  }

  Future<void> openCanvas(double w, double h, [Doc? doc]) async {
    final next = await Navigator.push<Object?>(context,
        MaterialPageRoute(builder: (_) => CanvasScreen(w, h, doc: doc)));
    // another artboard was picked: open it
    if (next is Doc && mounted) return openCanvas(next.w, next.h, next);
    refresh();
  }

  void openTemplate(Template t) {
    final id = '${DateTime.now().millisecondsSinceEpoch}';
    openCanvas(t.w, t.h, Doc(id, t.w, t.h, 0, t.build()));
  }

  Future<void> deleteMine(Mine t) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('"${t.name}" মুছে ফেলবেন?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true) return;
    final prefs = await Store.getInstance();
    await prefs.remove(t.key);
    await refresh();
  }

  Future<void> rename(Doc d) async {
    final name = await askName(context, 'ডিজাইনের নাম', names[d.id] ?? '');
    if (name == null) return;
    final prefs = await Store.getInstance();
    name.isEmpty
        ? await prefs.remove('name_${d.id}')
        : await prefs.setString('name_${d.id}', name);
    await refresh();
  }

  Future<void> duplicateDoc(Doc d) async {
    final prefs = await Store.getInstance();
    final text = prefs.getString('doc_${d.id}');
    if (text == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final data = jsonDecode(text) as Map<String, dynamic>;
    data['time'] = now;
    await prefs.setString('doc_$now', jsonEncode(data));
    final name = names[d.id];
    if (name != null) await prefs.setString('name_$now', '$name (copy)');
    final guides = prefs.getString('guides_${d.id}');
    if (guides != null) await prefs.setString('guides_$now', guides);
    await refresh();
  }

  String docLabel(Doc d) =>
      '${names[d.id] ?? '${d.w.toInt()} × ${d.h.toInt()}'}'
      '${pageOf(d.id) > 1 ? ' · Page ${pageOf(d.id)}' : ''}';

  Future<void> customSize() async {
    final prefs = await Store.getInstance();
    var w = prefs.getString('dw') ?? '1080';
    var h = prefs.getString('dh') ?? '1080';
    if (!mounted) return;
    final ok = await sizeDialog(context, 'New document (px)', w, h, (a, b) {
      w = a;
      h = b;
    });
    if (ok) openCanvas(toSize(w), toSize(h));
  }

  void say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> backupProject(Doc d) async {
    try {
      final prefs = await Store.getInstance();
      await shareJson(packProject(allSaved(prefs), d.id),
          'VectorPlus_project_${stamp()}.json');
    } catch (_) {
      say('Could not make the backup file');
    }
  }

  Future<void> importProject() async {
    try {
      final file = await openFile();
      if (file == null) return;
      final text = utf8.decode(await file.readAsBytes());
      final prefs = await Store.getInstance();
      final items = unpackProject(text, prefs.getKeys(),
          DateTime.now().millisecondsSinceEpoch, Shape.fromJson);
      await store(prefs, items);
      await refresh();
      say('Project imported');
    } catch (_) {
      say('Not a project file. For a full backup use Settings > Restore');
    }
  }

  Future<void> showMenuFor(Doc d) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in [
              'Export PNG',
              'Export SVG',
              'Rename',
              'Duplicate',
              'Backup project',
              'Delete'
            ])
              ListTile(
                title: Text(tr(item)),
                onTap: () => Navigator.pop(c, item),
              ),
          ],
        ),
      ),
    );
    if (choice == 'Export PNG') await exportPng(d);
    if (choice == 'Export SVG') await exportSvg(d);
    if (choice == 'Rename') await rename(d);
    if (choice == 'Duplicate') await duplicateDoc(d);
    if (choice == 'Backup project') await backupProject(d);
    if (choice == 'Delete') {
      await deleteDoc(d.id);
      refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('VectorPlus'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () async {
              await Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const SettingsScreen()));
              refresh();
            },
          ),
        ],
      ),
      body: tab == 0 ? home() : documents(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: [
          NavigationDestination(
              icon: const Icon(Icons.home), label: tr('Home')),
          NavigationDestination(
              icon: const Icon(Icons.folder), label: tr('My Document')),
        ],
      ),
    );
  }

  Widget home() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: look.accent,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 18),
          ),
          onPressed: customSize,
          icon: const Icon(Icons.add),
          label: Text(tr('New document')),
        ),
        heading(tr('QUICK START')),
        Wrap(
          spacing: 8,
          children: [
            for (final s in const [
              ('Square', 1080.0, 1080.0),
              ('Landscape', 1920.0, 1080.0),
              ...readySizes,
            ])
              ActionChip(
                label: Text(tr(s.$1)),
                onPressed: () => openCanvas(s.$2, s.$3),
              ),
          ],
        ),
        heading(tr('TEMPLATES')),
        Wrap(
          spacing: 8,
          children: [
            for (final (value, label) in const [
              (null, 'সব'),
              (thumbGroup, thumbGroup),
              (logoGroup, logoGroup),
              (otherGroup, otherGroup),
              ('mine', 'আমার টেমপ্লেট'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: group == value,
                onSelected: (_) => setState(() => group = value),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (group == 'mine' && mine.isEmpty)
          const Text('এডিটরের ৩-ডট মেনুতে "Save as template" চাপলে এখানে আসবে'),
        GridView.count(
          crossAxisCount: look.columns,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          children: [
            if (group == null || group == 'mine')
              for (final t in mine)
                tile(
                    t.name,
                    t.doc.w,
                    t.doc.h,
                    t.doc.shapes,
                    () => openTemplate(Template(
                        t.name, t.doc.w, t.doc.h, () => [...t.doc.shapes])),
                    () => deleteMine(t)),
            for (final t in templates)
              if (group == null || t.group == group)
              tile(t.name, t.w, t.h, t.build(), () => openTemplate(t)),
          ],
        ),
      ],
    );
  }

  Widget heading(String text) => Padding(
        padding: const EdgeInsets.only(top: 28, bottom: 12),
        child: Text(text),
      );

  Widget tile(String name, double w, double h, List<Shape> shapes,
      VoidCallback onTap,
      [VoidCallback? onLongPress]) {
    return Card(
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            children: [
              Expanded(
                child: FittedBox(
                  child: SizedBox(
                    width: w,
                    height: h,
                    child: CustomPaint(painter: ArtPainter(shapes, -1)),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(name),
            ],
          ),
        ),
      ),
    );
  }

  Widget documents() {
    final wanted = search.trim().toLowerCase();
    final shown = [
      for (final d in docs)
        if (docLabel(d).toLowerCase().contains(wanted)) d
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: importProject,
              icon: const Icon(Icons.file_open_outlined),
              label: Text(tr('Import project')),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextFormField(
            initialValue: search,
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search), hintText: 'নাম দিয়ে খুঁজুন'),
            onChanged: (v) => setState(() => search = v),
          ),
        ),
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: Text(docs.isEmpty
                      ? tr('No saved documents yet')
                      : 'কিছু পাওয়া যায়নি'))
              : GridView.count(
                  crossAxisCount: look.columns,
                  padding: const EdgeInsets.all(16),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  children: [
                    for (final d in shown)
                      tile(
                          docLabel(d),
                          d.w,
                          d.h,
                          d.shapes,
                          () => openCanvas(d.w, d.h, d),
                          () => showMenuFor(d)),
                  ],
                ),
        ),
      ],
    );
  }
}

Future<void> showGuide(BuildContext context) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('VectorPlus-এ স্বাগতম'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (icon, text) in const [
              (Icons.dashboard_outlined, 'টেমপ্লেট বা নতুন ডিজাইন দিয়ে শুরু করুন'),
              (Icons.add_circle_outline, 'Add থেকে ছবি, স্টিকার ও পটভূমি আনুন'),
              (Icons.touch_app_outlined, 'কিছু চাপলে তার বোতামগুলো আসবে'),
              (Icons.ios_share, 'উপরের শেয়ার বোতামে ছবি বের করুন'),
            ])
              ListTile(leading: Icon(icon), title: Text(text)),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('বুঝেছি')),
        ],
      ),
    );

double toSize(String v) =>
    (int.tryParse(v) ?? 1080).clamp(16, 4096).toDouble();

Future<bool> sizeDialog(BuildContext context, String title, String w, String h,
    void Function(String, String) done) async {
  var a = w, b = h;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            initialValue: w,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Width'),
            onChanged: (v) => a = v,
          ),
          TextFormField(
            initialValue: h,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Height'),
            onChanged: (v) => b = v,
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c, true), child: const Text('OK')),
      ],
    ),
  );
  if (ok == true) done(a, b);
  return ok == true;
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> keep(VoidCallback change) async {
    final saving = changeLook(change);
    setState(() {});
    await saving;
  }

  Widget title(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Text(text,
            style: TextStyle(
                color: look.accent, fontWeight: FontWeight.bold)),
      );

  Widget choices<T>(
          List<(T, String)> items, T now, ValueChanged<T> pick) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Wrap(
          spacing: 8,
          children: [
            for (final (value, label) in items)
              ChoiceChip(
                label: Text(label),
                selected: value == now,
                onSelected: (_) => pick(value),
              ),
          ],
        ),
      );

  Future<void> defaultSize(BuildContext context) async {
    final prefs = await Store.getInstance();
    if (!context.mounted) return;
    var w = prefs.getString('dw') ?? '1080';
    var h = prefs.getString('dh') ?? '1080';
    final ok = await sizeDialog(context, 'Default size (px)', w, h, (a, b) {
      w = a;
      h = b;
    });
    if (ok) {
      await prefs.setString('dw', w);
      await prefs.setString('dh', h);
    }
  }

  static bool _ours(String key) =>
      key.startsWith('doc_') ||
      key.startsWith('font_') ||
      key.startsWith('guides_') ||
      key.startsWith('tpl_') ||
      key.startsWith('name_') ||
      key == 'brand' ||
      key == 'look' ||
      key == 'palette';

  Future<void> backup() async {
    final prefs = await Store.getInstance();
    final data = {
      for (final e in allSaved(prefs).entries)
        if (_ours(e.key)) e.key: e.value
    };
    await shareJson(
        jsonEncode({'vectorplus': data}), 'VectorPlus_backup_${stamp()}.json');
  }

  Future<void> restore(BuildContext context) async {
    var note = 'Restored';
    try {
      final file = await openFile();
      if (file == null) return;
      final data = jsonDecode(utf8.decode(await file.readAsBytes()))
          ['vectorplus'] as Map<String, dynamic>;
      final items = {
        for (final e in data.entries)
          if (_ours(e.key)) e.key: e.value as String
      };
      // one damaged design would stop My Document from opening
      for (final e in items.entries.where(
          (e) => e.key.startsWith('doc_') || e.key.startsWith('tpl_'))) {
        final doc = jsonDecode(e.value);
        for (final s in doc['s'] as List) {
          Shape.fromJson(s);
        }
        if (doc['w'] is! num || doc['h'] is! num || doc['time'] is! int) {
          throw const FormatException('damaged');
        }
      }
      final prefs = await Store.getInstance();
      await store(
          prefs,
          planRestore(allSaved(prefs), items,
              DateTime.now().millisecondsSinceEpoch));
      // settings from the backup take the place of the present ones
      final saved = items['look'];
      if (saved != null) {
        await changeLook(() => look.read(saved));
        if (mounted) setState(() {});
      }
    } catch (_) {
      note = 'This file is not a full VectorPlus backup';
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(note)));
    }
  }

  Future<void> deleteAll(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete ALL documents?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true) return;
    for (final d in await loadDocs()) {
      await deleteDoc(d.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Settings'))),
      body: ListView(
        children: [
          title('ভাষা / Language'),
          choices(const [(false, 'English'), (true, 'বাংলা')], look.bangla,
              (v) => keep(() => look.bangla = v)),
          title('থিম'),
          choices(
              [for (var i = 0; i < appThemes.length; i++) (i, appThemes[i].$1)],
              look.theme,
              (v) => keep(() => look.theme = v)),
          title('রং'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final c in accents)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => keep(() => look.accentValue = c),
                    child: CircleAvatar(
                      radius: 20,
                      backgroundColor: Color(c),
                      child: c == look.accentValue
                          ? const Icon(Icons.check, color: Colors.black)
                          : null,
                    ),
                  ),
              ],
            ),
          ),
          title('প্রথম পাতায় এক সারিতে কার্ড'),
          choices(const [(2, '২টি'), (3, '৩টি')], look.columns,
              (v) => keep(() => look.columns = v)),
          title('এডিটর'),
          SwitchListTile(
            title: const Text('শুরুতে Grid চালু'),
            value: look.grid,
            onChanged: (v) => keep(() => look.grid = v),
          ),
          SwitchListTile(
            title: const Text('শুরুতে Ruler চালু'),
            value: look.ruler,
            onChanged: (v) => keep(() => look.ruler = v),
          ),
          title('নতুন লেখার ফন্ট'),
          choices(
              [for (final f in textFonts) (f, f.isEmpty ? 'Default' : f)],
              look.font,
              (v) => keep(() => look.font = v)),
          title('Version history: নিজে থেকে কপি রাখবে'),
          choices(const [(5, '৫ মিনিট'), (10, '১০ মিনিট'), (30, '৩০ মিনিট')],
              look.versionMinutes, (v) => keep(() => look.versionMinutes = v)),
          title('ফাইল'),
          ListTile(
            leading: const Icon(Icons.straighten),
            title: Text(tr('Default new document size')),
            onTap: () => defaultSize(context),
          ),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: Text(tr('Backup all documents')),
            onTap: backup,
          ),
          ListTile(
            leading: const Icon(Icons.restore),
            title: Text(tr('Restore from backup')),
            onTap: () => restore(context),
          ),
          ListTile(
            leading: const Icon(Icons.delete_forever),
            title: Text(tr('Delete all documents')),
            onTap: () => deleteAll(context),
          ),
          ListTile(
            leading: const Icon(Icons.help_outline),
            title: const Text('গাইড দেখুন'),
            onTap: () => showGuide(context),
          ),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('VectorPlus'),
            subtitle: Text(
                'Long press a saved document to export, back up or delete'),
          ),
        ],
      ),
    );
  }
}
