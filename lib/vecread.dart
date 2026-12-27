// VECREAD FILE V1: reads the drawing out of PDF, AI and simple EPS files.
// Paths and their colours are read. Text and photos are only counted.
import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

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
  int texts = 0, pictures = 0;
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
  _State copy() => _State()
    ..m = [...m]
    ..fill = fill
    ..stroke = stroke
    ..width = width
    ..fa = fa
    ..sa = sa
    ..fillTint = fillTint
    ..strokeTint = strokeTint;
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

/// Grey, RGB or CMYK numbers.
int _colour(List<double> v) {
  if (v.length >= 4) {
    final k = 1 - v[v.length - 1];
    final a = v.length - 4;
    return _rgb((1 - v[a]) * k, (1 - v[a + 1]) * k, (1 - v[a + 2]) * k);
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
      return s.substring(from, math.max(from, math.min(i - 1, s.length)));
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
      i = end < 0 ? s.length : end + 1;
      return '';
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
        case 'w':
          g.width = n(1);
        case 'g' || 'rg' || 'k':
          g.fill = _colour(numbers());
          g.fillTint = false;
        case 'G' || 'RG' || 'K':
          g.stroke = _colour(numbers());
          g.strokeTint = false;
        case 'cs' || 'CS':
          var space = args.isNotEmpty ? args.last : null;
          if (space is _Name) {
            space = get(dict(res['ColorSpace'])[space.v]) ?? space;
          }
          final tint = space is List &&
              space.isNotEmpty &&
              (space.first == const _Name('Separation') ||
                  space.first == const _Name('DeviceN'));
          if (v.v == 'cs') {
            g.fillTint = tint;
            g.fill = 0;
          } else {
            g.strokeTint = tint;
            g.stroke = 0;
          }
        case 'sc' || 'scn' || 'SC' || 'SCN':
          final fill = v.v.startsWith('s');
          var c = numbers();
          if (c.length == 1 && (fill ? g.fillTint : g.strokeTint)) {
            c = [1 - c[0]];
          }
          final colour = c.isEmpty ? 0x888888 : _colour(c);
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
        case 'BT':
          out.texts++;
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
  // old AI files keep their drawing after the set-up part
  final setup = text.indexOf('%%EndSetup');
  if (setup >= 0 && text.contains('Adobe Illustrator')) {
    text = text.substring(setup);
  }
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
      case 'concat':
        final list = stack.whereType<double>().toList();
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
