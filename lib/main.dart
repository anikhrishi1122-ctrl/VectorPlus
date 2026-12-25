// VERSION 2
import 'package:flutter/material.dart';
import 'editor.dart';

const orange = Color(0xFFFF7A3D);
const bg = Color(0xFF121214);
const card = Color(0xFF1E1E22);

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
            onPressed: () => openPage(
              context,
              Scaffold(
                appBar: AppBar(title: const Text('Settings')),
                body: const ListTile(
                    title: Text('Default unit'), subtitle: Text('Pixels (px)')),
              ),
            ),
          ),
        ],
      ),
      body: tab == 0
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: [
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: orange,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 18),
                  ),
                  onPressed: () =>
                      openPage(context, const CanvasScreen(1080, 1080)),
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
              ],
            )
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
