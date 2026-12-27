// TRACE FILE V2: turn a photo into black vector shapes
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'editor.dart';

/// Keep only the points that matter (Douglas-Peucker).
List<Offset> _simple(List<Offset> p) {
  if (p.length < 3) return p;
  final a = p.first, d = p.last - p.first;
  var far = 0, best = 0.0;
  for (var i = 1; i < p.length - 1; i++) {
    final v = p[i] - a;
    final away = d.distance == 0
        ? v.distance
        : (v.dx * d.dy - v.dy * d.dx).abs() / d.distance;
    if (away > best) {
      best = away;
      far = i;
    }
  }
  if (best <= 1.1) return [a, p.last];
  return [
    ..._simple(p.sublist(0, far + 1)),
    ..._simple(p.sublist(far)).skip(1)
  ];
}

/// [level] 0..1: a higher value takes more of the lighter parts.
List<Shape> traceImage(Shape photo, double level) {
  var source = img.decodeImage(base64Decode(photo.picture!.data));
  if (source == null) return [];
  source = img.bakeOrientation(source);
  final crop = photo.crop;
  source = img.copyCrop(source,
      x: (crop.left * source.width).round(),
      y: (crop.top * source.height).round(),
      width: math.max(1, (crop.width * source.width).round()),
      height: math.max(1, (crop.height * source.height).round()));
  if (math.max(source.width, source.height) > 500) {
    source = source.width > source.height
        ? img.copyResize(source, width: 500)
        : img.copyResize(source, height: 500);
  }
  final w = source.width, h = source.height;
  bool dark(int x, int y) {
    if (x < 0 || y < 0 || x >= w || y >= h) return false;
    final c = source!.getPixel(x, y);
    if (c.aNormalized < 0.5) return false;
    final light =
        0.299 * c.rNormalized + 0.587 * c.gNormalized + 0.114 * c.bNormalized;
    return light < level;
  }

  // the edges between dark and light pixels
  final next = <int, List<int>>{};
  final row = w + 1;
  void edge(int x1, int y1, int x2, int y2) =>
      (next[y1 * row + x1] ??= []).add(y2 * row + x2);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (!dark(x, y)) continue;
      if (!dark(x, y - 1)) edge(x, y, x + 1, y);
      if (!dark(x + 1, y)) edge(x + 1, y, x + 1, y + 1);
      if (!dark(x, y + 1)) edge(x + 1, y + 1, x, y + 1);
      if (!dark(x - 1, y)) edge(x, y + 1, x, y);
    }
  }

  // join the edges into closed outlines
  final loops = <(List<Offset>, double)>[];
  while (next.isNotEmpty) {
    var at = next.keys.first;
    final loop = <Offset>[];
    while (next[at] != null) {
      loop.add(Offset((at % row).toDouble(), (at ~/ row).toDouble()));
      final ends = next[at]!;
      final to = ends.removeLast();
      if (ends.isEmpty) next.remove(at);
      at = to;
    }
    var area = 0.0;
    for (var i = 0; i < loop.length; i++) {
      final a = loop[i], b = loop[(i + 1) % loop.length];
      area += a.dx * b.dy - b.dx * a.dy;
    }
    if (area.abs() > 24) loops.add((loop, area)); // skip dust
  }
  // big ones first, so holes lie on top of what they are cut from
  loops.sort((a, b) => b.$2.abs().compareTo(a.$2.abs()));

  final box = photo.box;
  Offset place(Offset p) => turn(
      Offset(box.left + p.dx / w * box.width, box.top + p.dy / h * box.height),
      box.center,
      photo.angle);
  // every hole goes to the smallest dark piece around it
  final used = loops.take(400).toList();
  bool inside(Offset q, List<Offset> p) {
    var odd = false;
    for (var i = 0; i < p.length; i++) {
      final a = p[i], b = p[(i + 1) % p.length];
      if ((a.dy > q.dy) != (b.dy > q.dy) &&
          q.dx < a.dx + (q.dy - a.dy) / (b.dy - a.dy) * (b.dx - a.dx)) {
        odd = !odd;
      }
    }
    return odd;
  }

  final holes = <int, List<List<Offset>>>{};
  for (final (loop, area) in used) {
    if (area > 0) continue;
    final q = (loop[0] + loop[1]) / 2; // on this edge only
    for (var i = used.length - 1; i >= 0; i--) {
      if (used[i].$2 > -area && inside(q, used[i].$1)) {
        (holes[i] ??= []).add(loop);
        break;
      }
    }
  }

  List<Offset> outline(List<Offset> loop) =>
      [for (final p in _simple([...loop, loop.first])) place(p)]..removeLast();

  Shape make(List<Offset> outer, List<List<Offset>> cut) {
    if (cut.isEmpty) {
      return Shape('poly', outline(outer), Colors.black, width: 0);
    }
    // one shape with real holes: what is behind shows through them
    final points = <Offset>[];
    final breaks = <int>[];
    for (final ring in [outer, ...cut]) {
      if (points.isNotEmpty) breaks.add(points.length ~/ 3);
      for (final p in outline(ring)) {
        points.addAll([p, p, p]);
      }
    }
    return Shape('pen', points, Colors.black,
        width: 0, closed: true, breaks: breaks);
  }

  return [
    for (var i = 0; i < used.length; i++)
      if (used[i].$2 > 0) make(used[i].$1, holes[i] ?? const []),
  ];
}
