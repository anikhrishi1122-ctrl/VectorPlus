// FONT FILE V2: reads the real letter outlines out of a TrueType (.ttf) file.
import 'dart:typed_data';
import 'dart:ui' show Offset;

/// One edge of a letter: curves, each as start, two handles, end.
typedef Ring = List<List<Offset>>;

class FontFile {
  FontFile._(this._d);
  final ByteData _d;
  final _tables = <String, int>{};
  int unitsPerEm = 1000;
  bool _long = false;
  int _glyphs = 0;

  /// Default weight of a variable font; null for an ordinary font.
  double? weight;

  /// Null when the file has no TrueType outlines.
  static FontFile? read(Uint8List bytes) {
    try {
      final f = FontFile._(ByteData.sublistView(bytes));
      final d = f._d;
      for (var i = 0; i < d.getUint16(4); i++) {
        final at = 12 + i * 16;
        f._tables[String.fromCharCodes(bytes, at, at + 4)] = d.getUint32(at + 8);
      }
      // fonts inside a PDF often come without a character table
      if (!['head', 'maxp', 'loca', 'glyf']
          .every(f._tables.containsKey)) {
        return null;
      }
      f.unitsPerEm = d.getUint16(f._tables['head']! + 18);
      f._long = d.getInt16(f._tables['head']! + 50) != 0;
      f._glyphs = d.getUint16(f._tables['maxp']! + 4);
      final v = f._tables['fvar'];
      if (v != null) {
        final axes = v + d.getUint16(v + 4);
        for (var i = 0; i < d.getUint16(v + 8); i++) {
          final a = axes + i * d.getUint16(v + 10);
          if (d.getUint32(a) == 0x77676874) {
            f.weight = d.getInt32(a + 8) / 65536;
          }
        }
      }
      return f;
    } catch (_) {
      return null;
    }
  }

  /// The glyph number of a character; 0 when the font does not have it.
  int glyphOf(int rune) {
    final base = _tables['cmap'];
    if (base == null) return 0;
    var best = 0;
    for (var i = 0; i < _d.getUint16(base + 2); i++) {
      final at = base + _d.getUint32(base + 8 + i * 8);
      final format = _d.getUint16(at);
      if (format == 12) {
        for (var g = 0; g < _d.getUint32(at + 12); g++) {
          final o = at + 16 + g * 12;
          final from = _d.getUint32(o), to = _d.getUint32(o + 4);
          if (rune >= from && rune <= to) {
            return _d.getUint32(o + 8) + rune - from;
          }
        }
      } else if (format == 4 && rune < 0x10000 && best == 0) {
        final n = _d.getUint16(at + 6) ~/ 2;
        for (var s = 0; s < n; s++) {
          if (rune > _d.getUint16(at + 14 + s * 2)) continue;
          final start = _d.getUint16(at + 16 + n * 2 + s * 2);
          if (rune < start) break;
          final delta = _d.getInt16(at + 16 + n * 4 + s * 2);
          final where = at + 16 + n * 6 + s * 2;
          final range = _d.getUint16(where);
          if (range == 0) {
            best = (rune + delta) & 0xFFFF;
          } else {
            final g = _d.getUint16(where + range + (rune - start) * 2);
            best = g == 0 ? 0 : (g + delta) & 0xFFFF;
          }
          break;
        }
      }
    }
    return best;
  }

  /// The edges of one glyph, in font units with y upwards.
  List<Ring> glyph(int id, [int depth = 0]) {
    if (id < 0 || id >= _glyphs || depth > 6) return [];
    final loca = _tables['loca']!;
    int where(int i) => _long
        ? _d.getUint32(loca + i * 4)
        : _d.getUint16(loca + i * 2) * 2;
    if (where(id + 1) <= where(id)) return []; // a space
    var at = _tables['glyf']! + where(id);
    final count = _d.getInt16(at);
    at += 10;
    if (count < 0) return _joined(at, depth);
    final ends = [for (var i = 0; i < count; i++) _d.getUint16(at + i * 2)];
    if (ends.isEmpty) return [];
    final n = ends.last + 1;
    at += count * 2;
    at += 2 + _d.getUint16(at);
    final flags = <int>[];
    while (flags.length < n) {
      final f = _d.getUint8(at++);
      flags.add(f);
      if (f & 8 != 0) {
        for (var r = _d.getUint8(at++); r > 0; r--) {
          flags.add(f);
        }
      }
    }
    List<double> read(int short, int same) {
      var v = 0;
      final out = <double>[];
      for (final f in flags) {
        if (f & short != 0) {
          final step = _d.getUint8(at++);
          v += f & same != 0 ? step : -step;
        } else if (f & same == 0) {
          v += _d.getInt16(at);
          at += 2;
        }
        out.add(v.toDouble());
      }
      return out;
    }

    final x = read(2, 16), y = read(4, 32);
    final rings = <Ring>[];
    var from = 0;
    for (final end in ends) {
      final points = [
        for (var i = from; i <= end; i++) (Offset(x[i], y[i]), flags[i] & 1 != 0)
      ];
      from = end + 1;
      if (points.length > 1) rings.add(_curves(points));
    }
    return rings;
  }

  /// TrueType curves have one handle; here they get two.
  Ring _curves(List<(Offset, bool)> pts) {
    final all = <(Offset, bool)>[];
    for (var i = 0; i < pts.length; i++) {
      final a = pts[i], b = pts[(i + 1) % pts.length];
      all.add(a);
      // two handles in a row hide a point half way
      if (!a.$2 && !b.$2) all.add(((a.$1 + b.$1) / 2, true));
    }
    final first = all.indexWhere((p) => p.$2);
    if (first < 0) return [];
    final q = [...all.sublist(first), ...all.sublist(0, first), all[first]];
    final Ring out = [];
    var last = q.first.$1;
    for (var i = 1; i < q.length; i++) {
      final (p, on) = q[i];
      if (on) {
        if ((p - last).distance > 0) out.add([last, last, p, p]);
        last = p;
      } else {
        final end = q[++i].$1;
        out.add(
            [last, last + (p - last) * (2 / 3), end + (p - end) * (2 / 3), end]);
        last = end;
      }
    }
    return out;
  }

  /// A letter made of other letters (like é).
  List<Ring> _joined(int at, int depth) {
    final out = <Ring>[];
    var more = true;
    while (more) {
      final f = _d.getUint16(at), id = _d.getUint16(at + 2);
      at += 4;
      final words = f & 1 != 0;
      var dx = words ? _d.getInt16(at) : _d.getInt8(at);
      var dy = words ? _d.getInt16(at + 2) : _d.getInt8(at + 1);
      at += words ? 4 : 2;
      if (f & 2 == 0) dx = dy = 0;
      double part() {
        final v = _d.getInt16(at) / 16384;
        at += 2;
        return v;
      }

      var a = 1.0, b = 0.0, c = 0.0, d = 1.0;
      if (f & 8 != 0) {
        a = d = part();
      } else if (f & 64 != 0) {
        a = part();
        d = part();
      } else if (f & 128 != 0) {
        a = part();
        b = part();
        c = part();
        d = part();
      }
      for (final ring in glyph(id, depth + 1)) {
        out.add([
          for (final curve in ring)
            [
              for (final p in curve)
                Offset(a * p.dx + c * p.dy + dx, b * p.dx + d * p.dy + dy)
            ]
        ]);
      }
      more = f & 32 != 0;
    }
    return out;
  }
}
