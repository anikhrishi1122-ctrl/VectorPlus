// SUGGEST V1
// Colours that read well: text against what is behind it, and a background
// against the text that lies on it.
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'editor.dart';

/// [onText]: the colours were found in text; otherwise in the background.
typedef Around = ({List<int> found, bool onText});

/// What the colour of shape [at] has to stand apart from. -1: a new shape.
Future<Around> coloursAround(List<Shape> shapes, int at, Size page) async {
  final chosen = at < 0 || at >= shapes.length ? null : shapes[at];
  if (chosen != null && chosen.type != 'text') {
    // text lying on this shape decides
    final words = <int>{
      for (final s in shapes.skip(at + 1))
        if (s.type == 'text' &&
            !s.hidden &&
            chosen.visual.contains(s.visual.center))
          s.color.toARGB32() | 0xFF000000
    };
    if (words.isNotEmpty) return (found: words.take(3).toList(), onText: true);
  }
  final behind = chosen == null ? shapes : shapes.sublist(0, at);
  final area = (chosen?.visual ?? Offset.zero & page)
      .intersect(Offset.zero & page);
  return (found: await _sample(behind, page, area), onText: false);
}

/// The most common colours of the drawn page inside [area].
Future<List<int>> _sample(List<Shape> shapes, Size page, Rect area) async {
  const white = [0xFFFFFFFF];
  if (area.width <= 0 || area.height <= 0) return white;
  final k = math.min(1.0, 240 / page.longestSide);
  final w = math.max(1, (page.width * k).round());
  final h = math.max(1, (page.height * k).round());
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(k);
  ArtPainter(shapes, -1).paint(canvas, page);
  final picture = recorder.endRecording();
  final image = await picture.toImage(w, h);
  final data = await image.toByteData();
  image.dispose();
  picture.dispose();
  if (data == null) return white;
  final count = <int, int>{};
  final sum = <int, List<int>>{};
  for (var i = 0; i < 16; i++) {
    for (var j = 0; j < 16; j++) {
      final x = ((area.left + area.width * (i + 0.5) / 16) * k)
          .floor()
          .clamp(0, w - 1);
      final y = ((area.top + area.height * (j + 0.5) / 16) * k)
          .floor()
          .clamp(0, h - 1);
      final p = (y * w + x) * 4;
      final r = data.getUint8(p),
          g = data.getUint8(p + 1),
          b = data.getUint8(p + 2);
      // colours that look nearly the same are counted together
      final key = (r >> 5) << 6 | (g >> 5) << 3 | b >> 5;
      count[key] = (count[key] ?? 0) + 1;
      final total = sum.putIfAbsent(key, () => [0, 0, 0]);
      total[0] += r;
      total[1] += g;
      total[2] += b;
    }
  }
  final keys = count.keys.toList()
    ..sort((a, b) => count[b]!.compareTo(count[a]!));
  return [
    for (final (n, key) in keys.take(3).indexed)
      if (n == 0 || count[key]! >= 26) // at least a tenth of the area
        0xFF000000 |
            (sum[key]![0] ~/ count[key]!) << 16 |
            (sum[key]![1] ~/ count[key]!) << 8 |
            (sum[key]![2] ~/ count[key]!)
  ];
}

/// How clearly two colours can be told apart: 1 (not at all) to 21.
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// Up to eight colours, the clearest against all of [against] first.
List<int> suggestColours(List<int> against) {
  if (against.isEmpty) return const [];
  final main = HSVColor.fromColor(Color(against.first));
  // the opposite hue and a light and a dark tone of the same hue
  final own = main.saturation < 0.15
      ? const <int>[]
      : [
          HSVColor.fromAHSV(1, (main.hue + 180) % 360, 0.85, 1),
          HSVColor.fromAHSV(1, (main.hue + 180) % 360, 0.25, 1),
          HSVColor.fromAHSV(1, main.hue, 0.12, 1),
          HSVColor.fromAHSV(1, main.hue, 0.8, 0.2),
        ].map((c) => c.toColor().toARGB32()).toList();
  final all = <int>[
    0xFFFFFFFF, 0xFF000000, 0xFFFFD600, 0xFFFFF3C4, 0xFF0D1B2A, //
    0xFFB71C1C, 0xFF0D47A1, 0xFF00E676, 0xFFFF7A3D, 0xFF4A148C,
    ...own,
  ];
  double score(int v) => against
      .map((a) => contrast(Color(v), Color(a)))
      .reduce((a, b) => math.min(a, b));
  all.sort((a, b) => score(b).compareTo(score(a)));
  final good = [...all.where((v) => score(v) >= 3)];
  return (good.length >= 4 ? good : all.take(4).toList()).take(8).toList();
}
