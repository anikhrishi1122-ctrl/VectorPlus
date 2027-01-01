// PATH TOOLS V6: knife, scissors, join, smooth, offset, shear, spiral, grid
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'deco.dart';
import 'editor.dart';

/// Points along every part of a path.
List<(List<Offset>, bool)> contoursOf(Path path) {
  final out = <(List<Offset>, bool)>[];
  for (final m in path.computeMetrics()) {
    if (m.length < 0.5) continue;
    final n = math.min(1500, math.max(8, (m.length / 2).ceil()));
    final list = [
      for (var i = 0; i <= n; i++)
        m.getTangentForOffset(m.length * i / n)!.position
    ];
    if (m.isClosed) list.removeLast();
    out.add((list, m.isClosed));
  }
  return out;
}

/// Douglas-Peucker: the numbers of the points worth keeping.
List<int> _keep(List<Offset> p, int a, int b, double tol) {
  final d = p[b] - p[a];
  var far = a, best = 0.0;
  for (var i = a + 1; i < b; i++) {
    final v = p[i] - p[a];
    final away = d.distance < 1e-6
        ? v.distance
        : (v.dx * d.dy - v.dy * d.dx).abs() / d.distance;
    if (away > best) {
      best = away;
      far = i;
    }
  }
  if (best <= tol) return [a, b];
  return [..._keep(p, a, far, tol), ..._keep(p, far, b, tol).skip(1)];
}

/// Dense points to pen points (anchor, handle in, handle out).
/// Sharp turns stay sharp, the rest becomes curves.
List<Offset> fit(List<Offset> line, bool closed,
    {double tol = 1.1, double sharp = 40}) {
  if (line.length < 2) return [];
  final p = closed ? [...line, line.first] : line;
  final n = line.length;
  bool corner(int i) {
    if (!closed && (i == 0 || i == p.length - 1)) return true;
    const k = 3;
    final a = line[closed ? (i - k) % n : math.max(0, i - k)];
    final b = line[closed ? (i + k) % n : math.min(n - 1, i + k)];
    final u = p[i] - a, v = b - p[i];
    if (u.distance < 1e-6 || v.distance < 1e-6) return false;
    final turned = math.atan2(
        u.dx * v.dy - u.dy * v.dx, u.dx * v.dx + u.dy * v.dy);
    return turned.abs() > sharp * math.pi / 180;
  }

  // a closed outline is cut in two, so that both halves can be thinned
  final keep = closed && p.length > 4
      ? [
          ..._keep(p, 0, p.length ~/ 2, tol),
          ..._keep(p, p.length ~/ 2, p.length - 1, tol).skip(1)
        ]
      : _keep(p, 0, p.length - 1, tol);
  if (closed) keep.removeLast();
  final m = keep.length;
  final out = <Offset>[];
  for (var j = 0; j < m; j++) {
    final i = keep[j], at = p[i];
    var into = at, from = at;
    if (!corner(i)) {
      final a = p[keep[closed ? (j - 1) % m : math.max(0, j - 1)]];
      final b = p[keep[closed ? (j + 1) % m : math.min(m - 1, j + 1)]];
      final d = b - a;
      if (d.distance > 1e-6) {
        final way = d / d.distance;
        into = at - way * ((at - a).distance / 3);
        from = at + way * ((b - at).distance / 3);
      }
    }
    out.addAll([at, into, from]);
  }
  return out;
}

/// A pen shape that keeps the colours and effects of [x].
Shape penFrom(Shape x, List<List<Offset>> parts, bool closed) {
  final j = x.toJson();
  for (final k in ['ch', 'op', 'sf', 'rd', 'rs', 'bk', 'gd']) {
    j.remove(k);
  }
  final starts = <int>[];
  var count = 0;
  for (final part in parts) {
    if (count > 0) starts.add(count);
    count += part.length ~/ 3;
  }
  j['t'] = 'pen';
  j['z'] = closed;
  j['a'] = 0.0;
  if (starts.isNotEmpty) j['bk'] = starts;
  if (!closed && !x.isLine) {
    // an opened shape is a line: show it with its border or fill colour
    if (x.width <= 0) j['k'] = x.color.toARGB32();
    j['w'] = math.max(x.width, 4);
  }
  j['p'] = [
    for (final part in parts)
      for (final q in part) ...[q.dx, q.dy]
  ];
  return Shape.fromJson(
      j, {if (x.picture != null) x.picture!.data: x.picture!});
}

// ---------- knife ----------

Offset? _cross(Offset a, Offset b, Offset c, Offset d) {
  final r = b - a, s = d - c;
  final den = r.dx * s.dy - r.dy * s.dx;
  if (den.abs() < 1e-9) return null;
  final q = c - a;
  final t = (q.dx * s.dy - q.dy * s.dx) / den;
  final u = (q.dx * r.dy - q.dy * r.dx) / den;
  return t >= 0 && t < 1 && u >= 0 && u <= 1 ? a + r * t : null;
}

/// The pieces of [x] after cutting along [knife], or null if not cut.
List<Shape>? knifeCut(Shape x, List<Offset> knife) {
  if (knife.length < 2) return null;
  if (x.isLine) {
    final out = <Shape>[];
    var cut = false;
    for (final (line, _) in contoursOf(x.worldPath)) {
      var run = <Offset>[line.first];
      for (var i = 1; i < line.length; i++) {
        for (var k = 1; k < knife.length; k++) {
          final at = _cross(line[i - 1], line[i], knife[k - 1], knife[k]);
          if (at == null) continue;
          cut = true;
          run.add(at);
          out.add(penFrom(x, [fit(run, false)], false));
          run = [at];
          break;
        }
        run.add(line[i]);
      }
      out.add(penFrom(x, [fit(run, false)], false));
    }
    return cut ? out : null;
  }
  // a very thin band along the knife is taken away
  final left = <Offset>[], right = <Offset>[];
  for (var i = 0; i < knife.length; i++) {
    final d = knife[math.min(knife.length - 1, i + 1)] -
        knife[math.max(0, i - 1)];
    final side = d.distance < 1e-6
        ? Offset.zero
        : Offset(-d.dy, d.dx) / d.distance * 0.6;
    left.add(knife[i] + side);
    right.add(knife[i] - side);
  }
  final band = Path()..addPolygon([...left, ...right.reversed], true);
  final whole = x.worldPath;
  final rest = contoursOf(
      Path.combine(PathOperation.difference, whole, band));
  if (rest.length == contoursOf(whole).length) return null;
  return _apart(x, rest);
}

double _signedArea(List<Offset> p) {
  var sum = 0.0;
  for (var i = 0; i < p.length; i++) {
    final a = p[i], b = p[(i + 1) % p.length];
    sum += a.dx * b.dy - b.dx * a.dy;
  }
  return sum;
}

/// [a] and [b] as one combo, so that the outline stays exact.
Shape _pair(Shape a, Shape b, int op) {
  final r = combinePaths([a, b], op).getBounds();
  return Shape('combo', [r.topLeft, r.bottomRight], a.color,
      stroke: a.stroke,
      width: a.width,
      color2: a.color2,
      hub: a.hub,
      over: a.over,
      opacity: a.opacity,
      blurStyle: a.blurStyle,
      blurAmount: a.blurAmount,
      picture: a.picture,
      crop: a.crop,
      kids: [a, b],
      op: op,
      source: r);
}

/// A shape with straight sides along the closed loop [l], with only the few
/// points it needs: long chains of tiny sides can make Path.combine fail.
Shape _polygon(Shape x, List<Offset> l) {
  final p = [...l, l.first];
  final keep = [
    ..._keep(p, 0, p.length ~/ 2, 0.3),
    ..._keep(p, p.length ~/ 2, p.length - 1, 0.3).skip(1)
  ]..removeLast();
  return Shape('poly', [for (final i in keep) p[i]], x.color, width: 0);
}

/// The separate areas of [x] as shapes of their own; holes stay with theirs.
/// Each is [x] clipped to a slightly larger frame, so no side gets bent.
List<Shape> splitApart(Shape x) {
  final loops = [
    for (final (l, _) in contoursOf(x.worldPath))
      if (_signedArea(l).abs() > 8) l
  ];
  final paths = [for (final l in loops) Path()..addPolygon(l, true)];
  final depth = [
    for (var i = 0; i < loops.length; i++)
      [
        for (var k = 0; k < loops.length; k++)
          if (k != i && paths[k].contains(loops[i][0])) k
      ].length
  ];
  // an area lying inside the hole of another is left as it is
  if (depth.any((d) => d > 1)) return [x];
  final outer = [
    for (var i = 0; i < loops.length; i++)
      if (depth[i] == 0) loops[i]
  ];
  if (outer.length < 2) return [x];
  List<Offset> wider(List<Offset> l) {
    final sign = _signedArea(l) < 0 ? -0.8 : 0.8;
    final n = l.length;
    return [
      for (var i = 0; i < n; i++)
        () {
          final d = l[(i + 1) % n] - l[(i - 1 + n) % n];
          return d.distance < 1e-6
              ? l[i]
              : l[i] + Offset(d.dy, -d.dx) / d.distance * sign;
        }()
    ];
  }

  try {
    return [for (final l in outer) _pair(x, _polygon(x, wider(l)), 2)];
  } on StateError {
    return [x]; // Skia could not work it out: the areas stay together
  }
}

/// Like [knifeCut] for a closed shape, but its sides are not redrawn.
List<Shape>? bandCut(Shape x, List<Offset> knife) {
  final left = <Offset>[], right = <Offset>[];
  for (var i = 0; i < knife.length; i++) {
    final d = knife[math.min(knife.length - 1, i + 1)] -
        knife[math.max(0, i - 1)];
    final side = d.distance < 1e-6
        ? Offset.zero
        : Offset(-d.dy, d.dx) / d.distance * 0.6;
    left.add(knife[i] + side);
    right.add(knife[i] - side);
  }
  try {
    final cut = _pair(x, _polygon(x, [...left, ...right.reversed]), 1);
    if (contoursOf(cut.worldPath).length == contoursOf(x.worldPath).length) {
      return null;
    }
    return splitApart(cut);
  } on StateError {
    return null;
  }
}

List<Shape> _apart(Shape x, List<(List<Offset>, bool)> rest) {
  double area(List<Offset> p) {
    var sum = 0.0;
    for (var i = 0; i < p.length; i++) {
      final a = p[i], b = p[(i + 1) % p.length];
      sum += a.dx * b.dy - b.dx * a.dy;
    }
    return sum.abs();
  }

  final loops = [for (final (l, _) in rest) l]
    ..sort((a, b) => area(b).compareTo(area(a)));
  final paths = [for (final l in loops) Path()..addPolygon(l, true)];
  // a loop inside an odd number of loops is a hole of the smallest one
  final inside = [
    for (var i = 0; i < loops.length; i++)
      [
        for (var k = 0; k < i; k++)
          if (paths[k].contains(loops[i][0])) k
      ]
  ];
  return [
    for (var i = 0; i < loops.length; i++)
      if (inside[i].length.isEven && area(loops[i]) > 4)
        penFrom(x, [
          fit(loops[i], true),
          for (var k = i + 1; k < loops.length; k++)
            if (inside[k].length.isOdd && inside[k].last == i)
              fit(loops[k], true)
        ], true)
  ];
}

// ---------- scissors ----------

/// Cuts [x] at the point of its outline nearest to [tap].
List<Shape>? scissorCut(Shape x, Offset tap, double slack) {
  final all = contoursOf(x.worldPath);
  var part = -1, at = -1;
  var best = slack;
  for (var k = 0; k < all.length; k++) {
    for (var i = 0; i < all[k].$1.length; i++) {
      final d = (all[k].$1[i] - tap).distance;
      if (d < best) {
        best = d;
        part = k;
        at = i;
      }
    }
  }
  if (part == -1) return null;
  final (line, closed) = all[part];
  Shape open(List<Offset> l) => penFrom(x, [fit(l, false)], false);
  if (closed) {
    return [
      open([...line.sublist(at), ...line.sublist(0, at + 1)]),
      for (var k = 0; k < all.length; k++)
        if (k != part)
          penFrom(x, [fit(all[k].$1, all[k].$2)], all[k].$2)
    ];
  }
  if (at < 2 || at > line.length - 3) return null;
  return [
    open(line.sublist(0, at + 1)),
    open(line.sublist(at)),
    for (var k = 0; k < all.length; k++)
      if (k != part) open(all[k].$1)
  ];
}

// ---------- join ----------

/// The pen points of an open line, as they appear on the page.
List<Offset> _penPoints(Shape x) {
  if (x.type == 'pen' && x.breaks.isEmpty) {
    final c = x.box.center;
    return [for (final p in x.points) turn(p, c, x.angle)];
  }
  if (x.type == 'line') {
    final c = x.box.center;
    return [
      for (final p in x.points)
        for (var i = 0; i < 3; i++) turn(p, c, x.angle)
    ];
  }
  return fit(contoursOf(x.worldPath).first.$1, false);
}

List<Offset> _backwards(List<Offset> p) => [
      for (var i = p.length - 3; i >= 0; i -= 3) ...[p[i], p[i + 2], p[i + 1]]
    ];

/// Pen points around a closed outline, for the Pen tool.
List<Offset> ringPoints(List<Offset> line) => fit(line, true, tol: 0.6);

/// The pen points of an open line, for the Pen tool.
List<Offset> openPoints(Shape x) => _penPoints(x);

/// Joins two open lines at their nearest ends.
Shape joinLines(Shape a, Shape b) {
  var p = _penPoints(a), q = _penPoints(b);
  double gap(bool flipP, bool flipQ) =>
      ((flipP ? p.first : p[p.length - 3]) -
              (flipQ ? q[q.length - 3] : q.first))
          .distance;
  var best = (false, false);
  for (final way in [(false, true), (true, false), (true, true)]) {
    if (gap(way.$1, way.$2) < gap(best.$1, best.$2)) best = way;
  }
  if (best.$1) p = _backwards(p);
  if (best.$2) q = _backwards(q);
  final end = p.length - 3;
  if ((p[end] - q.first).distance < 6) {
    p = [...p.sublist(0, end + 2), q[2], ...q.sublist(3)];
  } else {
    p[end + 2] = p[end];
    q[1] = q.first;
    p = [...p, ...q];
  }
  final closed =
      p.length > 6 && (p.first - p[p.length - 3]).distance < 12;
  if (closed && (p.first - p[p.length - 3]).distance < 6) {
    p[1] = p[p.length - 2];
    p = p.sublist(0, p.length - 3);
  }
  return penFrom(a, [p], closed);
}

// ---------- smooth ----------

/// Even steps along an outline.
List<Offset> _even(List<Offset> line, bool closed) {
  final pts = [...line, if (closed) line.first];
  var length = 0.0;
  var minX = pts.first.dx, maxX = minX, minY = pts.first.dy, maxY = minY;
  for (var i = 1; i < pts.length; i++) {
    length += (pts[i] - pts[i - 1]).distance;
    minX = math.min(minX, pts[i].dx);
    maxX = math.max(maxX, pts[i].dx);
    minY = math.min(minY, pts[i].dy);
    maxY = math.max(maxY, pts[i].dy);
  }
  if (length == 0) return line;
  final size = math.max(maxX - minX, maxY - minY);
  final n = (length / math.max(size * 0.004, 0.01)).round().clamp(32, 1600);
  final step = length / (closed ? n : n - 1);
  final out = <Offset>[];
  var i = 1;
  var done = 0.0;
  for (var k = 0; k < n; k++) {
    final want = k * step;
    while (i < pts.length - 1 && done + (pts[i] - pts[i - 1]).distance < want) {
      done += (pts[i] - pts[i - 1]).distance;
      i++;
    }
    final d = (pts[i] - pts[i - 1]).distance;
    out.add(d == 0
        ? pts[i]
        : pts[i - 1] + (pts[i] - pts[i - 1]) * ((want - done) / d).clamp(0.0, 1.0));
  }
  return out;
}

/// [level] 0..10 removes jags, a little at 1 and more at every step.
/// [round] 0..10 is the radius given to real corners. The points returned are
/// evenly spaced; [size] is the longest side of the outline.
List<Offset> smoothLine(
    List<Offset> line, bool closed, double level, double round) {
  if (line.length < 3) return line;
  final p = _even(line, closed);
  final n = p.length;
  var minX = p.first.dx, maxX = minX, minY = p.first.dy, maxY = minY;
  var length = 0.0;
  for (var i = 0; i < n; i++) {
    minX = math.min(minX, p[i].dx);
    maxX = math.max(maxX, p[i].dx);
    minY = math.min(minY, p[i].dy);
    maxY = math.max(maxY, p[i].dy);
    if (i > 0) length += (p[i] - p[i - 1]).distance;
  }
  final size = math.max(maxX - minX, maxY - minY);
  final step = length / (n - 1);
  if (step == 0) return line;
  int wrap(int i) => (i % n + n) % n;

  // real corners: a sharp turn seen from far enough that jags do not count
  final w = math.max(3, (size * 0.05 / step).round());
  final bend = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    if (!closed && (i < w || i >= n - w)) continue;
    final u = p[i] - p[wrap(i - w)], v = p[wrap(i + w)] - p[i];
    final d = u.distance * v.distance;
    if (d > 0) {
      bend[i] = math.acos(((u.dx * v.dx + u.dy * v.dy) / d).clamp(-1.0, 1.0));
    }
  }
  final corners = <int>[];
  final order = [for (var i = 0; i < n; i++) if (bend[i] > 0.85) i]
    ..sort((a, b) => bend[b].compareTo(bend[a]));
  for (final i in order) {
    final near = corners.any((c) {
      final d = (c - i).abs();
      return (closed ? math.min(d, n - d) : d) <= w;
    });
    if (!near) corners.add(i);
  }
  corners.sort();

  // smooth each side on its own, so corners stay in place
  final sigma = size * 0.0028 * level / step;
  final out = [...p];
  if (sigma > 0.2) {
    final reach = (sigma * 3).ceil();
    final weights = [
      for (var k = 0; k <= reach; k++) math.exp(-k * k / (2 * sigma * sigma))
    ];
    final ends = closed ? [...corners] : <int>{0, ...corners, n - 1}.toList();
    void side(int from, int length) {
      Offset at(int k) {
        // past an end the side carries on, mirrored through the end point
        if (k < 0) return p[wrap(from)] * 2 - p[wrap(from + math.min(-k, length))];
        if (k > length) {
          return p[wrap(from + length)] * 2 -
              p[wrap(from + math.max(0, 2 * length - k))];
        }
        return p[wrap(from + k)];
      }

      for (var i = 1; i < length; i++) {
        var sum = at(i);
        var total = 1.0;
        for (var k = 1; k <= reach; k++) {
          sum += (at(i - k) + at(i + k)) * weights[k];
          total += 2 * weights[k];
        }
        out[wrap(from + i)] = sum / total;
      }
    }

    if (ends.isEmpty) {
      for (var i = 0; i < n; i++) {
        var sum = p[i];
        var total = 1.0;
        for (var k = 1; k <= reach; k++) {
          sum += (p[wrap(i - k)] + p[wrap(i + k)]) * weights[k];
          total += 2 * weights[k];
        }
        out[i] = sum / total;
      }
    } else {
      for (var c = 0; c < (closed ? ends.length : ends.length - 1); c++) {
        final from = ends[c];
        var span = ends[(c + 1) % ends.length] - from;
        if (span <= 0) span += n;
        side(from, span);
      }
    }
  }

  // give the corners a radius
  if (round > 0) {
    final flat = [...out];
    for (var c = 0; c < corners.length; c++) {
      var room = n ~/ 3;
      for (final other in corners) {
        var d = (other - corners[c]).abs();
        if (closed) d = math.min(d, n - d);
        if (d > 0) room = math.min(room, (d * 0.48).floor());
      }
      final at = corners[c];
      if (!closed) room = math.min(room, math.min(at, n - 1 - at));
      final r = math.min(room, (size * 0.012 * round / step).round());
      if (r < 2) continue;
      final a = flat[wrap(at - r)], b = flat[at], e = flat[wrap(at + r)];
      for (var k = -r; k <= r; k++) {
        final t = (k + r) / (2 * r);
        out[wrap(at + k)] =
            a * ((1 - t) * (1 - t)) + b * (2 * t * (1 - t)) + e * (t * t);
      }
    }
  }
  return out;
}

/// Take the pixel steps out of one outline and turn it into curves.
/// The outline is 1000 units across. With [soft], corners get curves too.
List<Offset> traceCurve(List<Offset> ring, double smooth, [bool soft = false]) {
  // points at even distances along the outline
  var p = <Offset>[];
  for (var i = 0; i < ring.length; i++) {
    final a = ring[i], b = ring[(i + 1) % ring.length];
    final n = math.max(1, ((b - a).distance / 5).round());
    for (var k = 0; k < n; k++) {
      p.add(a + (b - a) * (k / n));
    }
  }
  final n = p.length;
  if (n < 12) smooth = 0;
  Offset at(List<Offset> list, int i) => list[(i % n + n) % n];
  double bend(int i) {
    final u = at(p, i) - at(p, i - 5), v = at(p, i + 5) - at(p, i);
    final size = u.distance * v.distance;
    return size == 0
        ? 0
        : math.acos(((u.dx * v.dx + u.dy * v.dy) / size).clamp(-1.0, 1.0));
  }

  final bends = [for (var i = 0; i < n; i++) n < 12 ? 2.0 : bend(i)];
  // real corners stay where they are
  final fixed = <int>{
    for (var i = 0; i < n; i++)
      if (bends[i] > 0.9 &&
          [for (var k = -5; k <= 5; k++) bends[(i + k + n) % n]]
                  .reduce(math.max) ==
              bends[i])
        i
  };
  for (var pass = 0; pass < (smooth * 20).round(); pass++) {
    p = [
      for (var i = 0; i < n; i++)
        fixed.contains(i)
            ? p[i]
            : p[i] * 0.5 + (at(p, i - 1) + at(p, i + 1)) * 0.25
    ];
  }
  // drop the points that add nothing
  final kept = <int>{0, n ~/ 2, ...fixed};
  final slack = 0.8 + smooth * 0.6;
  void split(int from, int to) {
    final a = at(p, from), d = at(p, to) - a;
    var far = 0.0;
    var best = from;
    for (var i = from + 1; i < to; i++) {
      final v = at(p, i) - a;
      final away = d.distance == 0
          ? v.distance
          : (v.dx * d.dy - v.dy * d.dx).abs() / d.distance;
      if (away > far) {
        far = away;
        best = i;
      }
    }
    if (far > slack) {
      kept.add(best);
      split(from, best);
      split(best, to);
    }
  }

  final marks = kept.toList()..sort();
  for (var i = 0; i < marks.length; i++) {
    split(marks[i], i + 1 < marks.length ? marks[i + 1] : marks[0] + n);
  }
  final order = {for (final k in kept) k % n}.toList()..sort();
  final out = <Offset>[];
  for (var i = 0; i < order.length; i++) {
    final here = p[order[i]],
        before = p[order[(i - 1 + order.length) % order.length]],
        after = p[order[(i + 1) % order.length]];
    var h = Offset.zero;
    if ((soft || (smooth > 0 && !fixed.contains(order[i]))) &&
        after != before) {
      h = (after - before) /
          (after - before).distance *
          (math.min((here - before).distance, (after - here).distance) *
              0.35);
    }
    out.addAll([here, here - h, here + h]);
  }
  return out;
}

/// Smooths every outline of [x], closed ones the way Multi Trace does it.
Shape smoothShape(Shape x, double level, [double round = 0]) {
  if (level <= 0 && round <= 0) return x;
  final parts = <List<Offset>>[];
  var closed = !x.isLine;
  for (final (line, isClosed) in contoursOf(x.worldPath)) {
    closed = isClosed;
    var box = Rect.fromPoints(line.first, line.first);
    for (final p in line) {
      box = box.expandToInclude(Rect.fromPoints(p, p));
    }
    final size = box.longestSide;
    if (isClosed && size > 0) {
      // gentle at first, stronger with every step
      // several passes in one: more of them as the slider goes up
      final times = math.max(1, ((level + 1) / 2.2).ceil());
      var next = line;
      for (var k = 0; k < times; k++) {
        next = smoothLine(next, true, level, k == times - 1 ? round : 0);
      }
      final made = traceCurve(
          [for (final p in next) (p - box.topLeft) * (1000 / size)],
          math.min(level * 0.12, 3),
          round > 0);
      parts.add([for (final p in made) p * (size / 1000) + box.topLeft]);
    } else {
      parts.add(fit(smoothLine(line, isClosed, level, round), isClosed,
          tol: math.max(0.05, size * 0.0015), sharp: 60));
    }
  }
  return penFrom(x, parts, closed);
}

// ---- rough parts (plain geometry) ----

/// Where a bent curve fitted to the neighbours of point [i] passes [i].
Offset _local(
    List<Offset> p, int i, int span, bool closed, List<bool> corner) {
  final n = p.length;
  var s0 = 0.0, s1 = 0.0, s2 = 0.0, s3 = 0.0, s4 = 0.0;
  var x0 = 0.0, x1 = 0.0, x2 = 0.0, y0 = 0.0, y1 = 0.0, y2 = 0.0;
  for (final way in const [-1, 1]) {
    for (var d = way < 0 ? 0 : 1; d <= span; d++) {
      var j = i + way * d;
      if (!closed && (j < 0 || j >= n)) break;
      j = (j % n + n) % n;
      final t = way * d / span;
      final w = 1 - (d / (span + 1)) * (d / (span + 1));
      final t2 = t * t;
      s0 += w;
      s1 += w * t;
      s2 += w * t2;
      s3 += w * t2 * t;
      s4 += w * t2 * t2;
      final v = p[j] - p[i];
      x0 += w * v.dx;
      x1 += w * v.dx * t;
      x2 += w * v.dx * t2;
      y0 += w * v.dy;
      y1 += w * v.dy * t;
      y2 += w * v.dy * t2;
      if (d > 0 && corner[j]) break;
    }
  }
  final a = s2 * s4 - s3 * s3, b = s2 * s3 - s1 * s4, c = s1 * s3 - s2 * s2;
  final det = s0 * a + s1 * b + s2 * c;
  if (det.abs() < 1e-9) return p[i];
  return p[i] +
      Offset((a * x0 + b * x1 + c * x2) / det, (a * y0 + b * y1 + c * y2) / det);
}

/// [line] has its points evenly spaced. Returns null when nothing is shaky.
List<Offset>? smoothRough(List<Offset> line, bool closed, double level) {
  final n = line.length;
  if (n < 12) return null;
  int at(int i) => closed ? (i % n + n) % n : math.max(0, math.min(n - 1, i));
  // how much the outline turns at every point
  final bend = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    final a = line[i] - line[at(i - 1)], b = line[at(i + 1)] - line[i];
    if (a.distance == 0 || b.distance == 0) continue;
    bend[i] = math.atan2(a.dx * b.dy - a.dy * b.dx, a.dx * b.dx + a.dy * b.dy);
  }
  double turned(int from, int to) {
    var t = 0.0;
    for (var i = from; i <= to; i++) {
      t += bend[at(i)];
    }
    return t;
  }

  double shaking(int from, int to) {
    var all = 0.0, net = 0.0;
    for (var i = from; i <= to; i++) {
      all += bend[at(i)].abs();
      net += bend[at(i)];
    }
    return all - net.abs();
  }

  // a real corner: a sharp turn with a calm side before and after it, or a
  // very sharp one with one calm side (next to the shaky side)
  final side = math.max(6, n ~/ 30);
  final corner = List<bool>.filled(n, false);
  for (var i = 0; i < n; i++) {
    final turn = turned(i - 2, i + 2).abs();
    if (turn <= 0.7) continue;
    final before = shaking(i - side, i - 4) < 0.25;
    final after = shaking(i + 4, i + side) < 0.25;
    corner[i] = (before && after) || (turn > 1.25 && (before || after));
  }
  for (var i = 0; i < n; i++) {
    if (corner[i]) {
      for (var d = -2; d <= 2; d++) {
        bend[at(i + d)] = 0;
      }
    }
  }

  // a clean part turns one way only; a shaky part turns left and right
  final half = math.max(4, (n * (0.008 + 0.004 * level)).round());
  final limit = 0.5 - 0.035 * level;
  final rough = [
    for (var i = 0; i < n; i++)
      ((shaking(i - half, i + half) - limit) / limit).clamp(0.0, 1.0)
  ];
  if (rough.every((v) => v == 0)) return null;
  // soft borders between the smoothed and the untouched parts
  final soft = math.max(1, half ~/ 3);
  var weight = [
    for (var i = 0; i < n; i++)
      [for (var d = -soft; d <= soft; d++) rough[at(i + d)]].reduce(math.max)
  ];
  weight = [
    for (var i = 0; i < n; i++)
      corner[i] || (!closed && (i == 0 || i == n - 1))
          ? 0.0
          : [for (var d = -soft; d <= soft; d++) weight[at(i + d)]]
                  .reduce((a, b) => a + b) /
              (2 * soft + 1)
  ];

  // each shaky point moves to a smooth curve through its neighbours. The curve
  // is allowed to bend, so arcs stay round; it never reaches past a corner.
  final span = math.max(5, (n * (0.01 + 0.007 * level)).round());
  var p = line;
  for (var pass = 0; pass < 2; pass++) {
    final old = p;
    p = [
      for (var i = 0; i < n; i++)
        weight[i] == 0
            ? old[i]
            : old[i] + (_local(old, i, span, closed, corner) - old[i]) * weight[i]
    ];
  }
  return p;
}

/// Turns every sharp corner into a round one. [line] has its points evenly
/// spaced. Returns null when there is no sharp corner.
List<Offset>? roundCorners(List<Offset> line, bool closed, double level) {
  final n = line.length;
  if (n < 12) return null;
  int at(int i) => closed ? (i % n + n) % n : math.max(0, math.min(n - 1, i));
  final bend = List<double>.filled(n, 0);
  for (var i = 0; i < n; i++) {
    final a = line[i] - line[at(i - 1)], b = line[at(i + 1)] - line[i];
    if (a.distance == 0 || b.distance == 0) continue;
    bend[i] = math.atan2(a.dx * b.dy - a.dy * b.dx, a.dx * b.dx + a.dy * b.dy);
  }
  double turned(int i, int reach) {
    var t = 0.0;
    for (var d = -reach; d <= reach; d++) {
      t += bend[at(i + d)];
    }
    return t.abs();
  }

  // a corner turns a lot in one small place; a round curve does not
  final sharp = <int>[];
  for (var i = 0; i < n; i++) {
    final near = turned(i, 2);
    if (near > 0.55 && near > 0.6 * turned(i, 6)) sharp.add(i);
  }
  // one point for each corner: where it turns the most
  sharp.sort((a, b) => (turned(b, 1) + bend[b].abs())
      .compareTo(turned(a, 1) + bend[a].abs()));
  int apart(int a, int b) {
    final d = (a - b).abs();
    return closed ? math.min(d, n - d) : d;
  }

  final corners = <int>[];
  for (final i in sharp) {
    if (!closed && (i < 4 || i > n - 5)) continue;
    if (corners.every((c) => apart(c, i) > 5)) corners.add(i);
  }
  if (corners.isEmpty) return null;

  final want = math.max(6, (n * 0.006 * level).round());
  final out = [...line];
  var changed = false;
  for (final c in corners) {
    // never more than the half way to the next corner or to an open end
    var reach = want;
    for (final other in corners) {
      if (other != c) reach = math.min(reach, apart(c, other) ~/ 2);
    }
    if (!closed) reach = math.min(reach, math.min(c, n - 1 - c));
    if (closed) reach = math.min(reach, n ~/ 4);
    if (reach < 2) continue;
    final a = line[at(c - reach)], b = line[at(c + reach)], tip = line[c];
    final a1 = a + (tip - a) * 0.55, b1 = b + (tip - b) * 0.55;
    for (var d = -reach; d <= reach; d++) {
      final t = (d + reach) / (2 * reach), u = 1 - t;
      out[at(c + d)] = a * (u * u * u) +
          a1 * (3 * u * u * t) +
          b1 * (3 * u * t * t) +
          b * (t * t * t);
    }
    changed = true;
  }
  return changed ? out : null;
}

// ---------- offset path ----------

/// A new outline [far] away from [x]: outside if above 0, inside if below.
/// The shape is drawn as a small picture and its edge is followed.
Future<Shape?> offsetPath(Shape x, double far, Color colour) async {
  final path = x.worldPath;
  final area = path.getBounds().inflate(math.max(0, far) + 4);
  final k = math.min(2.0, 900 / math.max(1.0, area.longestSide));
  final w = (area.width * k).ceil(), h = (area.height * k).ceil();
  final record = ui.PictureRecorder();
  final canvas = Canvas(record)
    ..scale(k)
    ..translate(-area.left, -area.top);
  if (!x.isLine) canvas.drawPath(path, Paint()..color = Colors.black);
  canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, far.abs() * 2)
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = Colors.black
        ..blendMode = far < 0 ? BlendMode.clear : BlendMode.srcOver);
  final parts = await _trace(record, w, h, k, area);
  if (parts.isEmpty) return null;
  final j = penFrom(x, parts, true).toJson();
  j.remove('c2');
  j.remove('img');
  j.addAll({
    'c': colour.toARGB32(),
    'k': colour.toARGB32(),
    'w': 0.0,
    'ds': 0,
    'g': 0,
    'gs': [],
  });
  return Shape.fromJson(j);
}

/// The edges of everything drawn in [record], holes included.
Future<List<List<Offset>>> _trace(
    ui.PictureRecorder record, int w, int h, double k, Rect area) async {
  final picture = record.endRecording();
  final image = await picture.toImage(w, h);
  final bytes = await image.toByteData();
  picture.dispose();
  image.dispose();
  if (bytes == null) return [];
  bool full(int px, int py) =>
      px >= 0 &&
      py >= 0 &&
      px < w &&
      py < h &&
      bytes.getUint8((py * w + px) * 4 + 3) > 127;
  final next = <int, List<int>>{};
  final row = w + 1;
  void edge(int x1, int y1, int x2, int y2) =>
      (next[y1 * row + x1] ??= []).add(y2 * row + x2);
  for (var py = 0; py < h; py++) {
    for (var px = 0; px < w; px++) {
      if (!full(px, py)) continue;
      if (!full(px, py - 1)) edge(px, py, px + 1, py);
      if (!full(px + 1, py)) edge(px + 1, py, px + 1, py + 1);
      if (!full(px, py + 1)) edge(px + 1, py + 1, px, py + 1);
      if (!full(px - 1, py)) edge(px, py + 1, px, py);
    }
  }
  final parts = <List<Offset>>[];
  while (next.isNotEmpty) {
    var at = next.keys.first;
    final loop = <Offset>[];
    while (next[at] != null) {
      loop.add(Offset((at % row) / k, (at ~/ row) / k) + area.topLeft);
      final ends = next[at]!;
      final to = ends.removeLast();
      if (ends.isEmpty) next.remove(at);
      at = to;
    }
    if (loop.length < 12) continue;
    // take away the pixel steps
    var p = loop;
    for (var pass = 0; pass < 4; pass++) {
      final n = p.length;
      p = [
        for (var i = 0; i < n; i++)
          (p[(i - 1) % n] + p[i] * 2 + p[(i + 1) % n]) / 4
      ];
    }
    parts.add(fit(p, true, tol: 0.8, sharp: 50));
  }
  return parts;
}

// ---------- outline stroke ----------

/// The border of [x] (with its dashes and ends) as a filled shape of its own.
Future<Shape?> outlineStroke(Shape x) async {
  final area = x.worldPath
      .getBounds()
      .inflate(x.isLine
          ? math.max(x.width, 2) * 6 * math.max(1.0, x.headSize) + 4
          : x.width * 2 + 4);
  final k = math.min(3.0, 1800 / math.max(1.0, area.longestSide));
  final w = (area.width * k).ceil(), h = (area.height * k).ceil();
  final record = ui.PictureRecorder();
  final canvas = Canvas(record)
    ..scale(k)
    ..translate(-area.left, -area.top);
  const clear = Color(0x00000000);
  ArtPainter(const [], -1).drawShape(
      canvas,
      x.copy(
          color: x.isLine ? Colors.black : clear,
          stroke: Colors.black,
          noGradient: true,
          noPicture: true,
          opacity: 1,
          shadow: 0,
          blur: 0,
          blurStyle: 0,
          blend: 0,
          deco: const Deco()));
  final parts = await _trace(record, w, h, k, area);
  if (parts.isEmpty) return null;
  final j = penFrom(x, parts, true).toJson();
  j.remove('c2');
  j.remove('img');
  final colour = x.stroke.toARGB32();
  j.addAll({'c': colour, 'k': colour, 'w': 0.0, 'ds': 0, 'gs': []});
  return Shape.fromJson(j);
}

// ---------- shear ----------

/// Leans [x] around [c]. [kx] leans sideways, [ky] up and down.
Shape shearShape(Shape x, double kx, double ky, Offset c) => warpShape(
    x, (p) => Offset(p.dx + kx * (c.dy - p.dy), p.dy + ky * (p.dx - c.dx)));

/// [x] with every point moved by [lean].
Shape warpShape(Shape x, Offset Function(Offset) lean) {
  final parts = <List<Offset>>[];
  var closed = !x.isLine;
  if (x.type == 'pen') {
    final middle = x.box.center;
    final starts = [0, ...x.breaks, x.points.length ~/ 3];
    for (var i = 0; i + 1 < starts.length; i++) {
      parts.add([
        for (final p in x.points.sublist(starts[i] * 3, starts[i + 1] * 3))
          turn(p, middle, x.angle)
      ]);
    }
    closed = x.closed;
  } else if (x.type == 'line') {
    parts.add(_penPoints(x));
  } else {
    for (final (line, isClosed) in contoursOf(x.worldPath)) {
      closed = isClosed;
      parts.add(fit(line, isClosed, tol: 0.6));
    }
  }
  return penFrom(
      x,
      [
        for (final part in parts) [for (final p in part) lean(p)]
      ],
      closed);
}

// ---------- spiral and grid lines ----------

/// A spiral that fills [r].
List<Offset> spiralPoints(Rect r, int turns) {
  final n = turns * 48;
  return fit([
    for (var i = 0; i <= n; i++)
      r.center +
          Offset(math.cos(i * math.pi / 24) * r.width / 2 * i / n,
              math.sin(i * math.pi / 24) * r.height / 2 * i / n)
  ], false, tol: 0.5, sharp: 170);
}

/// The lines of a table that fills [r], and where each further line starts.
(List<Offset>, List<int>) gridLines(Rect r, int rows, int columns) {
  final lines = [
    for (var i = 0; i <= rows; i++)
      (
        Offset(r.left, r.top + r.height * i / rows),
        Offset(r.right, r.top + r.height * i / rows)
      ),
    for (var i = 0; i <= columns; i++)
      (
        Offset(r.left + r.width * i / columns, r.top),
        Offset(r.left + r.width * i / columns, r.bottom)
      ),
  ];
  return (
    [
      for (final (a, b) in lines) ...[a, a, a, b, b, b]
    ],
    [for (var i = 1; i < lines.length; i++) i * 2]
  );
}
