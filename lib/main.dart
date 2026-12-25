import 'package:flutter/material.dart';
import 'editor.dart';
const orange = Color(0xFFFF7A3D);
const bg = Color(0xFF121214);
const card = Color(0xFF1E1E22);

void main() => runApp(const VectorPlusApp());

class VectorPlusApp extends StatelessWidget {
  const VectorPlusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VectorPlus',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: orange,
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: bg,
      ),
      home: const HomeScreen(),
    );
  }
}

void openPage(BuildContext context, Widget page) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => page));
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: bg,
        title: const Text('VectorPlus'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => openPage(context, const SettingsScreen()),
          ),
        ],
      ),
      body: tab == 0
          ? homeBody()
          : const Center(child: Text('No saved documents yet')),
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

  Widget homeBody() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: orange,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 18),
          ),
          onPressed: () => openPage(context, const CanvasScreen(1080, 1080)),
          icon: const Icon(Icons.add),
          label: const Text('New document'),
        ),
        const SizedBox(height: 28),
        const Text('QUICK START'),
        const SizedBox(height: 12),
        SizedBox(
          height: 170,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              sizeCard('Square', 1080, 1080),
              sizeCard('Story', 1080, 1920),
              sizeCard('Landscape', 1920, 1080),
            ],
          ),
        ),
        const SizedBox(height: 28),
        const Text('RECENT'),
        const SizedBox(height: 24),
        const Center(child: Text('Nothing here yet')),
      ],
    );
  }

  Widget sizeCard(String name, double w, double h) {
    return Card(
      color: card,
      margin: const EdgeInsets.only(right: 12),
      child: InkWell(
        onTap: () => openPage(context, CanvasScreen(w, h)),
        child: SizedBox(
          width: 140,
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: w / h,
                      child: const ColoredBox(color: Colors.white),
                    ),
                  ),
                ),
              ),
              Text(name),
              Text('${w.toInt()} × ${h.toInt()} px'),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

class CanvasScreen extends StatelessWidget {
  const CanvasScreen(this.width, this.height, {super.key});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${width.toInt()} × ${height.toInt()}')),
      body: InteractiveViewer(
        minScale: 0.2,
        maxScale: 10,
        boundaryMargin: const EdgeInsets.all(500),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AspectRatio(
              aspectRatio: width / height,
              child: const ColoredBox(color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: const Column(
        children: [
          ListTile(title: Text('Theme'), subtitle: Text('Dark')),
          ListTile(title: Text('Default unit'), subtitle: Text('Pixels (px)')),
        ],
      ),
    );
  }
}
