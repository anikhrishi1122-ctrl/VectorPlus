// VECREAD FILE V5: reads the drawing out of PDF, AI and EPS files.
// Paths, colours and letters (as curves) are read. Photos are only counted.
import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;
import 'fontfile.dart' show Ring;
import 'pdffont.dart';

/// One subpath: start, then curves of two handles and an end.
class Sub {
  Sub(this.start);
  final Offset start;
  final curves = <List<Offset>>[];
  bool closed = false;
  Offset get end => curves.isEmpty ? start : curves.last[2];
}

/// One painted path. Colours are 0xRRGGBB, null = not painted.
class VPath {
  VPath(this.subs, this.fill, this.stroke, this.width, this.fillAlpha,
      this.strokeAlpha);
  final List<Sub> subs;
  final int? fill, stroke;
  final double width, fillAlpha, strokeAlpha;
}

class Drawing {
  final paths = <VPath>[];
  /// [texts]: letters that could not be read; [letters]: text was read.
  int texts = 0, pictures = 0;
  bool letters = false;

  /// The artboard, in the same space as [paths] (points).
  Rect? page;

  /// The file counts one point as one screen pixel (not a print size).
  bool pixels = false;
}

bool looksLikeVector(Uint8List b) {
  if (b.length < 8) return false;
  final head = latin1.decode(b.sublist(0, math.min(1024, b.length)));
  return head.contains('%PDF-') ||
      head.startsWith('%!') ||
      (b[0] == 0xC5 && b[1] == 0xD0 && b[2] == 0xD3 && b[3] == 0xC6);
}

/// Throws a [FormatException] with the reason when it cannot be read.
Drawing readVector(Uint8List bytes) {
  final drawing = _read(bytes);
  drawing.pixels =
      RegExp(r'stDim:unit(>|=")Pixels').hasMatch(latin1.decode(bytes));
  return drawing;
}

Drawing _read(Uint8List bytes) {
  final head =
      latin1.decode(bytes.sublist(0, math.min(1024, bytes.length)));
  if (head.contains('%PDF-')) return _Pdf(bytes).read();
  if (bytes[0] == 0xC5 && bytes[1] == 0xD0) {
    final d = ByteData.sublistView(bytes);
    final at = d.getUint32(4, Endian.little);
    final long = d.getUint32(8, Endian.little);
    return _eps(latin1.decode(bytes.sublist(at, at + long)));
  }
  return _eps(latin1.decode(bytes));
}

// ---------- drawing state shared by PDF and EPS ----------

class _State {
  List<double> m = [1, 0, 0, 1, 0, 0];
  int fill = 0, stroke = 0;
  double width = 1, fa = 1, sa = 1;
  bool fillTint = false, strokeTint = false; // one ink: 1 is dark
  _Icc? fillIcc, strokeIcc; // the colour profile inside the file
  // how letters are written
  PdfFont? font;
  double size = 1, charSpace = 0, wordSpace = 0, wide = 1, leading = 0, rise = 0;
  int mode = 0; // filled, outlined, both, unseen
  _State copy() => _State()
    ..m = [...m]
    ..fill = fill
    ..stroke = stroke
    ..width = width
    ..fa = fa
    ..sa = sa
    ..fillTint = fillTint
    ..strokeTint = strokeTint
    ..fillIcc = fillIcc
    ..strokeIcc = strokeIcc
    ..font = font
    ..size = size
    ..charSpace = charSpace
    ..wordSpace = wordSpace
    ..wide = wide
    ..leading = leading
    ..rise = rise
    ..mode = mode;
}

List<double> _times(List<double> m, List<double> n) => [
      m[0] * n[0] + m[2] * n[1],
      m[1] * n[0] + m[3] * n[1],
      m[0] * n[2] + m[2] * n[3],
      m[1] * n[2] + m[3] * n[3],
      m[0] * n[4] + m[2] * n[5] + m[4],
      m[1] * n[4] + m[3] * n[5] + m[5],
    ];

int _rgb(double r, double g, double b) {
  int c(double v) => (v.clamp(0.0, 1.0) * 255).round();
  return c(r) << 16 | c(g) << 8 | c(b);
}

/// Printing inks to screen colour, close to what Illustrator shows.
/// The numbers are fitted to the usual "SWOP" printing profile.
int _cmyk(double c, double m, double y, double k) {
  final v = [c, m, y, k];
  final terms = <double>[1];
  void add(int from, double value, int left) {
    for (var i = from; i < 4; i++) {
      if (left == 1) {
        terms.add(value * v[i]);
      } else {
        add(i, value * v[i], left - 1);
      }
    }
  }

  for (var n = 1; n <= 4; n++) {
    add(0, 1, n);
  }
  double sum(List<double> f) {
    var out = 0.0;
    for (var i = 0; i < f.length; i++) {
      out += f[i] * terms[i];
    }
    return out;
  }

  return _rgb(sum(_fit[0]), sum(_fit[1]), sum(_fit[2]));
}

/// The same sum for other files: inks to 0xRRGGBB.
int printColour(double c, double m, double y, double k) => _cmyk(c, m, y, k);

const _fit = [
  [0.9940, -1.0898, -0.0514, 0.0875, -0.9883, 0.1673, 0.5548, 0.2401, 1.5152, -0.0665, -0.0853, -0.0082, -0.1414, -0.0957, 0.4147, -1.1603, 0.8309, 0.0918, -0.4787, -0.5039, -0.2357, -0.1178, -0.0408, -0.2443, -1.5186, 0.0812, 0.0453, 0.0573, 0.0056, 0.0830, 0.0493, 0.1342, 0.0881, -0.0149, -0.0021, 0.9986, -1.2598, -0.3306, 0.2188, 0.7418, 0.3552, -0.1281, 0.0684, 0.1561, 0.5319, -0.0405, -0.0879, -0.1104, -0.0230, -0.0189, -0.0940, -0.0084, -0.0093, 0.0605, 0.7753, -0.0260, -0.0123, 0.0014, 0.0189, -0.0025, 0.0020, 0.0076, -0.0171, 0.0146, -0.0215, -0.0513, -0.0313, -0.0006, -0.0002, -0.2825],
  [1.0009, -0.4151, -0.9175, -0.0482, -1.0643, 0.1245, 0.3830, 0.0412, 0.4616, 0.4583, 0.0239, 1.5521, -0.0101, -0.0318, 0.7609, -0.0457, -0.0998, -0.0179, -0.0818, -0.0842, -0.0048, -0.3071, -0.0231, 0.0295, -0.3410, -0.3377, 0.0529, -1.0771, -0.0107, 0.1257, -1.9216, 0.0224, -0.0060, 0.0966, -0.4366, 0.0276, -0.0013, 0.0004, -0.0144, -0.0583, -0.0008, 0.1597, 0.0136, -0.0029, 0.0068, 0.3042, -0.0549, -0.3057, 0.0014, 0.0434, 0.0874, 0.0043, -0.0070, -0.0260, 0.2138, -0.1511, 0.0522, 0.5060, 0.0088, -0.1536, 0.8117, -0.0251, 0.0424, -0.1113, 0.9617, -0.0008, -0.0095, 0.0032, -0.0253, -0.1473],
  [1.0021, -0.0599, -0.4991, -0.8538, -1.0685, -0.0128, 0.0303, 0.1253, -0.0423, 0.0391, 0.4734, 0.6265, 0.3701, 1.2617, 0.9121, 0.0262, 0.0625, -0.1207, 0.0172, 0.0603, -0.1873, 0.0182, 0.2601, -0.0357, 0.2320, -0.0042, -0.0892, -0.0777, 0.0315, -0.5900, -0.6330, -0.6657, -0.3777, -1.6584, -0.7185, -0.0014, -0.0320, 0.0167, -0.0266, -0.0208, 0.0977, -0.0479, -0.1030, 0.1809, -0.0111, -0.0059, 0.0337, -0.0483, -0.2091, 0.2382, -0.0434, 0.1253, -0.2645, -0.1860, -0.0980, 0.0074, 0.0022, -0.0097, -0.0093, 0.0613, 0.0966, 0.1312, -0.1184, 0.2845, 0.3376, 0.2043, 0.1780, 0.4271, 0.9724, -0.0112],
];

/// A CMYK colour profile (ICC): the table that leads to real colours.
class _Icc {
  _Icc._(this.d, this.wide, this.grid, this.inSize, this.inAt, this.gridAt,
      this.outSize, this.outAt, this.lab);
  final ByteData d;
  final bool wide, lab;
  final int grid, inSize, inAt, gridAt, outSize, outAt;

  static _Icc? read(Uint8List b) {
    try {
      final d = ByteData.sublistView(b);
      final tags = <int, int>{};
      for (var i = 0; i < d.getUint32(128); i++) {
        tags[d.getUint32(132 + i * 12)] = d.getUint32(136 + i * 12);
      }
      // 'A2B1' keeps colours as they are, 'A2B0' is the fallback
      final at = tags[0x41324231] ?? tags[0x41324230];
      if (at == null) return null;
      final type = d.getUint32(at);
      final wide = type == 0x6D667432; // 'mft2'
      if (!wide && type != 0x6D667431) return null;
      if (b[at + 8] != 4 || b[at + 9] != 3) return null;
      final grid = b[at + 10];
      final inSize = wide ? d.getUint16(at + 48) : 256;
      final outSize = wide ? d.getUint16(at + 50) : 256;
      final unit = wide ? 2 : 1;
      final inAt = at + (wide ? 52 : 48);
      final gridAt = inAt + 4 * inSize * unit;
      final outAt = gridAt + grid * grid * grid * grid * 3 * unit;
      return _Icc._(d, wide, grid, inSize, inAt, gridAt, outSize, outAt,
          d.getUint32(20) == 0x4C616220);
    } catch (_) {
      return null;
    }
  }

  double _value(int at, int i) => wide
      ? d.getUint16(at + i * 2) / 65535
      : d.getUint8(at + i) / 255;

  double _curve(int at, int size, double v) {
    final x = v.clamp(0.0, 1.0) * (size - 1);
    final i = math.min(x.floor(), size - 2);
    return _value(at, i) + (_value(at, i + 1) - _value(at, i)) * (x - i);
  }

  /// The brightness of the darkest ink mix.
  late final double _black = _xyz(const [1, 1, 1, 1])[1].clamp(0.0, 0.1);

  int? colour(List<double> inks) {
    if (!lab) return null;
    final v = _xyz(inks);
    // stretch so that the darkest ink mix becomes real black
    const white = [0.9642, 1.0, 0.8249];
    final x = (v[0] - white[0] * _black) / (1 - _black);
    final y = (v[1] - _black) / (1 - _black);
    final z = (v[2] - white[2] * _black) / (1 - _black);
    double screen(double v) => v <= 0.0031308
        ? 12.92 * v
        : 1.055 * math.pow(v, 1 / 2.4) - 0.055;
    return _rgb(
        screen(3.1338561 * x - 1.6168667 * y - 0.4906146 * z),
        screen(-0.9787684 * x + 1.9161415 * y + 0.0334540 * z),
        screen(0.0719453 * x - 0.2289914 * y + 1.4052427 * z));
  }

  List<double> _xyz(List<double> inks) {
    final low = <int>[], part = <double>[];
    for (var c = 0; c < 4; c++) {
      final x = _curve(inAt + c * inSize * (wide ? 2 : 1), inSize, inks[c]) *
          (grid - 1);
      low.add(math.min(x.floor(), grid - 2));
      part.add(x - low[c]);
    }
    final out = [0.0, 0.0, 0.0];
    for (var corner = 0; corner < 16; corner++) {
      var weight = 1.0, place = 0;
      for (var c = 0; c < 4; c++) {
        final up = corner >> c & 1;
        weight *= up == 1 ? part[c] : 1 - part[c];
        place = place * grid + low[c] + up;
      }
      for (var j = 0; j < 3; j++) {
        out[j] += weight * _value(gridAt, place * 3 + j);
      }
    }
    for (var j = 0; j < 3; j++) {
      out[j] = _curve(outAt + j * outSize * (wide ? 2 : 1), outSize, out[j]);
    }
    // Lab (as the profile stores it) to screen colour
    final full = wide ? 65535 / 65280 : 1.0;
    final l = out[0] * 100 * full;
    final a = out[1] * 255 * (wide ? 65535 / 65280 : 1) - 128;
    final bb = out[2] * 255 * (wide ? 65535 / 65280 : 1) - 128;
    final fy = (l + 16) / 116;
    double back(double f) =>
        f > 6 / 29 ? f * f * f : (f - 4 / 29) * 3 * 36 / 841;
    return [
      0.9642 * back(fy + a / 500),
      back(fy),
      0.8249 * back(fy - bb / 200)
    ];
  }
}

/// Grey, RGB or CMYK numbers.
int _colour(List<double> v) {
  if (v.length >= 4) {
    final a = v.length - 4;
    return _cmyk(v[a], v[a + 1], v[a + 2], v[a + 3]);
  }
  if (v.length == 3) return _rgb(v[0], v[1], v[2]);
  return v.isEmpty ? 0 : _rgb(v[0], v[0], v[0]);
}

class _Pen {
  _Pen(this.out);
  final Drawing out;
  _State g = _State();
  final stack = <_State>[];
  var subs = <Sub>[];
  Offset raw = Offset.zero; // the current point, before the matrix

  Offset at(double x, double y) => Offset(g.m[0] * x + g.m[2] * y + g.m[4],
      g.m[1] * x + g.m[3] * y + g.m[5]);

  void move(double x, double y) {
    subs.add(Sub(at(x, y)));
    raw = Offset(x, y);
  }

  Sub get sub {
    if (subs.isEmpty) subs.add(Sub(at(raw.dx, raw.dy)));
    if (subs.last.closed) subs.add(Sub(subs.last.start));
    return subs.last;
  }

  void line(double x, double y) {
    final s = sub, p = at(x, y);
    s.curves.add([s.end, p, p]);
    raw = Offset(x, y);
  }

  void curve(double a, double b, double c, double d, double x, double y) {
    sub.curves.add([at(a, b), at(c, d), at(x, y)]);
    raw = Offset(x, y);
  }

  void close() {
    if (subs.isNotEmpty) subs.last.closed = true;
  }

  void rect(double x, double y, double w, double h) {
    move(x, y);
    line(x + w, y);
    line(x + w, y + h);
    line(x, y + h);
    close();
  }

  void paint({bool fill = false, bool stroke = false, bool close = false}) {
    if (close) this.close();
    final real = [
      for (final s in subs)
        if (s.curves.isNotEmpty) s
    ];
    if (real.isNotEmpty && (fill || stroke) && out.paths.length < 4000) {
      final scale = math.sqrt((g.m[0] * g.m[3] - g.m[1] * g.m[2]).abs());
      out.paths.add(VPath(real, fill ? g.fill : null, stroke ? g.stroke : null,
          math.max(0.25, g.width) * scale, g.fa, g.sa));
    }
    subs = [];
  }

  void save() => stack.add(g.copy());
  void restore() {
    if (stack.isNotEmpty) g = stack.removeLast();
  }
}

/// The edge of one letter as short straight lines.
class _Ink {
  _Ink(List<Sub> subs) {
    for (final s in subs) {
      var from = s.start;
      var last = from;
      for (final c in s.curves) {
        for (var i = 1; i <= 4; i++) {
          final t = i / 4, u = 1 - t;
          final p = from * (u * u * u) +
              c[0] * (3 * u * u * t) +
              c[1] * (3 * u * t * t) +
              c[2] * (t * t * t);
          lines.add((last, p));
          left = math.min(left, math.min(last.dx, p.dx));
          right = math.max(right, math.max(last.dx, p.dx));
          top = math.min(top, math.min(last.dy, p.dy));
          bottom = math.max(bottom, math.max(last.dy, p.dy));
          last = p;
        }
        from = c[2];
      }
    }
  }
  final lines = <(Offset, Offset)>[];
  double left = double.infinity, top = double.infinity;
  double right = -double.infinity, bottom = -double.infinity;

  static double _side(Offset a, Offset b, Offset p) =>
      (b.dx - a.dx) * (p.dy - a.dy) - (b.dy - a.dy) * (p.dx - a.dx);

  bool crosses(_Ink o) {
    if (left >= o.right ||
        right <= o.left ||
        top >= o.bottom ||
        bottom <= o.top) {
      return false;
    }
    // the same letter written twice on one spot (a fake bold)
    if ((left - o.left).abs() < 0.5 && (top - o.top).abs() < 0.5) return true;
    for (final (a, b) in lines) {
      if (math.max(a.dx, b.dx) < o.left || math.min(a.dx, b.dx) > o.right) {
        continue;
      }
      for (final (c, d) in o.lines) {
        if (_side(a, b, c) * _side(a, b, d) < 0 &&
            _side(c, d, a) * _side(c, d, b) < 0) {
          return true;
        }
      }
    }
    return false;
  }
}

// ---------- PDF ----------

class _Name {
  const _Name(this.v);
  final String v;
  @override
  bool operator ==(Object other) => other is _Name && other.v == v;
  @override
  int get hashCode => v.hashCode;
}

class _Ref {
  _Ref(this.id);
  final int id;
}

class _Str {
  _Str(this.bytes);
  final List<int> bytes;
}

class _Op {
  _Op(this.v);
  final String v;
}

class _Stream {
  _Stream(this.dict, this.bytes);
  final Map dict;
  final Uint8List bytes;
}

const _white = ' \t\r\n\f\x00', _stops = ' \t\r\n\f\x00()<>[]{}/%';

/// Reads PDF / PostScript words one after another.
class _Words {
  _Words(this.s, [this.i = 0]);
  final String s;
  int i;

  void skip() {
    while (i < s.length) {
      if (_white.contains(s[i])) {
        i++;
      } else if (s[i] == '%') {
        while (i < s.length && s[i] != '\n' && s[i] != '\r') {
          i++;
        }
      } else {
        break;
      }
    }
  }

  String word() {
    final from = i;
    while (i < s.length && !_stops.contains(s[i])) {
      i++;
    }
    return s.substring(from, i);
  }

  static List<int> _unescape(String t) {
    final out = <int>[];
    for (var k = 0; k < t.length; k++) {
      var c = t.codeUnitAt(k);
      if (c == 92 && k + 1 < t.length) {
        c = t.codeUnitAt(++k);
        const named = {110: 10, 114: 13, 116: 9, 98: 8, 102: 12};
        if (named[c] != null) {
          c = named[c]!;
        } else if (c >= 48 && c < 56) {
          var v = c - 48;
          for (var n = 0;
              n < 2 &&
                  k + 1 < t.length &&
                  t.codeUnitAt(k + 1) >= 48 &&
                  t.codeUnitAt(k + 1) < 56;
              n++) {
            v = v * 8 + t.codeUnitAt(++k) - 48;
          }
          c = v & 255;
        } else if (c == 10 || c == 13) {
          continue; // the line goes on
        }
      }
      out.add(c);
    }
    return out;
  }

  /// null at the end of the file.
  Object? next([int depth = 0]) {
    skip();
    if (i >= s.length || depth > 60) return null;
    final c = s[i];
    if (c == '/') {
      i++;
      return _Name(word());
    }
    if (c == '(') {
      var open = 0;
      final from = i + 1;
      for (; i < s.length; i++) {
        if (s[i] == '\\') {
          i++;
        } else if (s[i] == '(') {
          open++;
        } else if (s[i] == ')' && --open == 0) {
          break;
        }
      }
      i++;
      return _Str(_unescape(
          s.substring(from, math.max(from, math.min(i - 1, s.length)))));
    }
    if (s.startsWith('<<', i)) {
      i += 2;
      final list = <Object>[];
      while (true) {
        skip();
        if (i >= s.length) break;
        if (s.startsWith('>>', i)) {
          i += 2;
          break;
        }
        final v = next(depth + 1);
        if (v == null) break;
        list.add(v);
      }
      return {
        for (var k = 0; k + 1 < list.length; k += 2)
          if (list[k] is _Name) (list[k] as _Name).v: list[k + 1]
      };
    }
    if (c == '<') {
      final end = s.indexOf('>', i);
      var hex = s
          .substring(i + 1, end < 0 ? s.length : end)
          .replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
      i = end < 0 ? s.length : end + 1;
      if (hex.length.isOdd) hex = '${hex}0';
      return _Str([
        for (var k = 0; k < hex.length; k += 2)
          int.parse(hex.substring(k, k + 2), radix: 16)
      ]);
    }
    if (c == '[') {
      i++;
      final list = <Object>[];
      while (true) {
        skip();
        if (i >= s.length) break;
        if (s[i] == ']') {
          i++;
          break;
        }
        final v = next(depth + 1);
        if (v == null) break;
        list.add(v);
      }
      return list;
    }
    if (_stops.contains(c)) {
      i++;
      return _Op(c);
    }
    final w = word();
    final n = double.tryParse(w);
    if (n == null) return _Op(w);
    // "12 0 R" points to another object
    if (n >= 0 && n == n.roundToDouble()) {
      final back = i;
      skip();
      if (i < s.length && int.tryParse(word()) != null) {
        skip();
        if (word() == 'R') return _Ref(n.toInt());
      }
      i = back;
    }
    return n;
  }
}

class _Pdf {
  _Pdf(this.bytes) : text = latin1.decode(bytes);
  final Uint8List bytes;
  final String text;
  final objects = <int, Object>{};
  final out = Drawing();
  late final pen = _Pen(out);
  int _forms = 0;

  Object? get(Object? v) {
    for (var i = 0; v is _Ref && i < 20; i++) {
      v = objects[v.id];
    }
    return v;
  }

  Map dict(Object? v) {
    final o = get(v);
    return o is Map ? o : o is _Stream ? o.dict : const {};
  }

  List<double> nums(Object? v) {
    final o = get(v);
    return o is List
        ? [for (final e in o) if (get(e) is double) get(e) as double]
        : [];
  }

  void _load() {
    var after = 0;
    for (final m in RegExp(r'(\d+)\s+\d+\s+obj\b').allMatches(text)) {
      if (m.start < after) continue; // inside a stream
      final words = _Words(text, m.end);
      var value = words.next();
      if (value == null) continue;
      words.skip();
      if (value is Map && text.startsWith('stream', words.i)) {
        var from = words.i + 6;
        if (from < text.length && text[from] == '\r') from++;
        if (from < text.length && text[from] == '\n') from++;
        final n = value['Length'];
        var to = n is double ? from + n.toInt() : -1;
        if (to < 0 || to > text.length) to = text.indexOf('endstream', from);
        if (to < 0) continue;
        value = _Stream(value, bytes.sublist(from, to));
        after = to;
      }
      objects[int.parse(m[1]!)] = value;
    }
  }

  /// The unpacked content of a stream, or null when the packing is unknown.
  Uint8List? data(_Stream s) {
    var v = s.bytes;
    final f = get(s.dict['Filter']);
    for (final name in f is List ? f : [if (f != null) f]) {
      final n = (get(name) as _Name).v;
      if (n == 'FlateDecode') {
        try {
          v = Uint8List.fromList(zlib.decode(v));
        } catch (_) {
          return null;
        }
      } else if (n == 'ASCII85Decode') {
        v = _a85(v);
      } else {
        return null;
      }
    }
    final p = dict(s.dict['DecodeParms']);
    if (p['Predictor'] is double && (p['Predictor'] as double) >= 10) {
      v = _unpredict(v, (p['Columns'] as double? ?? 1).toInt());
    }
    return v;
  }

  Uint8List _a85(Uint8List v) {
    final out = <int>[];
    var n = 0, count = 0;
    for (final c in v) {
      if (c == 126) break;
      if (c == 122 && count == 0) {
        out.addAll([0, 0, 0, 0]);
        continue;
      }
      if (c < 33 || c > 117) continue;
      n = n * 85 + c - 33;
      if (++count == 5) {
        out.addAll([n >> 24 & 255, n >> 16 & 255, n >> 8 & 255, n & 255]);
        n = count = 0;
      }
    }
    if (count > 1) {
      for (var i = count; i < 5; i++) {
        n = n * 85 + 84;
      }
      out.addAll([
        for (var i = 0; i < count - 1; i++) n >> (24 - i * 8) & 255
      ]);
    }
    return Uint8List.fromList(out);
  }

  Uint8List _unpredict(Uint8List v, int columns) {
    final out = <int>[];
    var before = List.filled(columns, 0);
    for (var at = 0; at + columns < v.length; at += columns + 1) {
      final kind = v[at];
      final row = List.filled(columns, 0);
      for (var i = 0; i < columns; i++) {
        final left = i > 0 ? row[i - 1] : 0, up = before[i];
        final corner = i > 0 ? before[i - 1] : 0;
        var add = 0;
        if (kind == 1) add = left;
        if (kind == 2) add = up;
        if (kind == 3) add = (left + up) ~/ 2;
        if (kind == 4) {
          final p = left + up - corner;
          final a = (p - left).abs(), b = (p - up).abs();
          final c = (p - corner).abs();
          add = a <= b && a <= c ? left : (b <= c ? up : corner);
        }
        row[i] = (v[at + 1 + i] + add) & 255;
      }
      out.addAll(row);
      before = row;
    }
    return Uint8List.fromList(out);
  }

  void _unpack() {
    for (final s in objects.values.toList()) {
      if (s is! _Stream || s.dict['Type'] != const _Name('ObjStm')) continue;
      final v = data(s);
      if (v == null) continue;
      final t = latin1.decode(v);
      final n = (s.dict['N'] as double).toInt();
      final first = (s.dict['First'] as double).toInt();
      final w = _Words(t);
      final places = [
        for (var i = 0; i < n; i++)
          ((w.next() as double).toInt(), (w.next() as double).toInt())
      ];
      for (final (id, at) in places) {
        final value = _Words(t, first + at).next();
        if (value != null) objects.putIfAbsent(id, () => value);
      }
    }
  }

  /// The first page with everything it takes over from the page tree.
  Map? _page(Object? node, Map taken, int depth) {
    final d = dict(node);
    final all = {
      ...taken,
      for (final k in ['Resources', 'MediaBox', 'CropBox', 'Rotate'])
        if (d[k] != null) k: d[k]
    };
    if (d['Type'] == const _Name('Page')) return {...d, ...all};
    final kids = get(d['Kids']);
    if (kids is List && depth < 40) {
      for (final k in kids) {
        final found = _page(k, all, depth + 1);
        if (found != null) return found;
      }
    }
    return null;
  }

  Drawing read() {
    if (RegExp(r'/Encrypt\s+\d+\s+\d+\s+R').hasMatch(text)) {
      throw const FormatException('locked');
    }
    _load();
    _unpack();
    Map? page;
    for (final o in objects.values) {
      final d = o is Map ? o : const {};
      if (d['Type'] == const _Name('Catalog')) {
        page = _page(d['Pages'], {}, 0);
      }
    }
    if (page == null) throw const FormatException('no page');
    final box = nums(page['CropBox'] ?? page['MediaBox']);
    final b = box.length == 4 ? box : [0.0, 0.0, 612.0, 792.0];
    // our y goes downwards
    pen.g.m = [1, 0, 0, -1, -b[0], b[3]];
    final turn = ((get(page['Rotate']) as double? ?? 0).toInt() % 360);
    final w = b[2] - b[0], h = b[3] - b[1];
    if (turn == 90) pen.g.m = _times([0, 1, -1, 0, h, 0], pen.g.m);
    if (turn == 180) pen.g.m = _times([-1, 0, 0, -1, w, h], pen.g.m);
    if (turn == 270) pen.g.m = _times([0, -1, 1, 0, 0, w], pen.g.m);
    // the artboard is the "trim box"; bleed lies outside it
    var t = nums(page['TrimBox']);
    if (t.length != 4) t = b;
    Offset put(double x, double y) => Offset(
        pen.g.m[0] * x + pen.g.m[2] * y + pen.g.m[4],
        pen.g.m[1] * x + pen.g.m[3] * y + pen.g.m[5]);
    out.page = Rect.fromPoints(put(t[0], t[1]), put(t[2], t[3]));
    final c = get(page['Contents']);
    final all = StringBuffer();
    for (final part in c is List ? c : [c]) {
      final s = get(part);
      if (s is! _Stream) continue;
      final v = data(s);
      if (v == null) throw const FormatException('packing');
      all
        ..write(latin1.decode(v))
        ..write('\n');
    }
    _run(all.toString(), dict(page['Resources']));
    return out;
  }

  // ----- letters -----

  final _fonts = <Object, PdfFont?>{};
  List<double> _tm = [1, 0, 0, 1, 0, 0], _line = [1, 0, 0, 1, 0, 0];

  Uint8List? _bytes(Object? v) {
    final o = get(v);
    return o is _Stream ? data(o) : null;
  }

  PdfFont? _font(Object? ref) {
    if (ref == null) return null;
    final key = ref is _Ref ? ref.id : ref;
    if (_fonts.containsKey(key)) return _fonts[key];
    PdfFont? made;
    try {
      made = _makeFont(dict(ref));
    } catch (_) {}
    return _fonts[key] = made;
  }

  PdfFont? _makeFont(Map f) {
    String name(Object? v) {
      final o = get(v);
      return o is _Name ? o.v : '';
    }

    final widths = <int, double>{};
    if (name(f['Subtype']) == 'Type0') {
      final code = name(f['Encoding']);
      if (code != 'Identity-H' && code != 'Identity-V') return null;
      final kids = get(f['DescendantFonts']);
      if (kids is! List || kids.isEmpty) return null;
      final d = dict(kids.first);
      final w = get(d['W']);
      if (w is List) {
        for (var i = 0; i + 1 < w.length;) {
          final from = (get(w[i]) as double).toInt();
          final next = get(w[i + 1]);
          if (next is List) {
            for (var k = 0; k < next.length; k++) {
              widths[from + k] = get(next[k]) as double;
            }
            i += 2;
          } else {
            final to = math.min((next as double).toInt(), 65535);
            for (var c = from; c <= to; c++) {
              widths[c] = get(w[i + 2]) as double;
            }
            i += 3;
          }
        }
      }
      final desc = dict(d['FontDescriptor']);
      List<Ring>? Function(int)? draw;
      final glyf = _bytes(desc['FontFile2']);
      final other = _bytes(desc['FontFile3']) ?? glyf;
      final cff = other == null ? null : CffFont.read(other);
      if (cff != null) {
        draw = cff.byId;
      } else if (glyf != null) {
        draw = trueTypeById(glyf, _bytes(d['CIDToGIDMap']));
      }
      if (draw == null) return null;
      return PdfFont(
          wide: true,
          outline: draw,
          widths: widths,
          other: get(d['DW']) as double? ?? 1000);
    }
    final first = (get(f['FirstChar']) as double? ?? 0).toInt();
    final list = nums(f['Widths']);
    for (var i = 0; i < list.length; i++) {
      widths[first + i] = list[i];
    }
    // which glyph every code stands for
    List<String>? names;
    final code = get(f['Encoding']);
    final base = code is _Name ? code.v : name(dict(code)['BaseEncoding']);
    if (base.isNotEmpty) names = baseNames(base == 'MacRomanEncoding');
    final changes = get(dict(code)['Differences']);
    if (changes is List) {
      names ??= baseNames(false);
      var at = 0;
      for (final e in changes) {
        if (e is double) {
          at = e.toInt();
        } else if (e is _Name && at < 256) {
          names[at++] = e.v;
        }
      }
    }
    final desc = dict(f['FontDescriptor']);
    final glyf = _bytes(desc['FontFile2']);
    final other = _bytes(desc['FontFile3']) ?? glyf;
    final cff = other == null ? null : CffFont.read(other);
    List<Ring>? Function(int)? draw;
    if (cff != null) {
      draw = (c) => cff.byCode(c, names);
    } else if (glyf != null) {
      draw = trueTypeByCode(glyf, names);
    }
    if (draw == null) return null;
    return PdfFont(wide: false, outline: draw, widths: widths);
  }

  void _newLine(double x, double y) {
    _line = _times(_line, [1, 0, 0, 1, x, y]);
    _tm = [..._line];
  }

  void _shift(double x) => _tm = _times(_tm, [1, 0, 0, 1, x, 0]);

  /// Writes a string as curves. Letters that do not touch share one shape.
  void _show(Object? text) {
    if (text is! _Str) return;
    final g = pen.g, font = pen.g.font;
    if (font == null) {
      out.texts++;
      return;
    }
    final unseen = g.mode == 3 || g.mode == 7;
    final fill = g.mode % 4 == 0 || g.mode % 4 == 2 ? g.fill : null;
    final stroke = g.mode % 4 == 1 || g.mode % 4 == 2 ? g.stroke : null;
    final scale = math.sqrt((g.m[0] * g.m[3] - g.m[1] * g.m[2]).abs());
    final line = math.max(0.25, g.width) * scale;
    final paint = '$fill $stroke ${stroke == null ? 0 : line} ${g.fa} ${g.sa}';
    for (final glyph in font.read(text.bytes)) {
      if (!unseen && glyph.rings.isNotEmpty) {
        final m = _times(
            g.m, _times(_tm, [g.size * g.wide, 0, 0, g.size, 0, g.rise]));
        Offset at(Offset p) => Offset(m[0] * p.dx + m[2] * p.dy + m[4],
            m[1] * p.dx + m[3] * p.dy + m[5]);
        final subs = <Sub>[
          for (final ring in glyph.rings)
            if (ring.isNotEmpty)
              Sub(at(ring.first[0]))
                ..closed = true
                ..curves.addAll([
                  for (final c in ring) [at(c[1]), at(c[2]), at(c[3])]
                ])
        ];
        if (subs.isNotEmpty) _letter(subs, paint, fill, stroke, line);
      }
      _shift((glyph.advance * g.size +
              g.charSpace +
              (glyph.space ? g.wordSpace : 0)) *
          g.wide);
    }
    if (!font.complete) out.texts++;
  }

  // Letters of one text block share a shape (one layer) as long as their ink
  // does not cross; crossing letters in one shape would cut holes.
  final _bins = <(VPath, List<_Ink>)>[];
  String _binPaint = '';
  int _binEnd = 0;

  void _letter(
      List<Sub> subs, String paint, int? fill, int? stroke, double line) {
    if (fill == null && stroke == null) return;
    // other drawing or another colour came in between: keep the order
    if (paint != _binPaint || out.paths.length != _binEnd) _bins.clear();
    _binPaint = paint;
    final ink = _Ink(subs);
    for (final (path, inside) in _bins) {
      if (inside.any(ink.crosses)) continue;
      path.subs.addAll(subs);
      inside.add(ink);
      out.letters = true;
      _binEnd = out.paths.length;
      return;
    }
    if (out.paths.length >= 4000) return;
    final path = VPath([...subs], fill, stroke, line, pen.g.fa, pen.g.sa);
    out.paths.add(path);
    _bins.add((path, [ink]));
    _binEnd = out.paths.length;
    out.letters = true;
  }

  final _profiles = <Object, _Icc?>{};

  _Icc? _profile(Object? ref) {
    final key = ref is _Ref ? ref.id : ref ?? 0;
    if (_profiles.containsKey(key)) return _profiles[key];
    final b = _bytes(ref);
    return _profiles[key] = b == null ? null : _Icc.read(b);
  }

  void _run(String content, Map res) {
    final words = _Words(content);
    final args = <Object>[];
    double n(int back) {
      final i = args.length - back;
      return i >= 0 && args[i] is double ? args[i] as double : 0;
    }

    List<double> numbers() => [for (final a in args) if (a is double) a];
    while (true) {
      final v = words.next();
      if (v == null) break;
      if (v is! _Op) {
        args.add(v);
        continue;
      }
      final g = pen.g;
      switch (v.v) {
        case 'q':
          pen.save();
        case 'Q':
          pen.restore();
        case 'cm':
          pen.g.m = _times(g.m, [n(6), n(5), n(4), n(3), n(2), n(1)]);
        case 'm':
          pen.move(n(2), n(1));
        case 'l':
          pen.line(n(2), n(1));
        case 'c':
          pen.curve(n(6), n(5), n(4), n(3), n(2), n(1));
        case 'v':
          pen.curve(pen.raw.dx, pen.raw.dy, n(4), n(3), n(2), n(1));
        case 'y':
          pen.curve(n(4), n(3), n(2), n(1), n(2), n(1));
        case 'h':
          pen.close();
        case 're':
          pen.rect(n(4), n(3), n(2), n(1));
        case 'f' || 'F' || 'f*':
          pen.paint(fill: true);
        case 'S':
          pen.paint(stroke: true);
        case 's':
          pen.paint(stroke: true, close: true);
        case 'B' || 'B*':
          pen.paint(fill: true, stroke: true);
        case 'b' || 'b*':
          pen.paint(fill: true, stroke: true, close: true);
        case 'n':
          pen.paint();
        case 'BT':
          _bins.clear();
          _tm = [1, 0, 0, 1, 0, 0];
          _line = [1, 0, 0, 1, 0, 0];
        case 'Tf':
          if (args.length >= 2 && args[args.length - 2] is _Name) {
            final key = (args[args.length - 2] as _Name).v;
            g.font = _font(dict(res['Font'])[key]);
            g.size = n(1);
          }
        case 'Tc':
          g.charSpace = n(1);
        case 'Tw':
          g.wordSpace = n(1);
        case 'Tz':
          g.wide = n(1) / 100;
        case 'TL':
          g.leading = n(1);
        case 'Ts':
          g.rise = n(1);
        case 'Tr':
          g.mode = n(1).toInt();
        case 'Td':
          _newLine(n(2), n(1));
        case 'TD':
          g.leading = -n(1);
          _newLine(n(2), n(1));
        case 'Tm':
          _line = [n(6), n(5), n(4), n(3), n(2), n(1)];
          _tm = [..._line];
        case 'T*':
          _newLine(0, -g.leading);
        case 'Tj':
          if (args.isNotEmpty) _show(args.last);
        case "'" || '"':
          if (v.v == '"') {
            g.wordSpace = n(3);
            g.charSpace = n(2);
          }
          _newLine(0, -g.leading);
          if (args.isNotEmpty) _show(args.last);
        case 'TJ':
          if (args.isNotEmpty && args.last is List) {
            for (final e in args.last as List) {
              if (e is double) {
                _shift(-e / 1000 * g.size * g.wide);
              } else {
                _show(e);
              }
            }
          }
        case 'w':
          g.width = n(1);
        case 'g' || 'rg' || 'k':
          g.fill = _colour(numbers());
          g.fillTint = false;
          g.fillIcc = null;
        case 'G' || 'RG' || 'K':
          g.stroke = _colour(numbers());
          g.strokeTint = false;
          g.strokeIcc = null;
        case 'cs' || 'CS':
          var space = args.isNotEmpty ? args.last : null;
          if (space is _Name) {
            space = get(dict(res['ColorSpace'])[space.v]) ?? space;
          }
          final tint = space is List &&
              space.isNotEmpty &&
              (space.first == const _Name('Separation') ||
                  space.first == const _Name('DeviceN'));
          _Icc? icc;
          if (space is List &&
              space.length > 1 &&
              space.first == const _Name('ICCBased')) {
            icc = _profile(space[1]);
          }
          if (v.v == 'cs') {
            g.fillTint = tint;
            g.fillIcc = icc;
            g.fill = 0;
          } else {
            g.strokeTint = tint;
            g.strokeIcc = icc;
            g.stroke = 0;
          }
        case 'sc' || 'scn' || 'SC' || 'SCN':
          final fill = v.v.startsWith('s');
          var c = numbers();
          if (c.length == 1 && (fill ? g.fillTint : g.strokeTint)) {
            c = [1 - c[0]];
          }
          final icc = fill ? g.fillIcc : g.strokeIcc;
          final colour = c.isEmpty
              ? 0x888888
              : (c.length == 4 ? icc?.colour(c) : null) ?? _colour(c);
          fill ? g.fill = colour : g.stroke = colour;
        case 'gs':
          if (args.isNotEmpty && args.last is _Name) {
            final d =
                dict(dict(res['ExtGState'])[(args.last as _Name).v]);
            if (d['ca'] is double) g.fa = d['ca'] as double;
            if (d['CA'] is double) g.sa = d['CA'] as double;
          }
        case 'Do':
          if (args.isNotEmpty && args.last is _Name) {
            final o = get(dict(res['XObject'])[(args.last as _Name).v]);
            if (o is _Stream && o.dict['Subtype'] == const _Name('Form')) {
              final inside = data(o);
              if (inside != null && _forms < 2000) {
                _forms++;
                pen.save();
                final m = nums(o.dict['Matrix']);
                if (m.length == 6) pen.g.m = _times(pen.g.m, m);
                final depth = pen.stack.length;
                if (depth < 30) {
                  _run(latin1.decode(inside),
                      o.dict['Resources'] == null ? res : dict(o.dict['Resources']));
                }
                while (pen.stack.length > depth) {
                  pen.restore();
                }
                pen.restore();
              }
            } else {
              out.pictures++;
            }
          }
        case 'sh':
          out.pictures++;
        case 'BI':
          // a small picture written inside the page: jump over it
          final end = RegExp(r'\sEI(?=\s|$)')
              .firstMatch(content.substring(words.i));
          words.i = end == null ? content.length : words.i + end.end;
          out.pictures++;
      }
      args.clear();
    }
  }
}

// ---------- EPS ----------

class _Proc {
  _Proc(this.items);
  final List<Object> items;
}

/// A small part of PostScript: enough for ordinary drawn EPS files.
Drawing _eps(String text) {
  final out = Drawing();
  final pen = _Pen(out);
  pen.g.m = [1, 0, 0, -1, 0, 0];
  final bounds = RegExp(r'%%(?:HiRes)?BoundingBox:[ \t]*'
          r'(-?[\d.]+)[ \t]+(-?[\d.]+)[ \t]+(-?[\d.]+)[ \t]+(-?[\d.]+)')
      .firstMatch(text);
  if (bounds != null) {
    final v = [for (var i = 1; i <= 4; i++) double.parse(bounds[i]!)];
    out.page = Rect.fromLTRB(v[0], -v[3], v[2], -v[1]);
  }
  // Illustrator files keep their drawing after the set-up parts
  if (text.contains('Adobe Illustrator')) {
    var setup = text.indexOf('%%EndPageSetup');
    if (setup < 0) setup = text.indexOf('%%EndSetup');
    if (setup >= 0) {
      final end = text.indexOf('%%PageTrailer', setup);
      text = text.substring(setup, end < 0 ? text.length : end);
    }
  }
  // photo and gradient data is raw text that must not be read as commands
  text = text.replaceAllMapped(
      RegExp(r'%%Begin(Binary|Data)\b[\s\S]*?%%End(Binary|Data)'), (_) {
    out.pictures++;
    return '';
  });
  text = text
      .split(RegExp(r'\r\n|\r|\n'))
      .where((l) =>
          !l.endsWith('~>') && (l.length < 60 || l.contains(' ')))
      .join('\n');
  final words = _Words(text);
  final stack = <Object>[];
  final names = <String, Object>{};
  var steps = 0;

  double pop() {
    final v = stack.isEmpty ? 0.0 : stack.removeLast();
    return v is double ? v : 0;
  }

  List<double> take(int n) => List.generate(n, (_) => pop()).reversed.toList();

  Object? read([int depth = 0]) {
    final v = words.next();
    if (v is _Op && v.v == '{' && depth < 40) {
      final items = <Object>[];
      while (true) {
        final e = read(depth + 1);
        if (e == null || (e is _Op && e.v == '}')) break;
        items.add(e);
      }
      return _Proc(items);
    }
    return v;
  }

  void run(Object v, int depth) {
    if (++steps > 2000000) throw const FormatException('too large');
    if (v is! _Op) {
      stack.add(v);
      return;
    }
    final own = names[v.v];
    if (own != null) {
      if (own is _Proc) {
        if (depth < 40) {
          for (final e in own.items) {
            run(e, depth + 1);
          }
        }
      } else if (own is _Op) {
        if (depth < 40) run(own, depth + 1);
      } else {
        stack.add(own);
      }
      return;
    }
    final g = pen.g;
    switch (v.v) {
      case 'def':
        if (stack.length >= 2) {
          final value = stack.removeLast(), key = stack.removeLast();
          if (key is _Name) names[key.v] = value;
        }
      case 'bind' || '[' || ']':
        break;
      case 'load':
        if (stack.isNotEmpty && stack.last is _Name) {
          final k = (stack.removeLast() as _Name).v;
          stack.add(names[k] ?? _Op(k));
        }
      case 'exch':
        if (stack.length >= 2) {
          final a = stack.removeLast(), b = stack.removeLast();
          stack..add(a)..add(b);
        }
      case 'pop':
        if (stack.isNotEmpty) stack.removeLast();
      case 'dup':
        if (stack.isNotEmpty) stack.add(stack.last);
      case 'add' || 'sub' || 'mul' || 'div':
        final a = take(2);
        stack.add(switch (v.v) {
          'add' => a[0] + a[1],
          'sub' => a[0] - a[1],
          'mul' => a[0] * a[1],
          _ => a[1] == 0 ? 0.0 : a[0] / a[1],
        });
      case 'neg':
        stack.add(-pop());
      case 'newpath':
        pen.subs = [];
      case 'moveto' || 'm':
        final a = take(2);
        pen.move(a[0], a[1]);
      case 'lineto' || 'l' || 'L':
        final a = take(2);
        pen.line(a[0], a[1]);
      case 'rmoveto':
        final a = take(2);
        pen.move(pen.raw.dx + a[0], pen.raw.dy + a[1]);
      case 'rlineto':
        final a = take(2);
        pen.line(pen.raw.dx + a[0], pen.raw.dy + a[1]);
      case 'curveto' || 'c' || 'C':
        final a = take(6);
        pen.curve(a[0], a[1], a[2], a[3], a[4], a[5]);
      case 'rcurveto':
        final a = take(6), p = pen.raw;
        pen.curve(p.dx + a[0], p.dy + a[1], p.dx + a[2], p.dy + a[3],
            p.dx + a[4], p.dy + a[5]);
      case 'v' || 'V':
        final a = take(4);
        pen.curve(pen.raw.dx, pen.raw.dy, a[0], a[1], a[2], a[3]);
      case 'y' || 'Y':
        final a = take(4);
        pen.curve(a[0], a[1], a[2], a[3], a[2], a[3]);
      case 'closepath' || 'h' || 'H':
        pen.close();
      // the short names Illustrator writes into its EPS files
      case 'mo':
        final a = take(2);
        pen.move(a[0], a[1]);
      case 'li':
        final a = take(2);
        pen.line(a[0], a[1]);
      case 'cv':
        final a = take(6);
        pen.curve(a[0], a[1], a[2], a[3], a[4], a[5]);
      case 'cp':
        pen.close();
      case 'ef':
        pen.paint(fill: true);
      case '@':
        pen.paint(stroke: true);
      case 'np' || 'clp' || 'eclp' || 'clip' || 'eoclip':
        pen.subs = [];
      case 'cmyk':
        g.fill = g.stroke = _colour(take(4));
      case 'rgb':
        g.fill = g.stroke = _colour(take(3));
      case 'gry':
        g.fill = g.stroke = _colour(take(1));
      case 'lw':
        g.width = pop();
      case 'fill' || 'eofill' || 'F':
        pen.paint(fill: true);
      case 'f':
        pen.paint(fill: true, close: true);
      case 'stroke' || 'S':
        pen.paint(stroke: true);
      case 's':
        pen.paint(stroke: true, close: true);
      case 'B':
        pen.paint(fill: true, stroke: true);
      case 'b':
        pen.paint(fill: true, stroke: true, close: true);
      case 'n' || 'N':
        pen.paint();
      case 'rectfill' || 'rectstroke':
        final a = take(4);
        pen.subs = [];
        pen.rect(a[0], a[1], a[2], a[3]);
        pen.paint(fill: v.v == 'rectfill', stroke: v.v == 'rectstroke');
      case 'gsave':
        // the path is kept, so "gsave fill grestore stroke" works
        pen.save();
        stack.add(_Saved([...pen.subs]));
      case 'grestore':
        pen.restore();
        final at = stack.lastIndexWhere((e) => e is _Saved);
        if (at >= 0) pen.subs = (stack.removeAt(at) as _Saved).subs;
      case 'translate':
        final a = take(2);
        g.m = _times(g.m, [1, 0, 0, 1, a[0], a[1]]);
      case 'scale':
        final a = take(2);
        g.m = _times(g.m, [a[0], 0, 0, a[1], 0, 0]);
      case 'rotate':
        final a = pop() * math.pi / 180;
        g.m = _times(
            g.m, [math.cos(a), math.sin(a), -math.sin(a), math.cos(a), 0, 0]);
      case 'concat' || 'ct':
        final top = stack.isNotEmpty && stack.last is List
            ? stack.last as List
            : stack;
        final list = top.whereType<double>().toList();
        if (list.length >= 6) {
          g.m = _times(g.m, list.sublist(list.length - 6));
        }
        stack.clear();
      case 'setlinewidth' || 'w':
        g.width = pop();
      case 'setgray':
        g.fill = g.stroke = _colour(take(1));
      case 'setrgbcolor':
        g.fill = g.stroke = _colour(take(3));
      case 'setcmykcolor':
        g.fill = g.stroke = _colour(take(4));
      case 'g':
        g.fill = _colour(take(1));
      case 'G':
        g.stroke = _colour(take(1));
      case 'k':
        g.fill = _colour(take(4));
      case 'K':
        g.stroke = _colour(take(4));
      case 'shfill':
        out.pictures++;
        stack.clear();
      case 'show' || 'ashow' || 'xshow':
        out.texts++;
        stack.clear();
      case 'image' || 'colorimage' || 'imagemask':
        // picture data follows as raw text; stop here
        out.pictures++;
        words.i = text.length;
      default:
        stack.clear();
    }
  }

  while (true) {
    final v = read();
    if (v == null) break;
    run(v, 0);
  }
  return out;
}

class _Saved {
  _Saved(this.subs);
  final List<Sub> subs;
}
