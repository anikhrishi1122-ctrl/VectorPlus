// FILES FILE V3: the app's own folder, seen in any file manager.
//   Documents/VectorPlus/Images    PNG and JPG
//   Documents/VectorPlus/EPS       EPS
//   Documents/VectorPlus/PDF       PDF
//   Documents/VectorPlus/SVG       SVG
//   Documents/VectorPlus/Projects  AI and backups
// Android 11 and newer let an app write its own files there without asking.
// Where that is not allowed, [keepFile] gives null and the caller uses the
// phone's "Save to" window as before.
import 'dart:io';
import 'dart:typed_data';
import 'store.dart';

const _root = '/storage/emulated/0';

/// The name the person gave the design, or ''. A later page without its own
/// name takes the name of the first page and its page number.
Future<String> designName(String id) async {
  final prefs = await Store.getInstance();
  final own = prefs.getString('name_$id') ?? '';
  if (own.isNotEmpty) return own;
  final at = id.indexOf('_p');
  if (at < 0) return '';
  final first = prefs.getString('name_${id.substring(0, at)}') ?? '';
  return first.isEmpty ? '' : '$first ${id.substring(at + 2)}';
}

/// The file name of an export, for example "My logo.ai". A design without a
/// name gets "VectorPlus_2026-12-29_105530.ai" (date and time). [keepFile]
/// adds _2, _3 ... so that an older file is never replaced.
Future<String> exportName(String id, String kind, {String extra = ''}) async {
  var name = (await designName(id))
      .replaceAll(RegExp(r'[\x00-\x1f\\/:*?"<>|.#&%]'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');
  if (name.runes.length > 60) {
    name = String.fromCharCodes(name.runes.take(60)).trim();
  }
  if (name.isEmpty) {
    final t = DateTime.now().toIso8601String(); // 2026-12-29T10:55:30.000
    name = 'VectorPlus_${t.substring(0, 10)}_${t.substring(11, 19)}'
        .replaceAll(':', '');
  }
  return '$name${extra.isEmpty ? '' : '_$extra'}.$kind';
}

/// Writes a file into the app's folder and says where it went, for example
/// "Documents/VectorPlus/Images/x.png". An older file is never replaced.
Future<String?> keepFile(Uint8List bytes, String name) async {
  if (!Platform.isAndroid) return null;
  final kind = name.substring(name.lastIndexOf('.') + 1).toLowerCase();
  const places = {
    'png': 'Images',
    'jpg': 'Images',
    'eps': 'EPS',
    'pdf': 'PDF',
    'svg': 'SVG',
  };
  final folder = 'Documents/VectorPlus/${places[kind] ?? 'Projects'}';
  try {
    await Directory('$_root/$folder').create(recursive: true);
    final dot = name.lastIndexOf('.');
    var free = name;
    for (var n = 2; await File('$_root/$folder/$free').exists(); n++) {
      free = '${name.substring(0, dot)}_$n${name.substring(dot)}';
    }
    await File('$_root/$folder/$free').writeAsBytes(bytes, flush: true);
    return '$folder/$free';
  } catch (_) {
    return null;
  }
}
