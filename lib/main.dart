import 'package:flutter/material.dart';

void main() {
  runApp(const VectorPlusApp());
}

class VectorPlusApp extends StatelessWidget {
  const VectorPlusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VectorPlus',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF121214),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('VectorPlus'),
        backgroundColor: const Color(0xFF121214),
      ),
      body: Center(
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFFF7A3D),
            foregroundColor: Colors.black,
          ),
          onPressed: () {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Coming soon!')),
            );
          },
          icon: const Icon(Icons.add),
          label: const Text('New document'),
        ),
      ),
    );
  }
}
