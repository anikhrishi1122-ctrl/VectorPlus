// VERSION 62
import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;
import 'package:file_selector/file_selector.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'store.dart';
import 'svg.dart';
import 'vecread.dart' show looksLikeVector;
import 'backup.dart';
import 'bin.dart';
import 'brand.dart';
import 'editor.dart';
import 'export.dart';
import 'files.dart';
import 'lang.dart';
import 'look.dart';
import 'newdoc.dart';
import 'templates.dart';

final _messenger = GlobalKey<ScaffoldMessengerState>();
DateTime? _lastProblem;

/// An error nobody caught is shown with a way to copy it, so it can be
/// reported. At most one note every 30 seconds.
void _problem(Object error, StackTrace? stack) {
  final now = DateTime.now();
  final last = _lastProblem;
  if (last != null && now.difference(last).inSeconds < 30) return;
  _lastProblem = now;
  final full = 'VectorPlus 62\n$error\n${stack ?? ''}';
  final report = full.length > 3000 ? full.substring(0, 3000) : full;
  // the error may come while the screen is being built, so the note waits
  WidgetsBinding.instance.addPostFrameCallback((_) {
    _messenger.currentState?.showSnackBar(SnackBar(
      content: Text(both('Something went wrong', 'একটি সমস্যা হয়েছে')),
      duration: const Duration(seconds: 8),
      persist: false,
      action: SnackBarAction(
          label: both('Copy', 'কপি'),
          onPressed: () => Clipboard.setData(ClipboardData(text: report))),
    ));
  });
  WidgetsBinding.instance.ensureVisualUpdate();
}

void _watchErrors() {
  final before = FlutterError.onError;
  FlutterError.onError = (details) {
    before?.call(details);
    if (!details.silent) _problem(details.exception, details.stack);
  };
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('$error\n$stack');
    _problem(error, stack);
    return true;
  };
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _watchErrors();
  await loadLook();
  applyBars();
  // the phone may bring the bars back, so they are hidden again
  AppLifecycleListener(onResume: applyBars);
  SystemChrome.setSystemUIChangeCallback((shown) async {
    if (!shown || !look.immersive) return;
    await Future.delayed(const Duration(seconds: 3));
    applyBars();
  });
  runApp(ValueListenableBuilder<int>(
    valueListenable: lookChanged,
    builder: (context, _, __) => MaterialApp(
      title: 'VectorPlus',
      scaffoldMessengerKey: _messenger,
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      // in immersive mode the empty strip left for the status bar is used too
      builder: (context, child) => MediaQuery.removePadding(
          context: context, removeTop: look.immersive, child: child!),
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

/// A backup ends in .vplus, not .json: the phone would show a .json file as
/// plain text instead of offering VectorPlus.
/// Saves a backup in Documents/VectorPlus/Projects and says where it is.
/// The share window opens only from the "Share" button of that note, or when
/// the phone does not let the app write the file.
Future<void> saveJson(BuildContext context, String text, String name) async {
  final bytes = utf8.encode(text);
  Future<void> share() async {
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(bytes, mimeType: 'application/octet-stream')],
      fileNameOverrides: [name],
    ));
  }

  final kept = await keepFile(bytes, name);
  if (kept == null) return share();
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text('${both('Saved', 'সেভ হয়েছে')}: $kept'),
    duration: const Duration(seconds: 6),
    persist: false,
    action: SnackBarAction(label: both('Share', 'শেয়ার'), onPressed: share),
  ));
}

/// Design thoughts shown on Home, (English, Bangla).
const _thoughts = [
  ('Simple shapes are remembered longest.', 'সহজ আকৃতিই মানুষ বেশি দিন মনে রাখে।'),
  ('Give your design room to breathe.', 'ডিজাইনকে একটু শ্বাস নেওয়ার জায়গা দিন।'),
  ('Two good fonts beat five.', 'পাঁচটা ফন্টের চেয়ে দুটো ভালো ফন্টই যথেষ্ট।'),
  ('Try it in black and white first.', 'আগে সাদা-কালোতে দেখে নিন।'),
  ('A logo should read even when tiny.', 'ছোট করলেও লোগো যেন চেনা যায়।'),
  ('Contrast makes words speak.', 'রঙের পার্থক্যই লেখাকে স্পষ্ট করে।'),
  ('One idea is enough for one design.', 'এক ডিজাইনে একটাই ভাবনা যথেষ্ট।'),
  ('Line things up and calm appears.', 'সবকিছু এক লাইনে সাজান, চোখ আরাম পাবে।'),
  ('Your first sketch is only the start.', 'প্রথম খসড়া কেবল শুরু।'),
  ('Remove one thing and look again.', 'একটা জিনিস সরিয়ে আবার দেখুন।'),
  ('Big words for the big message.', 'আসল কথাটা বড় করে লিখুন।'),
  ('Fewer colours, stronger mood.', 'রং যত কম, অনুভূতি তত গভীর।'),
  ('A thumbnail has one second to win.', 'থাম্বনেইলের হাতে সময় মাত্র এক মুহূর্ত।'),
  ('Look around, ideas are everywhere.', 'চারপাশে তাকান, আইডিয়া সবখানেই।'),
  ('Practice a little, every day.', 'প্রতিদিন অল্প হলেও চর্চা করুন।'),
  ('Let one part be the hero.', 'একটা অংশকে নায়ক হতে দিন।'),
  ('Equal gaps make neat work.', 'সমান ফাঁকেই কাজ গোছানো দেখায়।'),
  ('Step back and see the whole.', 'একটু দূর থেকে পুরোটা দেখুন।'),
  ('Every expert once drew a crooked line.', 'সব দক্ষ শিল্পীই একদিন বাঁকা লাইন টেনেছিলেন।'),
  ('Make today one shape better.', 'আজ অন্তত একটা আকৃতি আরও সুন্দর করুন।'),
];

/// Picked once each time the app starts.
final int _thought = Random().nextInt(_thoughts.length);

String _hello(int hour) {
  if (hour >= 5 && hour < 12) return both('Good morning', 'সুপ্রভাত');
  if (hour >= 12 && hour < 15) return both('Good afternoon', 'শুভ দুপুর');
  if (hour >= 15 && hour < 18) return both('Good afternoon', 'শুভ বিকেল');
  if (hour >= 18 && hour < 21) return both('Good evening', 'শুভ সন্ধ্যা');
  return both('Working late?', 'রাত জেগে কাজ?');
}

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
  int binned = 0; // designs in the recycle bin
  Map<String, String> names = {}; // design id -> the name the person gave
  String search = '';
  bool selecting = false; // picking designs to delete together
  final selected = <String>{}; // their ids

  @override
  void initState() {
    super.initState();
    refresh();
    // a file picked with "Open with" while the app is running
    _opened.setMethodCallHandler((_) => takeOpened());
    WidgetsBinding.instance.addPostFrameCallback((_) => takeOpened());
    // an export that never finished last time
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) await showExportReport(context);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final prefs = await Store.getInstance();
      if (prefs.containsKey('seen_guide') || !mounted) return;
      await showGuide(context);
      await prefs.setString('seen_guide', '1');
    });
  }

  static const _opened = MethodChannel('vectorplus/open');

  /// The file that "Open with" sent to the app, if there is one.
  Future<void> takeOpened() async {
    try {
      final got = await _opened.invokeMapMethod<String, dynamic>('take');
      if (got == null || !mounted) return;
      await openBytes(got['name'] as String, got['bytes'] as Uint8List);
    } on MissingPluginException {
      // built without the Android part of "Open with"
    } on PlatformException {
      say(both('This file could not be opened', 'এই ফাইলটি খোলা গেল না'));
    }
  }

  Future<void> refresh() async {
    await purgeBin();
    final list = await loadDocs();
    // photos that no design uses any more are let go
    Picture.keepOnly({for (final d in list) ...picturesIn(d.shapes)});
    final own = await loadMine();
    final prefs = await Store.getInstance();
    if (mounted) {
      setState(() {
        docs = list;
        mine = own;
        binned = binMarks(prefs).length;
        names = {
          for (final k in prefs.getKeys())
            if (k.startsWith('name_')) k.substring(5): prefs.getString(k)!
        };
      });
    }
  }

  bool _opening = false; // a second tap must not open it twice

  Future<void> openCanvas(double w, double h, [Doc? doc]) async {
    if (doc != null) {
      if (_opening) return;
      _opening = true;
      await openPhotos(doc.shapes);
      _opening = false;
      if (!mounted) return;
    }
    final next = await Navigator.push<Object?>(context,
        MaterialPageRoute(builder: (_) => CanvasScreen(w, h, doc: doc)));
    // another artboard was picked: open it
    if (next is Doc && mounted) return openCanvas(next.w, next.h, next);
    refresh();
  }

  void openTemplate(Template t, {bool clear = false}) {
    final id = '${DateTime.now().millisecondsSinceEpoch}';
    openCanvas(
        t.w, t.h, Doc(id, t.w, t.h, 0, t.build(), clear: clear));
  }

  Future<void> deleteMine(Mine t) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(both('Delete "${t.name}"?', '"${t.name}" মুছে ফেলবেন?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Delete'))),
        ],
      ),
    );
    if (yes != true) return;
    final prefs = await Store.getInstance();
    await prefs.remove(t.key);
    await refresh();
  }

  Future<void> rename(Doc d) async {
    final name = await askName(context, both('Design name', 'ডিজাইনের নাম'), names[d.id] ?? '');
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
    final w = toSize(prefs.getString('dw') ?? '1080');
    final h = toSize(prefs.getString('dh') ?? '1080');
    if (!mounted) return;
    final made = await Navigator.push<NewDoc>(
        context, MaterialPageRoute(builder: (_) => NewDocScreen(w, h)));
    if (made == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final shapes = <Shape>[
      // an own colour is a locked background, as in Add > Background
      if (made.fill != null)
        Shape('rect', [Offset.zero, Offset(made.w, made.h)], made.fill!,
            width: 0, locked: true, name: 'Background'),
    ];
    // saved at once, so the name and the background are never lost
    await prefs.setString(
        'doc_$now',
        jsonEncode({
          'w': made.w,
          'h': made.h,
          'time': now,
          if (made.clear) 't': true,
          's': [for (final s in shapes) s.toJson()],
        }));
    if (made.name.isNotEmpty) await prefs.setString('name_$now', made.name);
    if (!mounted) return;
    await openCanvas(made.w, made.h,
        Doc('$now', made.w, made.h, now, shapes, clear: made.clear));
  }

  void say(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(text))));
  }

  Future<void> backupProject(Doc d) async {
    try {
      final prefs = await Store.getInstance();
      final text = packProject(allSaved(prefs), d.id);
      if (!mounted) return;
      await saveJson(context, text, 'VectorPlus_project_${stamp()}.vplus');
    } catch (_) {
      say('Could not make the backup file');
    }
  }

  Future<void> importProject() async {
    try {
      final file = await openFile();
      if (file == null) return;
      await openBytes(file.name, await file.readAsBytes());
    } catch (_) {
      say('Not a project file. For a full backup use Settings > Restore');
    }
  }

  /// Opens any file the app knows: a project backup, AI, PDF, EPS, SVG,
  /// PNG or JPG.
  Future<void> openBytes(String file, Uint8List bytes) async {
    try {
      final png = bytes.length > 8 && bytes[0] == 0x89 && bytes[1] == 0x50;
      final jpg = bytes.length > 8 && bytes[0] == 0xFF && bytes[1] == 0xD8;
      if (png || jpg) {
        await openPicture(file, bytes);
        return;
      }
      if (looksLikeVector(bytes)) {
        await openVectorFile(file, bytes);
        return;
      }
      final text = utf8.decode(bytes);
      if (text.trimLeft().replaceFirst('\uFEFF', '').startsWith('<')) {
        await openVectorFile(file, bytes);
        return;
      }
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

  /// An AI, PDF, EPS or SVG file becomes a design of its own, size kept.
  Future<void> openVectorFile(String file, Uint8List bytes) async {
    try {
      final (w, h, made) = openArtboard(bytes);
      if (made.isEmpty) {
        say(importNote.isEmpty ? 'No shapes found in this file' : importNote);
        return;
      }
      // one group: one row in Layers, opened with its arrow
      final shapes = [for (final s in made) s.copy(group: 1)];
      if (importNote.isNotEmpty) say(importNote);
      await openNew(file, w, h, shapes);
    } catch (_) {
      say(both('This file could not be opened', 'এই ফাইলটি খোলা গেল না'));
    }
  }

  /// A photo becomes a design with a page of the same shape.
  Future<void> openPicture(String file, Uint8List bytes) async {
    try {
      var image =
          (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
      var data = bytes;
      // very large photos make the app slow
      if (image.width > 2400 || image.height > 2400) {
        final wide = image.width >= image.height;
        final codec = await ui.instantiateImageCodec(bytes,
            targetWidth: wide ? 2400 : null, targetHeight: wide ? null : 2400);
        image = (await codec.getNextFrame()).image;
        final small = await image.toByteData(format: ui.ImageByteFormat.png);
        data = small!.buffer.asUint8List();
      }
      final w = image.width.toDouble(), h = image.height.toDouble();
      final picture = await Picture.load(base64Encode(data));
      await openNew(file, w, h, [
        Shape('image', [Offset.zero, Offset(w, h)], Colors.white,
            width: 0, picture: picture)
      ]);
    } catch (_) {
      say(both('This file could not be opened', 'এই ফাইলটি খোলা গেল না'));
    }
  }

  /// Stores a new design named after the file, then opens it.
  Future<void> openNew(
      String file, double w, double h, List<Shape> shapes) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final prefs = await Store.getInstance();
    await prefs.setString(
        'doc_$now',
        jsonEncode({
          'w': w,
          'h': h,
          'time': now,
          's': [for (final s in shapes) s.toJson()],
        }));
    final name = file.replaceFirst(RegExp(r'\.[^.]*$'), '');
    if (name.isNotEmpty) await prefs.setString('name_$now', name);
    await refresh();
    if (!mounted) return;
    await openCanvas(w, h, Doc('$now', w, h, now, shapes));
  }

  Future<void> showMenuFor(Doc d) async {
    await openPhotos(d.shapes); // the menu shows and exports them
    if (!mounted) return;
    const items = [
      ('Export PNG', Icons.image_outlined),
      ('Export SVG', Icons.polyline_outlined),
      ('Export PDF', Icons.picture_as_pdf_outlined),
      ('Rename', Icons.drive_file_rename_outline),
      ('Duplicate', Icons.copy_all_outlined),
      ('Backup project', Icons.backup_outlined),
      ('Delete', Icons.delete_outline),
    ];
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: look.panel,
      isScrollControlled: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // which design this menu is for
              ListTile(
                leading: SizedBox(
                  width: 56,
                  height: 44,
                  child: FittedBox(
                    child: SizedBox(
                      width: d.w,
                      height: d.h,
                      child: CustomPaint(painter: ArtPainter(d.shapes, -1)),
                    ),
                  ),
                ),
                title: Text(docLabel(d),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('${unitNumber(d.w)} × ${unitNumber(d.h)} $unitName'),
              ),
              const Divider(height: 16),
              for (final (item, icon) in items)
                ListTile(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: (item == 'Delete'
                              ? Colors.redAccent
                              : look.accent)
                          .withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon,
                        size: 22,
                        color: item == 'Delete'
                            ? Colors.redAccent
                            : look.accent),
                  ),
                  title: Text(tr(item),
                      style: item == 'Delete'
                          ? const TextStyle(color: Colors.redAccent)
                          : null),
                  onTap: () => Navigator.pop(c, item),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice != null && choice.startsWith('Export ') && mounted) {
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: look.panel,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: Padding(
            padding:
                EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
            child: ExportPanel(d, const [], (note) {
              Navigator.pop(c);
              say(note);
            }, start: choice.substring(7)),
          ),
        ),
      );
      await refresh(); // the name may have been changed there
    }
    if (choice == 'Rename') await rename(d);
    if (choice == 'Duplicate') await duplicateDoc(d);
    if (choice == 'Backup project') await backupProject(d);
    if (choice == 'Delete' && mounted) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(both('Delete "${docLabel(d)}"?',
              '"${docLabel(d)}" মুছে ফেলবেন?')),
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
      if (yes != true) return;
      await deleteDoc(d.id);
      await refresh();
    }
  }

  void stopSelecting() => setState(() {
        selecting = false;
        selected.clear();
      });

  void toggleSelected(Doc d) => setState(() {
        if (!selected.remove(d.id)) selected.add(d.id);
      });

  /// Deletes the chosen designs, after asking once.
  Future<void> deleteSelected(List<Doc> chosen) async {
    final count = chosen.length;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(both('Delete $count design(s)?',
            '${count}টি ডিজাইন মুছে ফেলবেন?')),
        content: Text(both('They cannot be brought back.',
            'মুছলে আর ফিরিয়ে আনা যাবে না।')),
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
    if (yes != true) return;
    for (final d in chosen) {
      await deleteDoc(d.id);
    }
    if (!mounted) return;
    stopSelecting();
    await refresh();
  }

  @override
  Widget build(BuildContext context) {
    // the Back button first leaves the selection, not the app
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) stopSelecting();
      },
      child: screen(),
    );
  }

  Widget screen() {
    return Scaffold(
      appBar: AppBar(
        title: const Row(mainAxisSize: MainAxisSize.min, children: [
          AppMark(size: 32),
          SizedBox(width: 10),
          Text('VectorPlus'),
        ]),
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
        onDestinationSelected: (i) => setState(() {
          tab = i;
          selecting = false;
          selected.clear();
        }),
        destinations: [
          NavigationDestination(
              icon: const Icon(Icons.home), label: tr('Home')),
          NavigationDestination(
              icon: const Icon(Icons.folder), label: tr('My Documents')),
        ],
      ),
    );
  }

  Widget home() {
    // the rows that slide sideways reach the screen's edges, the rest keeps 16
    Widget inset(Widget child) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16), child: child);
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 16),
      children: [
        if (look.greeting) inset(greetingText()),
        if (docs.isNotEmpty) inset(continueCard(docs.first)),
        inset(FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: look.accent,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 18),
          ),
          onPressed: customSize,
          icon: const Icon(Icons.add),
          label: Text(tr('New document')),
        )),
        inset(heading(tr('QUICK START'))),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            for (final s in const [
              ('Square', 1080.0, 1080.0),
              ('Landscape', 1920.0, 1080.0),
              ...readySizes,
            ])
              sizeCard(tr(inEnglish(s.$1)), s.$2, s.$3),
          ]),
        ),
        inset(heading(tr('TEMPLATES'))),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            for (final (value, label) in [
              (null, both('All', 'সব')),
              (thumbGroup, inEnglish(thumbGroup)),
              (logoGroup, inEnglish(logoGroup)),
              (otherGroup, inEnglish(otherGroup)),
              ('mine', both('My templates', 'আমার টেমপ্লেট')),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(label),
                  selected: group == value,
                  showCheckmark: false,
                  shape: const StadiumBorder(),
                  selectedColor: look.accent,
                  labelStyle: TextStyle(
                      color: group == value ? Colors.black : Colors.white),
                  onSelected: (_) => setState(() => group = value),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        if (group == 'mine' && mine.isEmpty)
          inset(Text(both('Press "Save as template" in the editor ⋮ menu to add one here',
              'এডিটরের ৩-ডট মেনুতে "Save as template" চাপলে এখানে আসবে'))),
        inset(GridView.count(
          crossAxisCount: look.columns,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: tileShape,
          padding: EdgeInsets.zero,
          children: [
            if (group == null || group == 'mine')
              for (final t in mine)
                tile(
                    t.name,
                    t.doc.w,
                    t.doc.h,
                    t.doc.shapes,
                    () => openTemplate(Template(
                        t.name, t.doc.w, t.doc.h, () => [...t.doc.shapes]),
                        clear: t.doc.clear),
                    () => deleteMine(t)),
            for (final t in templates)
              if (group == null || t.group == group)
              tile(inEnglish(t.name), t.w, t.h, t.build(),
                  () => openTemplate(t)),
          ],
        )),
      ],
    );
  }

  Widget greetingText() => Padding(
        padding: const EdgeInsets.only(left: 4, right: 4, bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_hello(DateTime.now().hour),
                style:
                    const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(both(_thoughts[_thought].$1, _thoughts[_thought].$2),
                style: const TextStyle(fontSize: 13, color: Colors.white54)),
          ],
        ),
      );

  /// A small card that opens the design saved last.
  Widget continueCard(Doc d) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Material(
          color: look.panel,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
              side: const BorderSide(color: Colors.white12),
              borderRadius: BorderRadius.circular(16)),
          child: InkWell(
            onTap: () => openCanvas(d.w, d.h, d),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                SizedBox(
                  width: 56,
                  height: 48,
                  child: FittedBox(
                    child: SizedBox(
                        width: d.w, height: d.h, child: Thumb(d.shapes)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(both('Continue project', 'আগের কাজ চালিয়ে যান'),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text(docLabel(d),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.white54)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: look.accent),
              ]),
            ),
          ),
        ),
      );

  Widget heading(String text) => Padding(
        padding: const EdgeInsets.only(left: 4, top: 22, bottom: 10),
        child: Text(text,
            style: const TextStyle(
                color: Colors.white54,
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2)),
      );

  /// A ready size, drawn in its own shape.
  Widget sizeCard(String name, double w, double h) {
    final k = 44 / (w > h ? w : h);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: look.panel,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
            side: const BorderSide(color: Colors.white12),
            borderRadius: BorderRadius.circular(16)),
        child: InkWell(
          onTap: () => openCanvas(w, h),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: SizedBox(
              width: 80,
              child: Column(children: [
                SizedBox(
                  height: 48,
                  child: Center(
                    child: Container(
                      width: w * k,
                      height: h * k,
                      decoration: BoxDecoration(
                          color: look.accent.withValues(alpha: 0.14),
                          border: Border.all(color: look.accent, width: 1.5),
                          borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 34,
                  child: Text(name,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11)),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// Width to height of a card: three narrow ones need more height.
  double get tileShape => look.columns == 2 ? 1.15 : 1.0;

  Widget tile(String name, double w, double h, List<Shape> shapes,
      VoidCallback onTap,
      [VoidCallback? onLongPress]) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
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
                    child: Thumb(shapes),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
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
    // only what is on the screen is deleted, not what a search has hidden
    final chosen = [
      for (final d in shown)
        if (selected.contains(d.id)) d
    ];
    return Column(
      children: [
        if (binned > 0 && !selecting)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Card(
              margin: EdgeInsets.zero,
              color: look.panel,
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                dense: true,
                leading: Icon(Icons.delete_outline, color: look.accent),
                title: Text(both('Recycle bin', 'রিসাইকেল বিন')),
                subtitle: Text(both('$binned designs', '$binnedটি ডিজাইন')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const BinScreen()));
                  refresh();
                },
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          // while picking, the two buttons give way to the selection bar
          child: selecting
              ? Row(children: [
                    IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: tr('Cancel'),
                        onPressed: stopSelecting),
                    Expanded(
                      child: Text(both('${chosen.length} selected',
                          '${chosen.length}টি সিলেক্ট')),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        if (chosen.length == shown.length) {
                          selected.clear();
                        } else {
                          selected.addAll([for (final d in shown) d.id]);
                        }
                      }),
                      child: Text(both('All', 'সব')),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                          foregroundColor: Colors.redAccent),
                      onPressed: chosen.isEmpty
                          ? null
                          : () => deleteSelected(chosen),
                      icon: const Icon(Icons.delete_outline),
                      label: Text(tr('Delete')),
                    ),
                  ])
              : Row(children: [
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: look.accent,
                        foregroundColor: Colors.black,
                      ),
                      onPressed: importProject,
                      icon: const Icon(Icons.file_open_outlined),
                      label: Text(tr('Import project'),
                          maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                  if (docs.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: look.accent,
                          side: BorderSide(color: look.accent),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () => setState(() => selecting = true),
                        icon: const Icon(Icons.checklist),
                        label: Text(tr('Select'),
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextFormField(
            initialValue: search,
            decoration: InputDecoration(
                prefixIcon: Icon(Icons.search), hintText: both('Search by name', 'নাম দিয়ে খুঁজুন')),
            onChanged: (v) => setState(() => search = v),
          ),
        ),
        if (damagedDocs > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
                both('$damagedDocs saved design(s) could not be opened',
                    '${damagedDocs}টি সেভ করা ডিজাইন খোলা যাচ্ছে না'),
                style: const TextStyle(color: Colors.orangeAccent)),
          ),
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: Text(docs.isEmpty
                      ? tr('No saved documents yet')
                      : both('Nothing found', 'কিছু পাওয়া যায়নি')))
              : GridView.builder(
                  // only the cards near the screen are built
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: look.columns,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: tileShape),
                  padding: const EdgeInsets.all(16),
                  itemCount: shown.length,
                  itemBuilder: (_, i) {
                    final d = shown[i];
                    if (!selecting) {
                      return tile(docLabel(d), d.w, d.h, d.shapes,
                          () => openCanvas(d.w, d.h, d), () => showMenuFor(d));
                    }
                    final on = selected.contains(d.id);
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        tile(docLabel(d), d.w, d.h, d.shapes,
                            () => toggleSelected(d)),
                        // the ring and the tick let taps through to the card
                        IgnorePointer(
                          child: Container(
                            alignment: Alignment.topRight,
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: on
                                  ? Border.all(color: look.accent, width: 3)
                                  : null,
                            ),
                            child: Icon(
                                on
                                    ? Icons.check_circle
                                    : Icons.radio_button_unchecked,
                                color: on ? look.accent : Colors.grey),
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// A small drawing of a design; its photos appear once they are opened.
class Thumb extends StatefulWidget {
  const Thumb(this.shapes, {super.key});
  final List<Shape> shapes;

  @override
  State<Thumb> createState() => _ThumbState();
}

class _ThumbState extends State<Thumb> {
  @override
  void initState() {
    super.initState();
    openThem();
  }

  @override
  void didUpdateWidget(Thumb old) {
    super.didUpdateWidget(old);
    if (old.shapes != widget.shapes) openThem();
  }

  Future<void> openThem() async {
    await openPhotos(widget.shapes);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: ArtPainter(widget.shapes, -1));
}

Future<void> showGuide(BuildContext context) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(both('Welcome to VectorPlus', 'VectorPlus-এ স্বাগতম')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final (icon, text) in [
              (Icons.dashboard_outlined, both('Start with a template or a new design', 'টেমপ্লেট বা নতুন ডিজাইন দিয়ে শুরু করুন')),
              (Icons.add_circle_outline, both('Get photos, stickers and backgrounds from Add', 'Add থেকে ছবি, স্টিকার ও পটভূমি আনুন')),
              (Icons.touch_app_outlined, both('Tap anything to see its buttons', 'কিছু চাপলে তার বোতামগুলো আসবে')),
              (Icons.ios_share, both('Export with the share button at the top', 'উপরের শেয়ার বোতামে ছবি বের করুন')),
            ])
              ListTile(leading: Icon(icon), title: Text(text)),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: Text(both('Got it', 'বুঝেছি'))),
        ],
      ),
    );

double toSize(String v) =>
    (int.tryParse(v) ?? 1080).clamp(16, 16000).toDouble();

Future<bool> sizeDialog(BuildContext context, String title, String w, String h,
    void Function(String, String) done) async {
  // the sizes are stored in pixels and typed in the chosen unit
  final wasW = unitNumber(toSize(w)), wasH = unitNumber(toSize(h));
  var a = wasW, b = wasH;
  String pixels(String typed, String was, String old) {
    final v = double.tryParse(typed.trim().replaceAll(',', '.'));
    return typed == was || v == null ? old : '${(v * unitSize).round()}';
  }

  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            initialValue: wasW,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('Width')),
            onChanged: (v) => a = v,
          ),
          TextFormField(
            initialValue: wasH,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('Height')),
            onChanged: (v) => b = v,
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c, true), child: Text(tr('OK'))),
      ],
    ),
  );
  if (ok == true) done(pixels(a, wasW, w), pixels(b, wasH, h));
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

  /// A small grey heading with its rows in one rounded card.
  Widget section(String name, List<Widget> rows) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(name,
                  style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2)),
            ),
            Material(
              color: look.panel,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                  side: const BorderSide(color: Colors.white12),
                  borderRadius: BorderRadius.circular(18)),
              child: Column(children: [
                for (final (i, w) in rows.indexed) ...[
                  if (i > 0)
                    const Divider(
                        height: 1,
                        indent: 68,
                        endIndent: 16,
                        color: Colors.white12),
                  w,
                ]
              ]),
            ),
          ],
        ),
      );

  /// One line: tinted icon, words, and something on the right.
  Widget row(IconData icon, String label,
          {String? note,
          String? value,
          Widget? end,
          VoidCallback? onTap,
          Color? colour}) =>
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                  color: (colour ?? look.accent).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, color: colour ?? look.accent, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontSize: 15)),
                  if (note != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(note,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.white54)),
                    ),
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 8),
              Text(value,
                  style:
                      const TextStyle(fontSize: 13, color: Colors.white54)),
              const Icon(Icons.unfold_more, size: 18, color: Colors.white54),
            ],
            if (end != null) end,
          ]),
        ),
      );

  /// A row that opens a short list to choose from.
  Widget picker<T>(IconData icon, String label, List<(T, String)> items,
          T now, ValueChanged<T> pick) =>
      row(icon, label,
          value: items.firstWhere((e) => e.$1 == now,
              orElse: () => items.first).$2,
          onTap: () => showModalBottomSheet<void>(
                context: context,
                backgroundColor: look.panel,
                isScrollControlled: true,
                builder: (c) => SafeArea(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(c).height * 0.7),
                    child: ListView(shrinkWrap: true, children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(label,
                            style:
                                const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                      for (final (v, name) in items)
                        ListTile(
                          title: Text(name),
                          trailing: v == now
                              ? Icon(Icons.check, color: look.accent)
                              : null,
                          onTap: () {
                            Navigator.pop(c);
                            pick(v);
                          },
                        ),
                    ]),
                  ),
                ),
              ));

  Widget toggle(IconData icon, String label, bool on,
          ValueChanged<bool> change) =>
      row(icon, label,
          onTap: () => change(!on),
          end: Switch(value: on, onChanged: change));

  /// A tiny picture of the screen in each theme's own colours.
  Widget themeCard(int i) {
    final (name, page, panel) = appThemes[i];
    final on = look.theme == i;
    Widget bar(double width, Color colour) => Container(
        width: width,
        height: 6,
        margin: const EdgeInsets.only(bottom: 6),
        decoration: BoxDecoration(
            color: colour, borderRadius: BorderRadius.circular(3)));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => keep(() => look.theme = i),
        child: SizedBox(
          width: 84,
          child: Column(children: [
            Container(
              height: 70,
              width: 84,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: Color(page),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: on ? look.accent : Colors.white24,
                    width: on ? 2.5 : 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  bar(64, Color.lerp(Color(panel), Colors.white, 0.12)!),
                  bar(46, Color.lerp(Color(panel), Colors.white, 0.12)!),
                  const Spacer(),
                  bar(28, look.accent),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: on ? FontWeight.bold : FontWeight.normal,
                    color: on ? look.accent : Colors.white)),
          ]),
        ),
      ),
    );
  }

  Widget colourDots() => Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 14,
          runSpacing: 12,
          alignment: WrapAlignment.center,
          children: [
            for (final c in accents)
              InkWell(
                customBorder: const CircleBorder(),
                onTap: () => keep(() => look.accentValue = c),
                child: CircleAvatar(
                  radius: 18,
                  backgroundColor: Color(c),
                  child: c == look.accentValue
                      ? const Icon(Icons.check, color: Colors.black)
                      : null,
                ),
              ),
          ],
        ),
      );

  Future<void> defaultSize(BuildContext context) async {
    final prefs = await Store.getInstance();
    if (!context.mounted) return;
    var w = prefs.getString('dw') ?? '1080';
    var h = prefs.getString('dh') ?? '1080';
    final ok = await sizeDialog(context, 'Default size ($unitName)', w, h, (a, b) {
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
      key.startsWith('png_') ||
      key == 'brand' ||
      key == 'look' ||
      key == 'palette';

  Future<void> backup() async {
    final prefs = await Store.getInstance();
    final data = {
      for (final e in allSaved(prefs).entries)
        if (_ours(e.key)) e.key: e.value
    };
    if (!mounted) return;
    await saveJson(context, jsonEncode({'vectorplus': data}),
        'VectorPlus_backup_${stamp()}.vplus');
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
          .showSnackBar(SnackBar(content: Text(tr(note))));
    }
  }

  Future<void> deleteAll(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Delete ALL documents?')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('Delete'))),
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
        padding: EdgeInsets.only(
            bottom: 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          section(both('APPEARANCE', 'চেহারা'), [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 16, 8, 12),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (var i = 0; i < appThemes.length; i++) themeCard(i)
                ]),
              ),
            ),
            colourDots(),
            toggle(
                Icons.waving_hand_outlined,
                both('Greeting on Home', 'হোমে সম্ভাষণ'),
                look.greeting,
                (v) => keep(() => look.greeting = v)),
            picker(Icons.translate, both('Language', 'ভাষা / Language'),
                const [(false, 'English'), (true, 'বাংলা')], look.bangla,
                (v) => keep(() => look.bangla = v)),
            picker(
                Icons.grid_view,
                both('Cards per row on Home', 'এক সারিতে কার্ড'),
                [(2, both('2', '২টি')), (3, both('3', '৩টি'))],
                look.columns,
                (v) => keep(() => look.columns = v)),
            toggle(
                Icons.fullscreen,
                both('Immersive mode (hide system bars)',
                    'Immersive mode (ফোনের বার লুকান)'),
                look.immersive,
                (v) => keep(() => look.immersive = v)),
            row(Icons.back_hand_outlined,
                both('One-hand mode', 'ওয়ান হ্যান্ড মোড'),
                note: both('Editor buttons near your thumb',
                    'দরকারি বোতাম নিচে, বুড়ো আঙুলের নাগালে'),
                onTap: () => keep(() => look.oneHand = !look.oneHand),
                end: Switch(
                    value: look.oneHand,
                    onChanged: (v) => keep(() => look.oneHand = v))),
          ]),
          section(both('EDITOR', 'এডিটর'), [
            toggle(
                Icons.print_outlined,
                both('CMYK preview (print colours)',
                    'CMYK প্রিভিউ (ছাপার রং)'),
                look.proof,
                (v) => keep(() => look.proof = v)),
            toggle(
                Icons.crop_free,
                both('Show items outside artboard',
                    'আর্টবোর্ডের বাইরেও দেখান'),
                look.outside,
                (v) => keep(() => look.outside = v)),
            toggle(Icons.grid_4x4, both('Grid on at start', 'শুরুতে Grid চালু'),
                look.grid, (v) => keep(() => look.grid = v)),
            toggle(
                Icons.straighten,
                both('Ruler on at start', 'শুরুতে Ruler চালু'),
                look.ruler,
                (v) => keep(() => look.ruler = v)),
            toggle(
                Icons.align_horizontal_center,
                both('Smart guide', 'স্মার্ট গাইড'),
                look.smart,
                (v) => keep(() => look.smart = v)),
            picker(
                Icons.square_foot,
                both('Default unit', 'মাপের একক (Unit)'),
                [for (var i = 0; i < sizeUnits.length; i++) (i, sizeUnits[i].$1)],
                look.unit,
                (v) => keep(() => look.unit = v)),
            picker(
                Icons.text_fields,
                both('Font for new text', 'নতুন লেখার ফন্ট'),
                [for (final f in textFonts) (f, f.isEmpty ? 'Default' : f)],
                look.font,
                (v) => keep(() => look.font = v)),
          ]),
          section(both('DOCUMENTS', 'ডিজাইন ও ফাইল'), [
            row(Icons.aspect_ratio, tr('Default new document size'),
                end: const Icon(Icons.chevron_right),
                onTap: () => defaultSize(context)),
            picker(
                Icons.history,
                both('Auto-save versions', 'নিজে থেকে কপি রাখবে'),
                [
                  (5, both('5 min', '৫ মিনিট')),
                  (10, both('10 min', '১০ মিনিট')),
                  (30, both('30 min', '৩০ মিনিট'))
                ],
                look.versionMinutes,
                (v) => keep(() => look.versionMinutes = v)),
            row(Icons.backup_outlined, tr('Backup all documents'),
                onTap: backup),
            row(Icons.restore, tr('Restore from backup'),
                onTap: () => restore(context)),
            row(Icons.delete_forever, tr('Delete all documents'),
                colour: Colors.redAccent, onTap: () => deleteAll(context)),
          ]),
          section(both('HELP', 'সাহায্য'), [
            toggle(Icons.science_outlined, 'Test lab', look.lab,
                (v) => keep(() => look.lab = v)),
            row(Icons.help_outline, both('Show guide', 'গাইড দেখুন'),
                onTap: () => showGuide(context)),
            row(Icons.info_outline, 'VectorPlus',
                note: both(
                    'Long press a saved document to export, back up or delete',
                    'সেভ করা ডিজাইন চেপে ধরলে export, backup বা delete করা যায়')),
          ]),
          section(both('CREDITS', 'ক্রেডিট'), [
            row(Icons.person_outline, 'Anik Wrishi',
                note: both('Creator of VectorPlus', 'VectorPlus-এর নির্মাতা')),
          ]),
        ],
      ),
    );
  }
}
