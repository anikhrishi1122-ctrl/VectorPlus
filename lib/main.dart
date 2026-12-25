// VERSION 4
import 'package:flutter/material.dart';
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
      appBar: AppBar(backgroundColor: bg, title: const Text('VectorPlus')),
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
          onPressed: () => openCanvas(1080, 1080),
          icon: const Icon(Icons.add),
          label: const Text('New document'),
        ),
        const SizedBox(height: 28),
        const Text('QUICK START'),
        sizeTile('Square', 1080, 1080),
        sizeTile('Story', 1080, 1920),
        sizeTile('Landscape', 1920, 1080),
      ],
    );
  }

  Widget sizeTile(String name, double w, double h) {
    return ListTile(
      leading: const Icon(Icons.crop_original),
      title: Text(name),
      subtitle: Text('${w.toInt()} × ${h.toInt()} px'),
      onTap: () => openCanvas(w, h),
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
          GestureDetector(
            onTap: () => openCanvas(d.w, d.h, d),
            onLongPress: () => showMenuFor(d),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FittedBox(
                  child: SizedBox(
                    width: d.w,
                    height: d.h,
                    child: CustomPaint(painter: ArtPainter(d.shapes, -1)),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
