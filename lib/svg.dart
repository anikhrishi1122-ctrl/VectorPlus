// SVG FILE V3: bring an SVG drawing in as editable shapes, text and gradients
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'editor.dart';
import 'lang.dart';
import 'vecread.dart';

final _num = RegExp(r'[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?');
List<double> _nums(String? s) =>
    [for (final m in _num.allMatches(s ?? '')) double.parse(m[0]!)];

// -- gradient sums (pure) --
/// Colour stops moved along by [from] + offset * [size], then cut to 0..1.
List<(double, int)> fitStops(
    List<(double, int)> stops, double from, double size) {
  final moved = <(double, int)>[];
  var last = 0.0;
  for (final (at, colour) in stops) {
    // SVG never lets a stop go back
    last = math.max(last, at.clamp(0.0, 1.0));
    moved.add((from + last * size, colour));
  }
  if (moved.isEmpty) return moved;
  int colourAt(double x) {
    if (x <= moved.first.$1) return moved.first.$2;
    for (var i = 1; i < moved.length; i++) {
      final (b, cb) = moved[i];
      if (x > b) continue;
      final (a, ca) = moved[i - 1];
      if (b - a < 1e-9) return cb;
      final t = (x - a) / (b - a);
      var mixed = 0;
      for (var shift = 0; shift < 32; shift += 8) {
        final p = (ca >> shift) & 255, q = (cb >> shift) & 255;
        mixed |= (p + (q - p) * t).round() << shift;
      }
      return mixed;
    }
    return moved.last.$2;
  }

  return [
    (0.0, colourAt(0)),
    for (final e in moved)
      if (e.$1 > 0 && e.$1 < 1) e,
    (1.0, colourAt(1)),
  ];
}

/// Where a straight gradient runs once the matrix [m] has bent it: its angle,
/// where it starts and how long it is, across the stripes of colour.
(double, double, double, double) gradientLine(
    double x1, double y1, double x2, double y2, List<double> m) {
  final sx = m[0] * x1 + m[2] * y1 + m[4], sy = m[1] * x1 + m[3] * y1 + m[5];
  final dx = x2 - x1, dy = y2 - y1;
  // the stripes are square to (dx, dy) before the matrix
  final tx = m[0] * -dy + m[2] * dx, ty = m[1] * -dy + m[3] * dx;
  var nx = ty, ny = -tx;
  final size = math.sqrt(nx * nx + ny * ny);
  if (size < 1e-12) return (0, sx, sy, 0);
  nx /= size;
  ny /= size;
  var long = (m[0] * dx + m[2] * dy) * nx + (m[1] * dx + m[3] * dy) * ny;
  if (long < 0) {
    long = -long;
    nx = -nx;
    ny = -ny;
  }
  return (math.atan2(ny, nx), sx, sy, long);
}

/// The letters of XML text: &amp; &#x995; and friends.
String unescapeXml(String text) => text.replaceAllMapped(
        RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|[a-z]+);'), (m) {
      final v = m[1]!;
      if (v.startsWith('#')) {
        final n = v.startsWith('#x')
            ? int.tryParse(v.substring(2), radix: 16)
            : int.tryParse(v.substring(1));
        return n == null || n > 0x10FFFF ? m[0]! : String.fromCharCode(n);
      }
      const names = {
        'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'", //
        'nbsp': ' ',
      };
      return names[v] ?? m[0]!;
    });
// -- end gradient sums --

class _Gradient {
  _Gradient(this.radial, this.values, this.stops);
  final bool radial;
  final Map<String, String> values;
  final List<(double, int)> stops;
}

/// One line of an SVG text.
class _Words {
  _Words(this.x, this.y, this.style);
  final double x, y;
  final Map<String, String> style;
  final text = StringBuffer();
}

/// Every gradient of the file, wherever it is written.
Map<String, _Gradient> _gradients(
    String text, RegExp attr, Map<String, Map<String, String>> classes) {
  Map<String, String> read(String s) => {
        for (final m in attr.allMatches(s)) m[1]!: m[2] ?? m[3] ?? ''
      };
  final raw = <String, (bool, Map<String, String>, String)>{};
  for (final g in RegExp(
          r'<(linear|radial)Gradient\b([^>]*?)(?:/>|>([\s\S]*?)</\1Gradient>)')
      .allMatches(text)) {
    final a = read(g[2]!);
    final id = a['id'];
    if (id != null) raw[id] = (g[1] == 'radial', a, g[3] ?? '');
  }
  final out = <String, _Gradient>{};
  for (final entry in raw.entries) {
    var (radial, values, inner) = entry.value;
    // a gradient may borrow colours and places from another one
    var next = values['href'] ?? values['xlink:href'];
    final seen = {entry.key};
    while (next != null && next.startsWith('#') && seen.add(next.substring(1))) {
      final other = raw[next.substring(1)];
      if (other == null) break;
      values = {...other.$2, ...values};
      if (!inner.contains('<stop')) inner = other.$3;
      next = other.$2['href'] ?? other.$2['xlink:href'];
    }
    final stops = <(double, int)>[];
    for (final m in RegExp(r'<stop\b([^>]*?)/?>').allMatches(inner)) {
      final a = read(m[1]!);
      final st = {
        ...a,
        for (final c in (a['class'] ?? '').split(' ')) ...?classes['.$c'],
        ..._css(a['style']),
      };
      final colour = _color(st['stop-color'] ?? 'black',
          double.tryParse(st['stop-opacity'] ?? '') ?? 1);
      stops.add((_part(a['offset'], 0), colour.toARGB32()));
    }
    if (stops.isNotEmpty) out[entry.key] = _Gradient(radial, values, stops);
  }
  return out;
}

/// "50%" or "0.5"
double _part(String? v, double missing) {
  final n = _nums(v);
  if (n.isEmpty) return missing;
  return v!.trim().endsWith('%') ? n[0] / 100 : n[0];
}

_Gradient? _gradientOf(String? paint, Map<String, _Gradient> all) {
  final m = RegExp(r'''url\(\s*['"]?#([^'")\s]+)''').firstMatch(paint ?? '');
  return m == null ? null : all[m[1]];
}

/// [x] painted with [g]. [bounds] is the shape in the file, [m] and [k] bring
/// it to the page, [move] places it.
Shape _paintWith(Shape x, _Gradient g, Rect bounds, _M m, double k,
    Offset move, double view) {
  final boxUnits = g.values['gradientUnits'] != 'userSpaceOnUse';
  var all = m;
  if (boxUnits) {
    all = _times(all,
        [bounds.width, 0, 0, bounds.height, bounds.left, bounds.top]);
  }
  all = _transformOf(g.values['gradientTransform'], all);
  double at(String key, double missing) {
    final v = g.values[key];
    if (boxUnits || v == null) {
      return boxUnits ? _part(v, missing) : missing * view;
    }
    return v.trim().endsWith('%') ? _part(v, 0) * view : _part(v, 0);
  }

  final r = x.box;
  List<(double, int)> stops;
  var angle = 0.0;
  if (g.radial) {
    final far =
        at('r', 0.5) * math.sqrt((all[0] * all[3] - all[1] * all[2]).abs()) * k;
    stops = fitStops(
        g.stops, 0, far / math.max(1.0, r.shortestSide * 0.7));
  } else {
    final (a, sx, sy, long) = gradientLine(
        at('x1', 0), at('y1', 0), at('x2', 1), at('y2', 0), all);
    angle = a;
    final from = Offset(sx, sy) * k + move;
    final way = Offset.fromDirection(a);
    final width = math.max(1.0, r.width);
    final d = from - r.center;
    stops = fitStops(g.stops, (d.dx * way.dx + d.dy * way.dy) / width + 0.5,
        long * k / width);
  }
  // a see-through fill makes every colour of the gradient see-through
  stops = [
    for (final (p, c) in stops)
      (p, Color(c).withValues(alpha: Color(c).a * x.color.a).toARGB32())
  ];
  return x.copy(
      color: Color(stops.first.$2),
      color2: Color(stops.last.$2),
      radial: g.radial,
      turnColor: angle * 180 / math.pi % 360,
      stops: [for (final (p, c) in stops) ...[p, c.toDouble()]]);
}

/// The font of the app that the file asks for; else the phone's own.
String _fontOf(String? families) {
  String plain(String s) =>
      s.replaceAll(RegExp(r'''['"\s_-]'''), '').toLowerCase();
  for (final wanted in (families ?? '').split(',')) {
    for (final name in [...myFonts.keys, ...builtInFonts.keys]) {
      if (name.isNotEmpty && plain(name) == plain(wanted)) return name;
    }
  }
  return '';
}

/// One line of words as a text shape.
Shape? _textShape(_Words w, _M m, double k, Offset move) {
  final text = w.text.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty) return null;
  final style = w.style;
  final scale = math.sqrt((m[0] * m[3] - m[1] * m[2]).abs()) * k;
  final sizes = _nums(style['font-size']);
  final size = (sizes.isEmpty ? 16.0 : sizes[0]) * scale;
  if (size <= 0) return null;
  final gaps = _nums(style['letter-spacing']);
  final edge = _color(style['stroke'] ?? 'none',
      double.tryParse(style['stroke-opacity'] ?? '') ?? 1);
  final sw = _nums(style['stroke-width']);
  final weight = style['font-weight'] ?? '';
  final shape = Shape(
      'text',
      [Offset.zero],
      _color(style['fill'] ?? 'black',
          double.tryParse(style['fill-opacity'] ?? '') ?? 1),
      text: text,
      size: size,
      font: _fontOf(style['font-family']),
      bold: weight.startsWith('bold') || (int.tryParse(weight) ?? 0) >= 600,
      italic: style['font-style'] == 'italic',
      spacing: gaps.isEmpty ? 0 : gaps[0] * scale,
      stroke: edge,
      outline: edge.a == 0 ? 0 : (sw.isEmpty ? 1 : sw[0]) * scale / 2,
      opacity: double.tryParse(style['opacity'] ?? '') ?? 1);
  final painter = shape.textPainter;
  final across = switch (style['text-anchor']) {
    'middle' => painter.width / 2,
    'end' => painter.width,
    _ => 0.0,
  };
  final down =
      painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
  final start = Offset(m[0] * w.x + m[2] * w.y + m[4],
              m[1] * w.x + m[3] * w.y + m[5]) *
          k +
      move;
  final angle = math.atan2(m[1], m[0]);
  final half = Offset(painter.width / 2, painter.height / 2);
  final toMiddle = half - Offset(across, down);
  final middle = start +
      Offset(toMiddle.dx * math.cos(angle) - toMiddle.dy * math.sin(angle),
          toMiddle.dx * math.sin(angle) + toMiddle.dy * math.cos(angle));
  return shape.copy(points: [middle - half], angle: angle);
}

Color _color(String v, double opacity) {
  v = v.trim().toLowerCase();
  const names = {
    'black': 0x000000, 'white': 0xffffff, 'red': 0xff0000,
    'green': 0x008000, 'blue': 0x0000ff, 'yellow': 0xffff00,
    'orange': 0xffa500, 'gray': 0x808080, 'grey': 0x808080,
  };
  var rgb = names[v] ?? 0x888888; // unknown names and patterns: grey
  if (v == 'none' || v == 'transparent') return const Color(0x00000000);
  if (v.startsWith('#')) {
    var h = v.substring(1);
    if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
    rgb = int.tryParse(h, radix: 16) ?? rgb;
  } else if (v.startsWith('rgb')) {
    final n = _nums(v);
    if (n.length >= 3) {
      rgb = (n[0].toInt() << 16) | (n[1].toInt() << 8) | n[2].toInt();
    }
  }
  return Color(0xff000000 | rgb).withValues(alpha: opacity.clamp(0.0, 1.0));
}

Path _pathData(String d) {
  final path = Path();
  var i = 0;
  var cmd = '';
  var p = Offset.zero, first = Offset.zero, ctrl = Offset.zero;
  final skip = RegExp(r'[\s,]*');
  void space() => i = skip.matchAsPrefix(d, i)!.end;
  double read() {
    space();
    final m = _num.matchAsPrefix(d, i);
    if (m == null) throw const FormatException('path');
    i = m.end;
    return double.parse(m[0]!);
  }

  bool flag() {
    space();
    return d[i++] == '1';
  }

  while (true) {
    space();
    if (i >= d.length) break;
    if (RegExp('[A-Za-z]').hasMatch(d[i])) cmd = d[i++];
    final base = cmd == cmd.toLowerCase() ? p : Offset.zero;
    Offset point() => Offset(read(), read()) + base;
    final c = cmd.toUpperCase();
    var keep = false;
    if (c == 'Z') {
      path.close();
      p = first;
      cmd = '';
    } else if (c == 'M') {
      p = first = point();
      path.moveTo(p.dx, p.dy);
      cmd = cmd == 'm' ? 'l' : 'L';
    } else if (c == 'L' || c == 'H' || c == 'V') {
      p = c == 'L'
          ? point()
          : c == 'H'
              ? Offset(read() + base.dx, p.dy)
              : Offset(p.dx, read() + base.dy);
      path.lineTo(p.dx, p.dy);
    } else if (c == 'C' || c == 'S') {
      final a = c == 'C' ? point() : p * 2 - ctrl;
      final b = point(), e = point();
      path.cubicTo(a.dx, a.dy, b.dx, b.dy, e.dx, e.dy);
      ctrl = b;
      p = e;
      keep = true;
    } else if (c == 'Q' || c == 'T') {
      final a = c == 'Q' ? point() : p * 2 - ctrl;
      final e = point();
      path.quadraticBezierTo(a.dx, a.dy, e.dx, e.dy);
      ctrl = a;
      p = e;
      keep = true;
    } else if (c == 'A') {
      final radius = Radius.elliptical(read(), read());
      final turn = read();
      final large = flag(), sweep = flag();
      p = point();
      path.arcToPoint(p,
          radius: radius,
          rotation: turn,
          largeArc: large,
          clockwise: sweep);
    } else {
      break;
    }
    if (!keep) ctrl = p;
  }
  return path;
}

/// a b c d e f, as in SVG
typedef _M = List<double>;

_M _times(_M m, _M n) => [
      m[0] * n[0] + m[2] * n[1],
      m[1] * n[0] + m[3] * n[1],
      m[0] * n[2] + m[2] * n[3],
      m[1] * n[2] + m[3] * n[3],
      m[0] * n[4] + m[2] * n[5] + m[4],
      m[1] * n[4] + m[3] * n[5] + m[5],
    ];

_M _transformOf(String? text, _M m) {
  for (final t in RegExp(r'(\w+)\s*\(([^)]*)\)').allMatches(text ?? '')) {
    final n = _nums(t[2]);
    if (n.isEmpty) continue;
    if (t[1] == 'matrix' && n.length == 6) m = _times(m, n);
    if (t[1] == 'translate') {
      m = _times(m, [1, 0, 0, 1, n[0], n.length > 1 ? n[1] : 0]);
    }
    if (t[1] == 'scale') {
      m = _times(m, [n[0], 0, 0, n.length > 1 ? n[1] : n[0], 0, 0]);
    }
    if (t[1] == 'rotate') {
      final a = n[0] * math.pi / 180;
      final x = n.length > 2 ? n[1] : 0.0, y = n.length > 2 ? n[2] : 0.0;
      for (final step in [
        [1.0, 0.0, 0.0, 1.0, x, y],
        [math.cos(a), math.sin(a), -math.sin(a), math.cos(a), 0.0, 0.0],
        [1.0, 0.0, 0.0, 1.0, -x, -y],
      ]) {
        m = _times(m, step);
      }
    }
  }
  return m;
}

Map<String, String> _css(String? text) => {
      for (final part in (text ?? '').split(';'))
        if (part.contains(':'))
          part.split(':')[0].trim(): part.split(':')[1].trim()
    };

/// What could not be brought in with the last file.
String importNote = '';

/// An AI, PDF or EPS file as a whole new design: the page has the size of the
/// file's artboard and everything stands where it stood there.
(double, double, List<Shape>) openArtboard(Uint8List bytes) {
  importNote = '';
  if (!looksLikeVector(bytes)) return _svgArtboard(bytes);
  final drawing = readVector(bytes);
  final page = drawing.page;
  if (page == null || page.width <= 0 || page.height <= 0) {
    throw const FormatException('no page');
  }
  // the app counts 300 pixels to an inch, these files 72 points
  var k = drawing.pixels ? 1.0 : 300 / 72;
  k = math.min(k, 16000 / page.longestSide);
  final width = math.max(16.0, (page.width * k).roundToDouble());
  final height = math.max(16.0, (page.height * k).roundToDouble());
  return (width, height, _shapes(drawing, k, -page.topLeft * k));
}

/// PDF, AI and EPS drawings become Pen shapes with their real curves.
List<Shape> _fromVector(Uint8List bytes, double width, double height) {
  final drawing = readVector(bytes);
  final points = [
    for (final p in drawing.paths)
      for (final s in p.subs) ...[s.start, for (final c in s.curves) ...c]
  ];
  var all = Rect.zero;
  if (points.isNotEmpty) {
    all = Rect.fromPoints(points.first, points.first);
    for (final p in points) {
      all = Rect.fromLTRB(math.min(all.left, p.dx), math.min(all.top, p.dy),
          math.max(all.right, p.dx), math.max(all.bottom, p.dy));
    }
  }
  if (all.longestSide <= 0) {
    _shapes(drawing, 1, Offset.zero); // still says what was left out
    return [];
  }
  final k = math.min(width, height) * 0.8 / all.longestSide;
  return _shapes(drawing, k, Offset(width / 2, height / 2) - all.center * k);
}

/// The paths of a drawing, made [k] times bigger and moved by [move].
List<Shape> _shapes(Drawing drawing, double k, Offset move) {
  final lost = [
    if (drawing.texts > 0)
      both('some text (its font could not be read)',
          'কিছু লেখা (ফন্ট পড়া যায়নি)'),
    if (drawing.pictures > 0) both('photos or effects', 'ছবি বা ইফেক্ট'),
  ];
  if (lost.isNotEmpty) {
    importNote = '${both('Not imported', 'আসেনি')}: ${lost.join(', ')}';
  } else if (drawing.letters) {
    importNote = both('Text came in as shapes, with the same look',
        'লেখা একই চেহারায় shape হয়ে এসেছে');
  }
  Offset at(Offset p) => p * k + move;

  /// Anchor, handle in, handle out for every point of one subpath.
  List<Offset> anchors(Sub s, bool closed) {
    final out = <Offset>[at(s.start), at(s.start), at(s.start)];
    for (final c in s.curves) {
      out[out.length - 1] = at(c[0]);
      out.addAll([at(c[2]), at(c[1]), at(c[2])]);
    }
    // a closed edge that ends on its start needs that point only once
    if (closed && out.length > 6 && (out[out.length - 3] - out[0]).distance < 0.01) {
      out[1] = out[out.length - 2];
      out.removeRange(out.length - 3, out.length);
    }
    return out;
  }

  final made = <Shape>[];
  const none = Color(0x00000000);
  Shape pen(List<Sub> subs, bool closed, Color fill, Color stroke,
      double line) {
    final list = <Offset>[];
    final breaks = <int>[];
    for (final s in subs) {
      if (list.isNotEmpty) breaks.add(list.length ~/ 3);
      list.addAll(anchors(s, closed));
    }
    return Shape('pen', list, fill,
        closed: closed, breaks: breaks, stroke: stroke, width: line);
  }

  for (final p in drawing.paths) {
    final fill = p.fill == null
        ? none
        : Color(0xFF000000 | p.fill!).withValues(alpha: p.fillAlpha);
    final stroke = p.stroke == null
        ? none
        : Color(0xFF000000 | p.stroke!).withValues(alpha: p.strokeAlpha);
    final line = p.stroke == null ? 0.0 : p.width * k;
    final shut = p.subs.every((s) => s.closed);
    if (p.fill != null) {
      made.add(pen(p.subs, true, fill, stroke, shut ? line : 0));
    }
    if (p.stroke != null && (p.fill == null || !shut)) {
      for (final s in p.subs) {
        made.add(pen([s], s.closed, none, stroke, line));
      }
    }
  }
  return made;
}

/// Returns null when no file was picked.
Future<List<Shape>?> importSvg(double width, double height) async {
  importNote = '';
  final file = await openFile();
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  if (looksLikeVector(bytes)) return _fromVector(bytes, width, height);
  return _fromSvg(_svgText(bytes), width, height);
}

String _svgText(Uint8List bytes) => utf8
    .decode(bytes, allowMalformed: true)
    .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');

/// An SVG file as a whole new design, with the page size written in the file.
(double, double, List<Shape>) _svgArtboard(Uint8List bytes) {
  final text = _svgText(bytes);
  final root = RegExp(r'<svg\b[^>]*>').firstMatch(text)?[0];
  if (root == null) throw const FormatException('not svg');
  var box = _nums(
      RegExp(r'''viewBox\s*=\s*[\"']([^\"']*)''').firstMatch(root)?[1]);
  if (box.length != 4) {
    double side(String name) {
      final n = _nums(RegExp('\\s$name\\s*=\\s*["\']([^"\'%]*)["\']')
          .firstMatch(root)?[1]);
      return n.isEmpty ? 1080 : n[0];
    }

    box = [0, 0, side('width'), side('height')];
  }
  final page = Rect.fromLTWH(box[0], box[1], box[2], box[3]);
  if (page.width <= 0 || page.height <= 0) {
    throw const FormatException('no page');
  }
  final k = math.min(1.0, 16000 / page.longestSide);
  final width = math.max(16.0, (page.width * k).roundToDouble());
  final height = math.max(16.0, (page.height * k).roundToDouble());
  return (width, height, _fromSvg(text, width, height, page));
}

/// [page]: everything stays where it stands on that page. Without it the
/// drawing is put in the middle, at 80% of the size.
List<Shape> _fromSvg(String text, double width, double height, [Rect? page]) {
  final classes = <String, Map<String, String>>{};
  for (final r in RegExp(r'([^{}<>]+)\{([^}]*)\}').allMatches(text)) {
    for (final name in r[1]!.split(',')) {
      (classes[name.trim()] ??= {}).addAll(_css(r[2]));
    }
  }
  final tags = RegExp(
      r'''<(/?)([\w:-]+)((?:"[^"]*"|'[^']*'|[^>"'])*?)(/?)>''');
  final attr = RegExp(r'''([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''');
  final stack = <(Map<String, String>, _M)>[
    (<String, String>{}, <double>[1, 0, 0, 1, 0, 0])
  ];
  // outlines and lines of words, kept in the order of the file
  final found = <(Path?, _Words?, Map<String, String>, _M, Rect)>[];
  final gradients = _gradients(text, attr, classes);
  var hidden = 0;
  // inside <text>: its styles, the line being read and where reading stopped
  final inText = <Map<String, String>>[];
  _Words? words;
  _M textMatrix = [1, 0, 0, 1, 0, 0];
  var readTo = 0;
  void take(int upTo) {
    if (words != null && upTo > readTo) {
      words!.text.write(unescapeXml(text
          .substring(readTo, upTo)
          .replaceAll('<![CDATA[', '')
          .replaceAll(']]>', '')));
    }
  }

  void line(Map<String, String> a, Map<String, String> style) {
    double place(String key, String shift, double old) {
      final n = _nums(a[key]);
      var v = n.isEmpty ? old : n[0];
      final d = _nums(a[shift]);
      if (d.isNotEmpty) {
        final size = _nums(style['font-size']);
        v += a[shift]!.trim().endsWith('em')
            ? d[0] * (size.isEmpty ? 16 : size[0])
            : d[0];
      }
      return v;
    }

    final next = _Words(place('x', 'dx', words?.x ?? 0),
        place('y', 'dy', words?.y ?? 0), style);
    words = next;
    found.add((null, next, style, textMatrix, Rect.zero));
  }
  for (final t in tags.allMatches(text)) {
    final end = t[1] == '/', empty = t[4] == '/';
    final name = t[2]!;
    if (inText.isNotEmpty) {
      take(t.start);
      readTo = t.end;
    }
    if (const ['defs', 'clipPath', 'mask', 'pattern', 'symbol']
        .contains(name)) {
      if (!empty) hidden += end ? -1 : 1;
      continue;
    }
    if (end) {
      if (inText.isNotEmpty && (name == 'text' || name == 'tspan')) {
        inText.removeLast();
        if (inText.isEmpty) words = null;
        continue;
      }
      if ((name == 'g' || name == 'svg') && stack.length > 1) {
        stack.removeLast();
      }
      continue;
    }
    final a = {
      for (final m in attr.allMatches(t[3]!)) m[1]!: m[2] ?? m[3] ?? ''
    };
    final style = {
      // a tspan takes after the text around it
      ...inText.isNotEmpty ? inText.last : stack.last.$1,
      ...a,
      for (final c in (a['class'] ?? '').split(' ')) ...?classes['.$c'],
      ..._css(a['style']),
    };
    final m = _transformOf(a['transform'], stack.last.$2);
    if ((name == 'g' || name == 'svg') && !empty) {
      stack.add((style..remove('transform'), m));
      continue;
    }
    if (hidden > 0 || style['display'] == 'none') continue;
    if (name == 'text' && !empty) {
      textMatrix = m;
      inText
        ..clear()
        ..add(style);
      words = null;
      readTo = t.end;
      line(a, style);
      continue;
    }
    if (name == 'tspan' && inText.isNotEmpty) {
      if (empty) continue;
      // a tspan with its own place starts a new line of words
      // and so does one that holds the first words, to keep its look
      if (a.containsKey('x') ||
          a.containsKey('y') ||
          a.containsKey('dy') ||
          words!.text.toString().trim().isEmpty) {
        line(a, style);
      }
      inText.add(style);
      continue;
    }
    double v(String k) {
      final n = _nums(a[k]);
      return n.isEmpty ? 0 : n[0];
    }

    var path = Path();
    if (name == 'path') {
      try {
        path = _pathData(a['d'] ?? '');
      } catch (_) {
        continue;
      }
    } else if (name == 'rect') {
      path.addRRect(RRect.fromRectXY(
          Rect.fromLTWH(v('x'), v('y'), v('width'), v('height')),
          v('rx'),
          v('ry') == 0 ? v('rx') : v('ry')));
    } else if (name == 'circle' || name == 'ellipse') {
      final rx = name == 'circle' ? v('r') : v('rx');
      final ry = name == 'circle' ? v('r') : v('ry');
      path.addOval(Rect.fromCenter(
          center: Offset(v('cx'), v('cy')), width: rx * 2, height: ry * 2));
    } else if (name == 'line') {
      path.moveTo(v('x1'), v('y1'));
      path.lineTo(v('x2'), v('y2'));
    } else if (name == 'polygon' || name == 'polyline') {
      final n = _nums(a['points']);
      path.addPolygon(
          [for (var i = 0; i + 1 < n.length; i += 2) Offset(n[i], n[i + 1])],
          name == 'polygon');
    } else {
      continue;
    }
    final local = path.getBounds(); // as written, for gradients
    path = path.transform(Float64List.fromList([
      m[0], m[1], 0, 0, m[2], m[3], 0, 0, //
      0, 0, 1, 0, m[4], m[5], 0, 1
    ]));
    found.add((path, null, style, m, local));
  }
  found.removeWhere(
      (f) => f.$2 != null && f.$2!.text.toString().trim().isEmpty);
  if (found.isEmpty) return [];
  // the page of the file, for gradients written in percent
  final root = RegExp(r'<svg\b[^>]*>').firstMatch(text)?[0] ?? '';
  final box = _nums(RegExp(r'''viewBox\s*=\s*["']([^"']*)''').firstMatch(root)?[1]);
  final view = box.length == 4 ? math.max(box[2], box[3]) : math.max(width, height);
  // words have no outline to measure yet, so their place is estimated
  Rect boundsOf((Path?, _Words?, Map<String, String>, _M, Rect) f) {
    final w = f.$2;
    if (w == null) return f.$1!.getBounds();
    final m = f.$4;
    final n = _nums(f.$3['font-size']);
    final size = n.isEmpty ? 16.0 : n[0];
    final long = size * 0.55 * w.text.toString().trim().length;
    final left = w.x -
        switch (f.$3['text-anchor']) {
          'middle' => long / 2,
          'end' => long,
          _ => 0.0,
        };
    final points = [
      for (final p in [
        Offset(left, w.y - size),
        Offset(left + long, w.y - size),
        Offset(left, w.y + size * 0.3),
        Offset(left + long, w.y + size * 0.3),
      ])
        Offset(m[0] * p.dx + m[2] * p.dy + m[4],
            m[1] * p.dx + m[3] * p.dy + m[5])
    ];
    return points
        .map((p) => Rect.fromPoints(p, p))
        .reduce((a, b) => a.expandToInclude(b));
  }

  final all =
      found.map(boundsOf).reduce((a, b) => a.expandToInclude(b));
  if (all.longestSide <= 0) return [];
  final k = page == null
      ? math.min(width, height) * 0.8 / all.longestSide
      : width / page.width;
  final move = page == null
      ? Offset(width / 2, height / 2) - all.center * k
      : -page.topLeft * k;

  final out = <Shape>[];
  for (final (path, wording, style, m, local) in found) {
    if (wording != null) {
      final made = _textShape(wording, m, k, move);
      if (made == null) continue;
      final g = _gradientOf(style['fill'], gradients);
      // the gradient is measured on the box of the words
      final r = made.box;
      out.add(g == null
          ? made
          : _paintWith(
              made,
              g,
              g.values['gradientUnits'] == 'userSpaceOnUse'
                  ? r
                  : Rect.fromLTWH(0, 0, r.width, r.height),
              g.values['gradientUnits'] == 'userSpaceOnUse'
                  ? m
                  : [1 / k, 0, 0, 1 / k, (r.left - move.dx) / k,
                      (r.top - move.dy) / k],
              k,
              move,
              view));
      continue;
    }
    final scale = math.sqrt((m[0] * m[3] - m[1] * m[2]).abs());
    // the outline as it is written, for gradients
    final g = _gradientOf(style['fill'], gradients);
    final opacity = double.tryParse(style['opacity'] ?? '') ?? 1;
    final fill = _color(style['fill'] ?? 'black',
        double.tryParse(style['fill-opacity'] ?? '') ?? 1);
    final line = _color(style['stroke'] ?? 'none',
        double.tryParse(style['stroke-opacity'] ?? '') ?? 1);
    final sw = _nums(style['stroke-width']);
    final width = line.a == 0 ? 0.0 : (sw.isEmpty ? 1 : sw[0]) * scale * k;
    final parts = <Shape>[];
    for (final c in path!.computeMetrics()) {
      final n = (c.length * k / 3).ceil().clamp(8, 600);
      final points = [
        for (var i = 0; i <= n; i++)
          c.getTangentForOffset(c.length * i / n)!.position * k + move
      ];
      final open = !c.isClosed && fill.a == 0;
      parts.add(Shape(open ? 'pencil' : 'poly', points, open ? line : fill,
          stroke: line, width: width, opacity: opacity));
    }
    Shape painted(Shape x) => g == null || x.isLine || fill.a == 0
        ? x
        : _paintWith(x, g, local, m, k, move, view);
    if (parts.length < 2 || fill.a == 0) {
      out.addAll(parts.map(painted));
    } else {
      // several outlines in one path: keep the holes
      final b = combinePaths(parts, 3).getBounds();
      out.add(painted(Shape('combo', [b.topLeft, b.bottomRight], fill,
          stroke: line,
          width: width,
          opacity: opacity,
          kids: parts,
          op: 3,
          source: b)));
    }
  }
  return out;
}
