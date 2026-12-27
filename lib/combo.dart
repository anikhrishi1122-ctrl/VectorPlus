// COMBO FILE V1: the real curves of a combined shape, for PDF and SVG.
import 'dart:math' as math;
import 'dart:ui';
import 'curves.dart';
import 'editor.dart';

Cubic _straight(Offset a, Offset b) => [a, a, b, b];

/// The edge of one shape as curves, before it is turned.
List<Cubic> _own(Shape s) {
  if (s.type == 'combo' || s.type == 'clip') {
    final kids = s.type == 'clip' ? [s.kids.last] : s.kids;
    final m = s.mapping;
    Offset map(Offset p) => Offset(m[0] * p.dx + m[12], m[5] * p.dy + m[13]);
    return [
      for (final k in kids)
        for (final c in _world(k)) [for (final p in c) map(p)]
    ];
  }
  const k = 0.5523;
  final p = s.points;
  if (s.type == 'oval') {
    final r = s.box, c = r.center;
    Offset at(double a, double b) =>
        c + Offset(a * r.width / 2, b * r.height / 2);
    return [
      [at(1, 0), at(1, k), at(k, 1), at(0, 1)],
      [at(0, 1), at(-k, 1), at(-1, k), at(-1, 0)],
      [at(-1, 0), at(-1, -k), at(-k, -1), at(0, -1)],
      [at(0, -1), at(k, -1), at(1, -k), at(1, 0)],
    ];
  }
  if (s.type == 'rect' || s.type == 'image') {
    final b = s.rounded(s.box).scaleRadii();
    final tl = b.tlRadiusX, tr = b.trRadiusX;
    final br = b.brRadiusX, bl = b.blRadiusX;
    Offset o(double x, double y) => Offset(x, y);
    return [
      _straight(o(b.left + tl, b.top), o(b.right - tr, b.top)),
      [o(b.right - tr, b.top), o(b.right - tr + tr * k, b.top),
        o(b.right, b.top + tr - tr * k), o(b.right, b.top + tr)],
      _straight(o(b.right, b.top + tr), o(b.right, b.bottom - br)),
      [o(b.right, b.bottom - br), o(b.right, b.bottom - br + br * k),
        o(b.right - br + br * k, b.bottom), o(b.right - br, b.bottom)],
      _straight(o(b.right - br, b.bottom), o(b.left + bl, b.bottom)),
      [o(b.left + bl, b.bottom), o(b.left + bl - bl * k, b.bottom),
        o(b.left, b.bottom - bl + bl * k), o(b.left, b.bottom - bl)],
      _straight(o(b.left, b.bottom - bl), o(b.left, b.top + tl)),
      [o(b.left, b.top + tl), o(b.left, b.top + tl - tl * k),
        o(b.left + tl - tl * k, b.top), o(b.left + tl, b.top)],
    ];
  }
  if (s.type == 'pen') {
    final out = <Cubic>[];
    for (final (from, to) in s.parts) {
      final a = from * 3, b = to * 3;
      if (b <= a) continue;
      for (var i = a + 3; i < b; i += 3) {
        out.add([p[i - 3], p[i - 1], p[i + 1], p[i]]);
      }
      out.add(s.closed
          ? [p[b - 3], p[b - 1], p[a + 1], p[a]]
          : _straight(p[b - 3], p[a]));
    }
    return out;
  }
  if (s.type == 'poly' && s.isRound) {
    final n = p.length;
    final round = s.cornerRadii;
    final ends = <(Offset, Offset)>[];
    for (var i = 0; i < n; i++) {
      final v = p[i];
      Offset toward(Offset o) {
        final d = o - v;
        if (d.distance == 0) return v;
        return v + d / d.distance * math.min(round[i], d.distance / 2);
      }

      ends.add((toward(p[(i + n - 1) % n]), toward(p[(i + 1) % n])));
    }
    return [
      for (var i = 0; i < n; i++) ...[
        [
          ends[i].$1,
          ends[i].$1 + (p[i] - ends[i].$1) * (2 / 3),
          ends[i].$2 + (p[i] - ends[i].$2) * (2 / 3),
          ends[i].$2
        ],
        _straight(ends[i].$2, ends[(i + 1) % n].$1),
      ]
    ];
  }
  return [
    for (var i = 0; i < p.length; i++) _straight(p[i], p[(i + 1) % p.length])
  ];
}

/// The same curves, turned as the shape is turned.
List<Cubic> _world(Shape s) {
  final c = s.box.center;
  return [
    for (final q in _own(s)) [for (final p in q) turn(p, c, s.angle)]
  ];
}

final _made = Expando<List<List<Cubic>>>();

/// One list of curves for every closed edge of the combined shape.
List<List<Cubic>> comboCurves(Shape s) => _made[s] ??= () {
      final old = _own(s);
      final out = <List<Cubic>>[];
      for (final m in s.path.computeMetrics()) {
        if (m.length < 0.5) continue;
        final n = m.length.ceil().clamp(32, 8000);
        final ring = <Offset>[];
        for (var i = 0; i < n; i++) {
          final at = m.getTangentForOffset(m.length * i / n);
          if (at != null) ring.add(at.position);
        }
        out.add(rebuild(ring, old));
      }
      return out;
    }();
