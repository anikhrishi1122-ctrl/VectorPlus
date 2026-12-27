// PEN FILE V2
// The sums behind the Pen tool. A path is a list of points in threes:
// anchor, handle in, handle out.
import 'dart:math' as math;
import 'dart:ui';

int countOf(List<Offset> p) => p.length ~/ 3;

Offset anchorAt(List<Offset> p, int k) => p[k * 3];

/// The same path, walked from the other end.
List<Offset> reversePath(List<Offset> p) => [
      for (var i = p.length - 3; i >= 0; i -= 3) ...[p[i], p[i + 2], p[i + 1]]
    ];

/// [b] added after the end of [a]. Ends closer than [merge] become one point.
List<Offset> appendPath(List<Offset> a, List<Offset> b, double merge) {
  if (a.isEmpty) return [...b];
  if (b.isEmpty) return [...a];
  final end = a.length - 3;
  if ((a[end] - b.first).distance <= merge) {
    return [...a.sublist(0, end + 2), a[end] + (b[2] - b.first), ...b.sublist(3)];
  }
  // a gap is bridged with a straight piece
  return [
    ...a.sublist(0, end + 2),
    a[end],
    b[0],
    b[0],
    ...b.sublist(2),
  ];
}

/// Makes a path whose two ends meet into a closed one.
List<Offset> closePath(List<Offset> p, double merge) {
  if (countOf(p) < 3 || (p.first - p[p.length - 3]).distance > merge) {
    return [...p];
  }
  final out = p.sublist(0, p.length - 3);
  out[1] = out[0] + (p[p.length - 2] - p[p.length - 3]);
  return out;
}

Offset _curve(Offset a, Offset b, Offset c, Offset d, double t) {
  final u = 1 - t;
  return a * (u * u * u) +
      b * (3 * u * u * t) +
      c * (3 * u * t * t) +
      d * (t * t * t);
}

/// The nearest place on the line: (number of the piece, place 0..1, distance).
(int, double, double) nearestPiece(List<Offset> p, bool closed, Offset to) {
  final n = countOf(p);
  var best = (-1, 0.0, double.infinity);
  for (var k = 0; k < (closed ? n : n - 1); k++) {
    final next = ((k + 1) % n) * 3;
    for (var s = 0; s <= 60; s++) {
      final t = s / 60;
      final at = _curve(
          p[k * 3], p[k * 3 + 2], p[next + 1], p[next], t);
      final far = (at - to).distance;
      if (far < best.$3) best = (k, t, far);
    }
  }
  return best;
}

/// A new anchor inside piece [k]; the line keeps its shape.
List<Offset> splitPiece(List<Offset> p, int k, double t) {
  final next = ((k + 1) % countOf(p)) * 3;
  final a = p[k * 3], b = p[k * 3 + 2], c = p[next + 1], d = p[next];
  final straight = b == a && c == d;
  Offset mid(Offset x, Offset y) => Offset.lerp(x, y, t)!;
  final ab = mid(a, b), bc = mid(b, c), cd = mid(c, d);
  final abc = mid(ab, bc), bcd = mid(bc, cd);
  final at = straight ? mid(a, d) : mid(abc, bcd);
  final out = [...p];
  out[k * 3 + 2] = straight ? a : ab;
  out[next + 1] = straight ? d : cd;
  out.insertAll(
      k * 3 + 3, straight ? [at, at, at] : [at, abc, bcd]);
  return out;
}

/// Cuts at anchor [k]. A closed path opens there; an open one becomes two.
List<List<Offset>> cutPath(List<Offset> p, bool closed, int k) {
  final n = countOf(p);
  if (k < 0 || k >= n) return [p];
  if (closed) {
    final turned = [...p.sublist(k * 3), ...p.sublist(0, k * 3)];
    return [
      [...turned, ...turned.sublist(0, 3)]
    ];
  }
  if (k == 0 || k == n - 1) return [p];
  return [p.sublist(0, k * 3 + 3), p.sublist(k * 3)];
}

bool isCorner(List<Offset> p, int k) => math.max(
        (p[k * 3 + 1] - p[k * 3]).distance,
        (p[k * 3 + 2] - p[k * 3]).distance) <
    0.5;

/// What anchor [k] is now, read from its two handles.
String kindOf(List<Offset> p, int k) {
  if (isCorner(p, k)) return 'corner';
  final a = p[k * 3 + 1] - p[k * 3], b = p[k * 3 + 2] - p[k * 3];
  if (a.distance < 0.5 ||
      b.distance < 0.5 ||
      a.dx * b.dx + a.dy * b.dy > -0.995 * a.distance * b.distance) {
    return 'free';
  }
  return (a.distance - b.distance).abs() < 0.5 ? 'mirror' : 'smooth';
}
