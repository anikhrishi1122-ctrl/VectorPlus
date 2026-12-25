// VERSION 6
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'editor.dart';
import 'export.dart';

const orange = Color(0xFFFF7A3D);
const bg = Color(0xFF121214);

void main() => runApp(MaterialApp(
      title: 'VectorPlus',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
            seedColor: orange, brightness: Brightness.dark),
        scaffoldBackgroundColor: bg,
      ),
      home: const HomeScreen(),
    ));

Shape box(double l, double t, double r, double b, int color,
        [String type = 'rect']) =>
    Shape(type, [Offset(l, t), Offset(r, b)], Color(color), width: 0);

Shape words(String text, double x, double y, double size, int color) =>
    Shape('text', [Offset(x, y)], Color(color), text: text, size: size);

class Template {
  const Template(this.name, this.w, this.h, this.build);
  final String name;
  final double w, h;
  final List<Shape> Function() build;
}

final templates = [
  Template(
      'Poster',
      1080,
      1350,
      () => [
            box(0, 0, 1080, 1350, 0xFFFF7A3D),
            box(700, -200, 1300, 400, 0x33FFFFFF, 'oval'),
            words('BIG SALE', 90, 500, 170, 0xFFFFFFFF),
            words('Your text here', 95, 720, 70, 0xFF1E1E22),
          ]),
  Template(
      'Business card',
      1050,
      600,
      () => [
            box(0, 0, 1050, 600, 0xFF1E1E22),
            box(0, 0, 40, 600, 0xFFFF7A3D),
            words('Your Name', 110, 180, 90, 0xFFFFFFFF),
            words('Designer', 115, 300, 50, 0xFFFF7A3D),
            words('phone / email', 115, 430, 40, 0xFFBBBBBB),
          ]),
  Template(
      'Thumbnail',
      1280,
      720,
      () => [
            box(0, 0, 1280, 720, 0xFF2456D6),
            box(780, 110, 1280, 610, 0xFFFFC83D, 'oval'),
            words('YOUR TITLE', 70, 250, 120, 0xFFFFFFFF),
            words('Watch now', 75, 420, 60, 0xFFFFC83D),
          ]),
  Template(
      'Profile',
      1080,
      1080,
      () => [
            box(0, 0, 1080, 1080, 0xFF6C3FD1),
            box(140, 140, 940, 940, 0xFFFFFFFF, 'oval'),
            words('NAME', 370, 475, 120, 0xFF6C3FD1),
          ]),
];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;
  List<Doc> docs = [];

  @override
  void initState() {
    super.initState();
    refresh();
  }

  Future<void> refresh() async {
    final list = await loadDocs();
    if (mounted) setState(() => docs = list);
  }

  Future<void> openCanvas(double w, double h, [Doc? doc]) async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => CanvasScreen(w, h, doc: doc)));
    refresh();
  }

  void openTemplate(Template t) {
    final id = '${DateTime.now().millisecondsSinceEpoch}';
    openCanvas(t.w, t.h, Doc(id, t.w, t.h, 0, t.build()));
  }

  Future<void> customSize() async {
    final prefs = await SharedPreferences.getInstance();
    var w = prefs.getString('dw') ?? '1080';
    var h = prefs.getString('dh') ?? '1080';
    if (!mounted) return;
    final ok = await sizeDialog(context, 'New document (px)', w, h, (a, b) {
      w = a;
      h = b;
    });
    if (ok) openCanvas(toSize(w), toSize(h));
  }

  Future<void> showMenuFor(Doc d) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final item in ['Export PNG', 'Export SVG', 'Delete'])
              ListTile(
                title: Text(item),
                onTap: () => Navigator.pop(c, item),
              ),
          ],
        ),
      ),
    );
    if (choice == 'Export PNG') await exportPng(d);
    if (choice == 'Export SVG') await exportSvg(d);
    if (choice == 'Delete') {
      await deleteDoc(d.id);
      refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: bg,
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
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.folder), label: 'My Document'),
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
            backgroundColor: orange,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 18),
          ),
          onPressed: customSize,
          icon: const Icon(Icons.add),
          label: const Text('New document'),
        ),
        heading('QUICK START'),
        Wrap(
          spacing: 8,
          children: [
            for (final s in const [
              ('Square', 1080.0, 1080.0),
              ('Story', 1080.0, 1920.0),
              ('Landscape', 1920.0, 1080.0),
            ])
              ActionChip(
                label: Text(s.$1),
                onPressed: () => openCanvas(s.$2, s.$3),
              ),
          ],
        ),
        heading('TEMPLATES'),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          children: [
            for (final t in templates)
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
    if (docs.isEmpty) {
      return const Center(child: Text('No saved documents yet'));
    }
    return GridView.count(
      crossAxisCount: 2,
      padding: const EdgeInsets.all(16),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      children: [
        for (final d in docs)
          tile('${d.w.toInt()} × ${d.h.toInt()}', d.w, d.h, d.shapes,
              () => openCanvas(d.w, d.h, d), () => showMenuFor(d)),
      ],
    );
  }
}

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

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> defaultSize(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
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
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.straighten),
            title: const Text('Default new document size'),
            onTap: () => defaultSize(context),
          ),
          ListTile(
            leading: const Icon(Icons.delete_forever),
            title: const Text('Delete all documents'),
            onTap: () => deleteAll(context),
          ),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('VectorPlus'),
            subtitle: Text('Long press a saved document to export or delete'),
          ),
        ],
      ),
    );
  }
}
