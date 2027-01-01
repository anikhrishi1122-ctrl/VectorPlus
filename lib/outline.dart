// OUTLINE FILE V3: turn a text into editable curves.
// The text is first drawn exactly as the app shows it (so joined Bangla
// letters stay correct), then the edges of that drawing become curves.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'editor.dart';
import 'export.dart' show fontFiles;
import 'fontfile.dart';
import 'textfx.dart';

typedef _Anchor = ({Offset p, Offset i, Offset o});
typedef _Curve = (Offset, Offset, Offset, Offset);

/// One letter piece: its outer edge first, then its holes.
class _Piece {
  _Piece(this.rings, this.color);
  final List<List<_Anchor>> rings;
  final int color;
}

// ---------- edges of the drawing ----------

/// Closed edges around the solid pixels (marching squares).
/// Outer edges have a positive area, holes a negative one.
List<List<Offset>> _edges(Uint8List rgba, int width, int height) {
  final w = width + 2, h = height + 2; // one empty pixel all around
  int alpha(int x, int y) =>
      x < 1 || y < 1 || x > width || y > height
          ? 0
          : rgba[((y - 1) * width + x - 1) * 4 + 3];
  const half = 127.5;
  final next = <int, int>{};
  final at = <int, Offset>{};
  for (var y = 0; y < h - 1; y++) {
    for (var x = 0; x < w - 1; x++) {
      final a = alpha(x, y),
          b = alpha(x + 1, y),
          c = alpha(x + 1, y + 1),
          d = alpha(x, y + 1);
      final code = (a > half ? 1 : 0) |
          (b > half ? 2 : 0) |
          (c > half ? 4 : 0) |
          (d > half ? 8 : 0);
      if (code == 0 || code == 15) continue;
      double mix(int p, int q) => (half - p) / (q - p);
      // the four sides of this cell: top, right, bottom, left
      int side(int n) {
        final int key;
        final Offset point;
        if (n == 0) {
          key = (y * w + x) * 2;
          point = Offset(x + mix(a, b), y.toDouble());
        } else if (n == 1) {
          key = (y * w + x + 1) * 2 + 1;
          point = Offset(x + 1.0, y + mix(b, c));
        } else if (n == 2) {
          key = ((y + 1) * w + x) * 2;
          point = Offset(x + mix(d, c), y + 1.0);
        } else {
          key = (y * w + x) * 2 + 1;
          point = Offset(x.toDouble(), y + mix(a, d));
        }
        at[key] = point;
        return key;
      }

      void link(int from, int to) => next[side(from)] = side(to);
      const t = 0, r = 1, btm = 2, l = 3;
      switch (code) {
        case 1:
          link(t, l);
        case 2:
          link(r, t);
        case 3:
          link(r, l);
        case 4:
          link(btm, r);
        case 5:
          link(t, l);
          link(btm, r);
        case 6:
          link(btm, t);
        case 7:
          link(btm, l);
        case 8:
          link(l, btm);
        case 9:
          link(t, btm);
        case 10:
          link(r, t);
          link(l, btm);
        case 11:
          link(r, btm);
        case 12:
          link(l, r);
        case 13:
          link(t, r);
        case 14:
          link(l, t);
      }
    }
  }
  final loops = <List<Offset>>[];
  while (next.isNotEmpty) {
    var key = next.keys.first;
    final loop = <Offset>[];
    while (next.containsKey(key)) {
      loop.add(at[key]!);
      key = next.remove(key)!;
    }
    if (loop.length > 5) loops.add(loop);
  }
  return loops;
}

double _area(List<Offset> p) {
  var sum = 0.0;
  for (var i = 0; i < p.length; i++) {
    final a = p[i], b = p[(i + 1) % p.length];
    sum += a.dx * b.dy - b.dx * a.dy;
  }
  return sum / 2;
}

bool _inside(Offset q, List<Offset> p) {
  var yes = false;
  for (var i = 0, j = p.length - 1; i < p.length; j = i++) {
    if ((p[i].dy > q.dy) != (p[j].dy > q.dy) &&
        q.dx <
            (p[j].dx - p[i].dx) * (q.dy - p[i].dy) / (p[j].dy - p[i].dy) +
                p[i].dx) {
      yes = !yes;
    }
  }
  return yes;
}

// ---------- smooth curves through the edge ----------

/// Same edge with points about 1.5 pixels apart.
List<Offset> _even(List<Offset> p) {
  final out = <Offset>[p.first];
  for (var i = 1; i < p.length; i++) {
    if ((p[i] - out.last).distance >= 1.5) out.add(p[i]);
  }
  return out;
}

Offset _unit(Offset v) => v.distance == 0 ? const Offset(1, 0) : v / v.distance;
double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;

/// Places where the edge turns sharply.
List<int> _cornersOf(List<Offset> p) {
  final n = p.length;
  final k = math.min(4, n ~/ 4);
  if (k < 1) return [];
  final turns = [
    for (var i = 0; i < n; i++)
      math.acos(_dot(_unit(p[i] - p[(i - k + n) % n]),
              _unit(p[(i + k) % n] - p[i]))
          .clamp(-1.0, 1.0))
  ];
  final order = [
    for (var i = 0; i < n; i++)
      if (turns[i] > 0.75) i
  ]..sort((a, b) => turns[b].compareTo(turns[a]));
  final out = <int>[];
  for (final i in order) {
    if (out.every((j) {
      final d = (i - j).abs();
      return math.min(d, n - d) > k;
    })) {
      out.add(i);
    }
  }
  return out..sort();
}

Offset _bez(_Curve c, double t) {
  final u = 1 - t;
  return c.$1 * (u * u * u) +
      c.$2 * (3 * u * u * t) +
      c.$3 * (3 * u * t * t) +
      c.$4 * (t * t * t);
}

/// Fits curves to the points (Schneider's method).
/// [t1] and [t2] are the directions leaving the two ends.
void _fit(List<Offset> d, Offset t1, Offset t2, List<_Curve> out, int depth) {
  final a = d.first, b = d.last;
  final reach = (b - a).distance / 3;
  _Curve curve = (a, a + t1 * reach, b + t2 * reach, b);
  if (d.length < 3) {
    out.add(curve);
    return;
  }
  final u = <double>[0];
  for (var i = 1; i < d.length; i++) {
    u.add(u.last + (d[i] - d[i - 1]).distance);
  }
  for (var i = 0; i < u.length; i++) {
    u[i] /= u.last;
  }
  var worst = 0.0;
  var split = d.length ~/ 2;
  for (var round = 0; round < 4; round++) {
    var c00 = 0.0, c01 = 0.0, c11 = 0.0, x0 = 0.0, x1 = 0.0;
    for (var i = 0; i < d.length; i++) {
      final t = u[i], s = 1 - t;
      final a1 = t1 * (3 * s * s * t), a2 = t2 * (3 * s * t * t);
      final rest = d[i] -
          a * (s * s * s + 3 * s * s * t) -
          b * (t * t * t + 3 * s * t * t);
      c00 += _dot(a1, a1);
      c01 += _dot(a1, a2);
      c11 += _dot(a2, a2);
      x0 += _dot(a1, rest);
      x1 += _dot(a2, rest);
    }
    final det = c00 * c11 - c01 * c01;
    var l = det.abs() < 1e-9 ? reach : (x0 * c11 - x1 * c01) / det;
    var r = det.abs() < 1e-9 ? reach : (c00 * x1 - c01 * x0) / det;
    // wild handles make loops: use simple ones instead
    if (l < 1e-3 || r < 1e-3 || l > reach * 6 || r > reach * 6) {
      l = r = reach;
    }
    curve = (a, a + t1 * l, b + t2 * r, b);
    worst = 0;
    for (var i = 1; i < d.length - 1; i++) {
      final away = (_bez(curve, u[i]) - d[i]).distance;
      if (away > worst) {
        worst = away;
        split = i;
      }
    }
    if (worst <= 1.2) break;
    // move each point's place on the curve closer (Newton)
    for (var i = 1; i < d.length - 1; i++) {
      final t = u[i], s = 1 - t;
      final q = _bez(curve, t) - d[i];
      final q1 = (curve.$2 - curve.$1) * (3 * s * s) +
          (curve.$3 - curve.$2) * (6 * s * t) +
          (curve.$4 - curve.$3) * (3 * t * t);
      final q2 = (curve.$3 - curve.$2 * 2 + curve.$1) * (6 * s) +
          (curve.$4 - curve.$3 * 2 + curve.$2) * (6 * t);
      final bottom = _dot(q1, q1) + _dot(q, q2);
      if (bottom.abs() > 1e-9) u[i] = (t - _dot(q, q1) / bottom).clamp(0.0, 1.0);
    }
  }
  if (worst <= 1.2 || depth > 12) {
    out.add(curve);
    return;
  }
  split = split.clamp(1, d.length - 2);
  final mid = _unit(d[split - 1] - d[split + 1]);
  _fit(d.sublist(0, split + 1), t1, mid, out, depth + 1);
  _fit(d.sublist(split), -mid, t2, out, depth + 1);
}

/// Cuts one curve into two halves that look the same.
List<_Curve> _halves(_Curve c) {
  Offset m(Offset a, Offset b) => (a + b) / 2;
  final a = m(c.$1, c.$2), b = m(c.$2, c.$3), d = m(c.$3, c.$4);
  final e = m(a, b), f = m(b, d), g = m(e, f);
  return [(c.$1, a, e, g), (g, f, d, c.$4)];
}

/// One closed edge as points with handles.
List<_Anchor> _smooth(List<Offset> raw) {
  var p = _even(raw);
  if (p.length < 6) p = raw;
  final n = p.length;
  final sharp = _cornersOf(p).toSet();
  // soften the pixel steps, but leave corners alone
  p = [
    for (var i = 0; i < n; i++)
      sharp.contains(i)
          ? p[i]
          : (p[(i - 1 + n) % n] + p[i] * 2 + p[(i + 1) % n]) / 4
  ];
  final cuts = sharp.toList()..sort();
  if (cuts.length < 2) {
    final from = cuts.isEmpty ? 0 : cuts.first;
    cuts.add((from + n ~/ 2) % n);
    cuts.sort();
  }
  final curves = <_Curve>[];
  for (var c = 0; c < cuts.length; c++) {
    final from = cuts[c];
    var to = cuts[(c + 1) % cuts.length];
    if (to <= from) to += n;
    final run = [for (var i = from; i <= to; i++) p[i % n]];
    final step = math.min(3, run.length - 1);
    Offset across(int i) => _unit(p[(i + 3) % n] - p[(i - 3 + n) % n]);
    final t1 =
        sharp.contains(from) ? _unit(run[step] - run.first) : across(from);
    final end = to % n;
    final t2 = sharp.contains(end)
        ? _unit(run[run.length - 1 - step] - run.last)
        : -across(end);
    _fit(run, t1, t2, curves, 0);
  }
  // a shape needs three points so that it can be edited
  while (curves.length < 3) {
    var long = 0;
    for (var i = 1; i < curves.length; i++) {
      if ((curves[i].$4 - curves[i].$1).distance >
          (curves[long].$4 - curves[long].$1).distance) {
        long = i;
      }
    }
    curves.replaceRange(long, long + 1, _halves(curves[long]));
  }
  return [
    for (var i = 0; i < curves.length; i++)
      (
        p: curves[i].$1,
        i: curves[(i - 1 + curves.length) % curves.length].$3,
        o: curves[i].$2
      )
  ];
}

// ---------- all letters ----------

/// Gives, from left to right, each letter's outer edge and its curves
/// (outer edge first, then the holes).
(List<List<Offset>>, List<List<List<_Anchor>>>) _trace(
    (Uint8List, int, int) job) {
  final (rgba, width, height) = job;
  final loops = [
    for (final loop in _edges(rgba, width, height))
      if (_area(loop).abs() > 10) (loop, _area(loop))
  ]..sort((a, b) => a.$2.abs().compareTo(b.$2.abs()));
  final outers = [
    for (final l in loops)
      if (l.$2 > 0) l
  ];
  final holes = <int, List<List<Offset>>>{};
  for (final (loop, size) in loops) {
    if (size > 0) continue;
    // the smallest outer edge around the hole owns it
    final owner = outers.indexWhere(
        (o) => o.$2 > size.abs() && _inside(loop.first, o.$1));
    if (owner != -1) (holes[owner] ??= []).add(loop);
  }
  final left = [for (final o in outers) o.$1.map((p) => p.dx).reduce(math.min)];
  final order = [for (var i = 0; i < outers.length; i++) i]
    ..sort((a, b) => left[a].compareTo(left[b]));
  return (
    [for (final i in order) outers[i].$1],
    [
      for (final i in order)
        [
          _smooth(outers[i].$1),
          for (final h in holes[i] ?? const <List<Offset>>[]) _smooth(h)
        ]
    ]
  );
}

// ---------- exact letters from the font file ----------

final _fonts = <String, FontFile?>{};

Future<FontFile?> _fontFor(Shape s) async {
  // the phone's own font cannot be read; joined fonts swap letter forms
  if (s.font.isEmpty || joinedFonts.contains(s.font)) return null;
  final files = fontFiles[s.font] ?? const <String>[];
  String? file;
  for (final f in files) {
    if (f.contains('-Bold') == s.bold && f.contains('-Italic') == s.italic) {
      file = f;
    }
  }
  final mine = myFonts[s.font];
  // a variable font (one file) still has its ordinary weight
  if (file == null && !s.bold && !s.italic && files.isNotEmpty) {
    file = files.first;
  }
  if (file == null && (mine == null || s.bold || s.italic)) return null;
  final key = file ?? 'mine:${s.font}:${mine!.length}';
  if (!_fonts.containsKey(key)) {
    final Uint8List bytes;
    if (file == null) {
      bytes = base64Decode(mine!);
    } else {
      final data = await rootBundle.load('fonts/$file');
      bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }
    _fonts[key] = FontFile.read(bytes);
  }
  final font = _fonts[key];
  if (font?.weight != null && font!.weight != (s.bold ? 700 : 400)) return null;
  return font;
}

/// English letters and all digits need no joining, so the font's own curves
/// can be used. Null means: trace the drawing instead (Bangla and others).
Future<List<_Piece>?> _exact(Shape s) async {
  if (s.bent || s.deco.warp != 0) return null;
  final simple = s.text.runes.every((r) =>
      r == 10 ||
      (r >= 32 && r < 0x250) ||
      (r >= 0x2010 && r <= 0x2027) ||
      (r >= 0x09E6 && r <= 0x09F3));
  // these pairs are drawn as one joined letter
  if (!simple || RegExp('f[filj]').hasMatch(s.text)) return null;
  final font = await _fontFor(s);
  if (font == null) return null;
  if (s.underline || s.strike) return null;
  final painter = s.textPainter;
  final lines = painter.computeLineMetrics();
  final scale = s.size / font.unitsPerEm;
  final out = <_Piece>[];
  var i = 0, word = -1;
  var inWord = false;
  for (final letter in lettersOf(s.text)) {
    final from = i;
    i += letter.length;
    final blank = letter.trim().isEmpty;
    if (!blank && !inWord) word++;
    inWord = !blank;
    if (blank) continue;
    // letters with separate accent marks are left to the tracing
    if (letter.runes.length != 1) return null;
    final glyph = font.glyphOf(letter.runes.first);
    final boxes = painter.getBoxesForSelection(
        TextSelection(baseOffset: from, extentOffset: i));
    if (glyph == 0 || boxes.isEmpty || lines.isEmpty) return null;
    final box = boxes.first.toRect();
    final line = lines.firstWhere(
        (l) => box.center.dy < l.baseline + l.descent,
        orElse: () => lines.last);
    final gap = s.spacing + (s.fx.kern[_letterNumber(s.text, from)] ?? 0);
    final start = s.points[0] + Offset(box.left + gap / 2, line.baseline);
    Offset place(Offset p) => start + Offset(p.dx, -p.dy) * scale;
    final rings = <List<_Anchor>>[];
    for (var ring in font.glyph(glyph)) {
      if (ring.isEmpty) continue;
      // a shape needs three points so that it can be edited
      while (ring.length < 3) {
        ring = [
          for (final c in ring)
            for (final h in _halves((c[0], c[1], c[2], c[3])))
              [h.$1, h.$2, h.$3, h.$4]
        ];
      }
      rings.add([
        for (var n = 0; n < ring.length; n++)
          (
            p: place(ring[n][0]),
            i: place(ring[(n - 1 + ring.length) % ring.length][2]),
            o: place(ring[n][1])
          )
      ]);
    }
    if (rings.isNotEmpty) {
      out.add(_Piece(rings, s.fx.words[word] ?? s.color.toARGB32()));
    }
  }
  return out.isEmpty ? null : out;
}

int _letterNumber(String text, int at) =>
    lettersOf(text.substring(0, at)).length;

// ---------- text to shapes ----------

/// Returns the new shapes, back layer first. Empty when nothing was found.
Future<List<Shape>> outlineText(Shape s, int group) async {
  // draw the letters alone: no turn, shadow, outlines or see-through
  final wordColours = {
    for (final e in s.fx.words.entries) e.key: e.value | 0xFF000000
  };
  final plain = s.copy(
      angle: 0,
      opacity: 1,
      outline: 0,
      shadow: 0,
      blur: 0,
      blurStyle: 0,
      blend: 0,
      color: s.color.withAlpha(255),
      noGradient: true,
      noPicture: true,
      fx: TextFx(words: wordColours, kern: s.fx.kern),
      deco: s.deco.copy(pattern: 0));

  Future<List<_Piece>> traced() async {
    final box = plain.box;
    final area = box.inflate(s.size * 0.6 +
        (s.deco.warp != 0 || s.bent ? box.longestSide * 0.4 : 0));
    // big letters in the drawing give smooth curves; keep memory small
    var k = 260 / s.size;
    k = math.min(k, 3000 / area.longestSide);
    k = math.min(k, math.sqrt(4000000 / (area.width * area.height)));
    final width = (area.width * k).ceil(), height = (area.height * k).ceil();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(k);
    canvas.translate(-area.left, -area.top);
    ArtPainter(const [], -1).drawShape(canvas, plain);
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final data =
        await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    image.dispose();
    picture.dispose();
    if (data == null) return <_Piece>[];
    final rgba = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);

    // the slow part runs in the background, so the screen stays alive
    final (outers, rings) = await compute(_trace, (rgba, width, height));

    /// The colour of the drawing next to this edge (for coloured words).
    int colourAt(List<Offset> loop) {
      final choices = {plain.color.toARGB32(), ...wordColours.values};
      if (choices.length == 1) return s.color.toARGB32();
      final votes = <int, int>{};
      for (var i = 0; i < loop.length; i += math.max(1, loop.length ~/ 40)) {
        final x = loop[i].dx.floor() - 1, y = loop[i].dy.floor() - 1;
        for (final (dx, dy) in const [(0, 0), (1, 0), (0, 1), (1, 1)]) {
          final px = x + dx, py = y + dy;
          if (px < 0 || py < 0 || px >= width || py >= height) continue;
          final o = (py * width + px) * 4;
          if (rgba[o + 3] < 200) continue;
          int far(int c) =>
              (((c >> 16) & 255) - rgba[o]).abs() +
              (((c >> 8) & 255) - rgba[o + 1]).abs() +
              ((c & 255) - rgba[o + 2]).abs();
          final near = choices.reduce((a, b) => far(a) <= far(b) ? a : b);
          votes[near] = (votes[near] ?? 0) + 1;
        }
      }
      if (votes.isEmpty) return s.color.toARGB32();
      final won = votes.keys.reduce((a, b) => votes[a]! >= votes[b]! ? a : b);
      return won == plain.color.toARGB32() ? s.color.toARGB32() : won;
    }

    // drawing pixels back to page places
    Offset place(Offset p) => area.topLeft + (p - const Offset(0.5, 0.5)) / k;
    return [
      for (var i = 0; i < outers.length; i++)
        _Piece([
          for (final ring in rings[i])
            [
              for (final a in ring)
                (p: place(a.p), i: place(a.i), o: place(a.o))
            ]
        ], colourAt(outers[i]))
    ];
  }

  var pieces =
      (s.color2 == null ? await _exact(plain) : null) ?? await traced();
  if (pieces.isEmpty) return [];
  // one gradient over the whole text needs one single shape
  if (s.color2 != null && wordColours.isEmpty) {
    pieces = [
      _Piece([for (final piece in pieces) ...piece.rings], s.color.toARGB32())
    ];
  }

  final centre = s.box.center;
  Shape make(_Piece piece, Color fill, Color stroke, double line,
      {bool gradient = false, bool shadow = false}) {
    final points = <Offset>[];
    final breaks = <int>[];
    for (final r in piece.rings) {
      if (points.isNotEmpty) breaks.add(points.length ~/ 3);
      for (final a in r) {
        points.addAll([a.p, a.i, a.o]);
      }
    }
    final flat = Shape('pen', points, fill,
        closed: true,
        breaks: breaks,
        color2: gradient ? s.color2 : null,
        stops: gradient ? s.stops : const [],
        turnColor: s.turnColor,
        radial: s.radial,
        stroke: stroke,
        width: line,
        side: line > 0 ? 2 : 0, // outside, like a text outline
        opacity: s.opacity,
        blend: s.blend,
        shadow: shadow ? s.shadow : 0,
        blur: shadow ? s.blur : 0,
        blurStyle: s.blurStyle,
        blurAmount: s.blurAmount,
        group: group);
    // turned texts: every piece turns around the middle of the old text
    final c = flat.box.center;
    return flat.shift(turn(c, centre, s.angle) - c).copy(angle: s.angle);
  }

  // more outlines become copies behind the letters, widest at the back
  final layers = <(double, Color)>[];
  var reach = s.outline;
  for (final r in s.fx.rings) {
    reach += r.$1;
    layers.add((reach, Color(r.$2)));
  }
  return [
    for (var n = layers.length - 1; n >= 0; n--)
      for (final piece in pieces)
        make(piece, layers[n].$2, layers[n].$2, layers[n].$1,
            shadow: n == layers.length - 1),
    for (final piece in pieces)
      make(
          piece,
          Color(piece.color),
          s.stroke,
          s.outline,
          gradient: !s.fx.words.values.contains(piece.color),
          shadow: layers.isEmpty),
  ];
}
