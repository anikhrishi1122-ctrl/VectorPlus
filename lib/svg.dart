// SVG FILE V1: bring an SVG drawing in as editable shapes
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'editor.dart';

final _num = RegExp(r'[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?');
List<double> _nums(String? s) =>
    [for (final m in _num.allMatches(s ?? '')) double.parse(m[0]!)];

Color _color(String v, double opacity) {
  v = v.trim().toLowerCase();
  const names = {
    'black': 0x000000, 'white': 0xffffff, 'red': 0xff0000,
    'green': 0x008000, 'blue': 0x0000ff, 'yellow': 0xffff00,
    'orange': 0xffa500, 'gray': 0x808080, 'grey': 0x808080,
  };
  var rgb = names[v] ?? 0x888888; // gradients and unknown names: grey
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

/// Returns null when no file was picked.
Future<List<Shape>?> importSvg(double width, double height) async {
  final file = await openFile();
  if (file == null) return null;
  final text = utf8
      .decode(await file.readAsBytes(), allowMalformed: true)
      .replaceAll(RegExp(r'<!--[\s\S]*?-->'), '');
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
  final found = <(Path, Map<String, String>, double)>[];
  var hidden = 0;
  for (final t in tags.allMatches(text)) {
    final end = t[1] == '/', empty = t[4] == '/';
    final name = t[2]!;
    if (const ['defs', 'clipPath', 'mask', 'pattern', 'symbol']
        .contains(name)) {
      if (!empty) hidden += end ? -1 : 1;
      continue;
    }
    if (end) {
      if ((name == 'g' || name == 'svg') && stack.length > 1) {
        stack.removeLast();
      }
      continue;
    }
    final a = {
      for (final m in attr.allMatches(t[3]!)) m[1]!: m[2] ?? m[3] ?? ''
    };
    final style = {
      ...stack.last.$1,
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
    path = path.transform(Float64List.fromList([
      m[0], m[1], 0, 0, m[2], m[3], 0, 0, //
      0, 0, 1, 0, m[4], m[5], 0, 1
    ]));
    found.add((path, style, math.sqrt((m[0] * m[3] - m[1] * m[2]).abs())));
  }
  if (found.isEmpty) return [];
  final all = found
      .map((f) => f.$1.getBounds())
      .reduce((a, b) => a.expandToInclude(b));
  if (all.longestSide <= 0) return [];
  final k = math.min(width, height) * 0.8 / all.longestSide;
  final move = Offset(width / 2, height / 2) - all.center * k;

  final out = <Shape>[];
  for (final (path, style, scale) in found) {
    final opacity = double.tryParse(style['opacity'] ?? '') ?? 1;
    final fill = _color(style['fill'] ?? 'black',
        double.tryParse(style['fill-opacity'] ?? '') ?? 1);
    final line = _color(style['stroke'] ?? 'none',
        double.tryParse(style['stroke-opacity'] ?? '') ?? 1);
    final sw = _nums(style['stroke-width']);
    final width = line.a == 0 ? 0.0 : (sw.isEmpty ? 1 : sw[0]) * scale * k;
    final parts = <Shape>[];
    for (final c in path.computeMetrics()) {
      final n = (c.length * k / 3).ceil().clamp(8, 600);
      final points = [
        for (var i = 0; i <= n; i++)
          c.getTangentForOffset(c.length * i / n)!.position * k + move
      ];
      final open = !c.isClosed && fill.a == 0;
      parts.add(Shape(open ? 'pencil' : 'poly', points, open ? line : fill,
          stroke: line, width: width, opacity: opacity));
    }
    if (parts.length < 2 || fill.a == 0) {
      out.addAll(parts);
    } else {
      // several outlines in one path: keep the holes
      final b = combinePaths(parts, 3).getBounds();
      out.add(Shape('combo', [b.topLeft, b.bottomRight], fill,
          stroke: line,
          width: width,
          opacity: opacity,
          kids: parts,
          op: 3,
          source: b));
    }
  }
  return out;
}
