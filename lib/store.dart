// STORE FILE V4
// Keeps everything the app saves, one file for each item.
// Older versions kept it all in the phone's settings; that is copied once
// and the old copy is left there untouched.
// Older copies of designs (ver_) are big: they are not read when the app
// starts, only when [read] asks for one.
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Store {
  Store._(this._dir, this._old, this._all);

  final Directory? _dir; // null: files cannot be used, stay with settings
  final SharedPreferences? _old;
  final Map<String, String> _all;
  // saved in a file, but not read when the app started
  final _onDisk = <String>{};
  static bool _onDemand(String key) =>
      key.startsWith('ver_') ||
      key.startsWith('bin_') ||
      key.startsWith('binv_');
  Future<void> _queue = Future.value();
  // items with a write already waiting: that write takes the newest value
  final _waiting = <String, Future<bool>>{};

  static Future<Store>? _ready;
  static Future<Store> getInstance() => _ready ??= _open();

  static Future<Store> _open() async {
    final prefs = await SharedPreferences.getInstance();
    Directory dir;
    try {
      final base = await getApplicationDocumentsDirectory();
      dir = Directory('${base.path}/vp_data');
      await dir.create(recursive: true);
      final moved = File('${base.path}/vp_moved');
      if (!await moved.exists()) {
        for (final key in prefs.getKeys()) {
          final value = prefs.get(key);
          if (value is! String) continue;
          await _write(dir, key, value);
          if (await _file(dir, key).readAsString() != '$key\n$value') {
            throw const FileSystemException('copy is not the same');
          }
        }
        // written last: a copy that stopped half way is done again
        await moved.writeAsString('1', flush: true);
      }
    } catch (_) {
      return Store._(null, prefs, {
        for (final k in prefs.getKeys())
          if (prefs.get(k) is String) k: prefs.getString(k)!
      });
    }
    final all = <String, String>{};
    final later = <String>{};
    await for (final item in dir.list()) {
      if (item is! File || item.path.endsWith('.tmp')) continue;
      // the file's name tells what it holds, without opening it
      final key = _keyOf(item);
      if (key != null && _onDemand(key)) {
        later.add(key);
        continue;
      }
      try {
        final text = await item.readAsString();
        final cut = text.indexOf('\n');
        if (cut > 0) all[text.substring(0, cut)] = text.substring(cut + 1);
      } catch (_) {
        // one damaged file must not hide the others
      }
    }
    return Store._(dir, null, all).._onDisk.addAll(later);
  }

  static String? _keyOf(File file) {
    try {
      return utf8.decode(base64Url.decode(file.uri.pathSegments.last));
    } catch (_) {
      return null; // a shortened name: the file is read to know it
    }
  }

  static File _file(Directory dir, String key) {
    var name = base64Url.encode(utf8.encode(key));
    if (name.length > 180) {
      var hash = 0x811c9dc5;
      for (final unit in name.codeUnits) {
        hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
      }
      name = '${name.substring(0, 160)}~${hash.toRadixString(16)}';
    }
    return File('${dir.path}/$name');
  }

  /// Writes a new file first, so a half written one never replaces the old.
  static Future<void> _write(Directory dir, String key, String value) async {
    final file = _file(dir, key);
    final next = File('${file.path}.tmp');
    await next.writeAsString('$key\n$value', flush: true);
    await next.rename(file.path);
  }

  /// One change at a time, in the order they were asked for.
  Future<bool> _later(Future<void> Function() job) {
    final done = _queue.then((_) => job()).then((_) => true,
        onError: (Object _) => false);
    _queue = done;
    return done;
  }

  Set<String> getKeys() => {..._all.keys, ..._onDisk};
  String? getString(String key) => _all[key];
  Object? get(String key) => _all[key];
  bool containsKey(String key) =>
      _all.containsKey(key) || _onDisk.contains(key);

  /// Like [getString], and also reads what was left in its file. Throws when
  /// the file is there but cannot be read, so that it is not written over.
  Future<String?> read(String key) async {
    final dir = _dir;
    if (dir == null || !_onDemand(key)) return _all[key];
    await _queue; // after the changes already asked for
    final held = _all[key];
    if (held != null || !_onDisk.contains(key)) return held;
    final text = await _file(dir, key).readAsString();
    final cut = text.indexOf('\n');
    return cut > 0 ? text.substring(cut + 1) : null;
  }

  Future<bool> setString(String key, String value) {
    _all[key] = value;
    final dir = _dir;
    if (dir == null) return _old!.setString(key, value);
    if (_onDemand(key)) _onDisk.add(key);
    // many changes in a row: only the newest one is written
    return _waiting[key] ??= _later(() async {
      _waiting.remove(key);
      final newest = _all[key];
      if (newest == null) return;
      await _write(dir, key, newest);
      if (!_onDemand(key)) return;
      // written: the memory is freed, unless it changed again meanwhile
      if (!_waiting.containsKey(key)) _all.remove(key);
    });
  }

  Future<bool> remove(String key) {
    _all.remove(key);
    _onDisk.remove(key);
    final dir = _dir;
    if (dir == null) return _old!.remove(key);
    _waiting.remove(key); // a later change must be written after this
    return _later(() async {
      final file = _file(dir, key);
      if (await file.exists()) await file.delete();
    });
  }
}
