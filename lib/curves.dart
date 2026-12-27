// CURVES FILE V1: after Unite / Minus / Overlap / Exclude the phone only gives
// an outline. Every bit of that outline lies on one of the old curves, so the
// old curve is found again and only the needed piece of it is kept.
import 'dart:math' as math;
import 'dart:ui' show Offset;

/// One curve: start, two handles, end.
typedef Cubic = List<Offset>;

Offset _lerp(Offset a, Offset b, double t) => a + (b - a) * t;

Offset pointOn(Cubic c, double t) {
  final a = _lerp(c[0], c[1], t), b = _lerp(c[1], c[2], t);
  final d = _lerp(c[2], c[3], t);
  return _lerp(_lerp(a, b, t), _lerp(b, d, t), t);
}

/// The part from [t0] to [t1]; runs backwards when t1 is smaller.
Cubic piece(Cubic c, double t0, double t1) {
  Offset at(double u, double v, double w) {
    final a = _lerp(c[0], c[1], u), b = _lerp(c[1], c[2], u);
    final d = _lerp(c[2], c[3], u);
    return _lerp(_lerp(a, b, v), _lerp(b, d, v), w);
  }

  return [at(t0, t0, t0), at(t0, t0, t1), at(t0, t1, t1), at(t1, t1, t1)];
}

class _Seg {
  _Seg(this.c) {
    for (var i = 0; i <= 24; i++) {
      pts.add(pointOn(c, i / 24));
    }
    for (final p in c) {
      left = math.min(left, p.dx);
      right = math.max(right, p.dx);
      top = math.min(top, p.dy);
      bottom = math.max(bottom, p.dy);
    }
  }
  final Cubic c;
  final pts = <Offset>[];
  double left = 1e18, right = -1e18, top = 1e18, bottom = -1e18;

  /// (distance, t) of the closest place to [p].
  (double, double) near(Offset p) {
    var best = 0;
    var d = double.infinity;
    for (var i = 0; i < pts.length; i++) {
      final e = (pts[i] - p).distanceSquared;
      if (e < d) {
        d = e;
        best = i;
      }
    }
    var lo = math.max(0, best - 1) / 24, hi = math.min(24, best + 1) / 24;
    for (var i = 0; i < 30; i++) {
      final a = lo + (hi - lo) / 3, b = hi - (hi - lo) / 3;
      if ((pointOn(c, a) - p).distanceSquared <
          (pointOn(c, b) - p).distanceSquared) {
        hi = b;
      } else {
        lo = a;
      }
    }
    final t = (lo + hi) / 2;
    return ((pointOn(c, t) - p).distance, t);
  }

  bool reaches(Offset p, double r) =>
      p.dx >= left - r &&
      p.dx <= right + r &&
      p.dy >= top - r &&
      p.dy <= bottom + r;
}

class _Run {
  _Run(this.seg, this.t, this.first) : t0 = t, t1 = t, last = first;
  final int seg; // -1: not on any old curve
  double t, t0, t1;
  final Offset first;
  Offset last;
  int count = 1;
  final loose = <Offset>[];
}

/// [ring]: points close together around one closed edge of the result.
List<Cubic> rebuild(List<Offset> ring, List<Cubic> old) {
  const slack = 1.0;
  final segs = [for (final c in old) _Seg(c)];
  var runs = <_Run>[];
  for (final p in ring) {
    var seg = -1;
    var t = 0.0;
    var d = slack;
    var kept = double.infinity;
    var keptT = 0.0;
    final now = runs.isEmpty ? -1 : runs.last.seg;
    if (now >= 0) {
      final (kd, kt) = segs[now].near(p);
      // the same curve only goes on if it does not jump
      if (kd < slack && (pointOn(segs[now].c, kt) - runs.last.last).distance < 6) {
        kept = kd;
        keptT = kt;
      }
    }
    if (kept < 0.15) {
      seg = now;
      t = keptT;
    } else {
      for (var i = 0; i < segs.length; i++) {
        if (!segs[i].reaches(p, slack)) continue;
        final (nd, nt) = segs[i].near(p);
        if (nd < d) {
          d = nd;
          seg = i;
          t = nt;
        }
      }
      if (kept <= d + 0.1) {
        seg = now;
        t = keptT;
      }
    }
    if (runs.isNotEmpty && seg == now && (seg < 0 || kept < slack)) {
      final r = runs.last;
      r.t1 = t;
      r.last = p;
      r.count++;
      if (seg < 0) r.loose.add(p);
    } else {
      final r = _Run(seg, t, p);
      if (seg < 0) r.loose.add(p);
      runs.add(r);
    }
  }
  // single points sitting on a corner are noise
  bool noise(int i) {
    final r = runs[i];
    if (r.count > 1) return false;
    for (final j in [i - 1, i + 1]) {
      final o = runs[j % runs.length].seg;
      if (o >= 0 && segs[o].near(r.first).$1 < slack) return true;
    }
    return false;
  }

  if (runs.length > 2) {
    runs = [
      for (var i = 0; i < runs.length; i++)
        if (!noise(i)) runs[i]
    ];
  }
  if (runs.isEmpty) return [];
  // the ring may start in the middle of a curve
  if (runs.length > 1 &&
      runs.first.seg >= 0 &&
      runs.first.seg == runs.last.seg &&
      (runs.first.first - runs.last.last).distance < 6) {
    final end = runs.removeLast();
    runs.first.t0 = end.t0;
  }
  // the exact meeting place of two neighbouring curves
  final joins = <Offset>[];
  for (var i = 0; i < runs.length; i++) {
    final a = runs[i], b = runs[(i + 1) % runs.length];
    var p = (a.last + b.first) / 2;
    if (a.seg >= 0 && b.seg >= 0) {
      var q = p;
      for (var n = 0; n < 40; n++) {
        final u = pointOn(segs[a.seg].c, segs[a.seg].near(q).$2);
        final v = pointOn(segs[b.seg].c, segs[b.seg].near(u).$2);
        q = v;
      }
      if ((q - p).distance < 6) p = q;
      a.t1 = segs[a.seg].near(p).$2;
      b.t0 = segs[b.seg].near(p).$2;
    } else if (a.seg >= 0) {
      p = pointOn(segs[a.seg].c, a.t1);
    } else if (b.seg >= 0) {
      p = pointOn(segs[b.seg].c, b.t0);
    }
    joins.add(p);
  }
  final out = <Cubic>[];
  for (var i = 0; i < runs.length; i++) {
    final r = runs[i];
    final start = joins[(i - 1 + joins.length) % joins.length], end = joins[i];
    if (r.seg < 0) {
      var from = start;
      for (final p in [...r.loose, end]) {
        out.add([from, from, p, p]);
        from = p;
      }
    } else {
      final c = piece(segs[r.seg].c, r.t0, r.t1);
      final a = start - c[0], b = end - c[3];
      out.add([start, c[1] + a, c[2] + b, end]);
    }
  }
  return out;
}
