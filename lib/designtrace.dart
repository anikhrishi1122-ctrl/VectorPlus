// Design trace (test feature): a flat picture becomes shapes in a new project.
// To remove: delete this file, its import and the 'dtrace' lines in editor.dart.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'editor.dart';
import 'lang.dart';
import 'store.dart';

/// Picks a picture, traces it and saves the result as a new project.
Future<void> designTrace(
    BuildContext context, void Function(String) message) async {
  final count = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
            title: Text(both('How many colours?', 'কয়টি রং?')),
            children: [
              for (final n in [3, 5, 8, 12])
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(c, n), child: Text('$n')),
            ],
          ));
  if (count == null) return;
  try {
    // no size or quality limit here: re-saving a photo blurs its edges
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return;
    message(both('Tracing… please wait', 'ট্রেস হচ্ছে… অপেক্ষা করুন'));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final bytes = await file.readAsBytes();
    // the heavy work runs apart, so the screen does not freeze
    final result = await compute(_work, (bytes, count));
    if (result == null) return message('This photo could not be opened');
    final (width, height, small, traced) = result;
    final corners = [Offset.zero, Offset(width, height)];

    final made = <Shape>[
      // the original stays hidden underneath, to compare
      Shape('image', corners, Colors.white,
              width: 0, picture: await Picture.load(base64Encode(small)))
          .copy(hidden: true),
      // the commonest colour is the background
      Shape(
          'poly',
          [
            Offset.zero,
            Offset(width, 0),
            Offset(width, height),
            Offset(0, height)
          ],
          Color(traced.background),
          width: 0),
      for (final t in traced.shapes)
        Shape(
            'pen',
            [
              for (var i = 0; i < t.points.length; i += 2)
                Offset(t.points[i], t.points[i + 1])
            ],
            Color(t.colour),
            // a hair-thin border of the same colour closes gaps between pieces
            stroke: Color(t.colour),
            width: traced.seam,
            closed: true,
            breaks: t.breaks),
    ];

    final prefs = await Store.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    await prefs.setString(
        'doc_$now',
        jsonEncode({
          'w': width,
          'h': height,
          'time': now,
          's': [for (final s in made) s.toJson()],
        }));
    message(both('New project made. Go back to the first screen',
        'নতুন প্রজেক্ট তৈরি হয়েছে। প্রথম পাতায় ফিরে দেখুন'));
  } catch (_) {
    message(both('Could not trace this picture', 'ছবিটি ট্রেস করা গেল না'));
  }
}

/// Opens the picture, keeps it at most 1600 wide or tall, and traces it.
(double, double, Uint8List, Traced)? _work((Uint8List, int) job) {
  var source = img.decodeImage(job.$1);
  if (source == null) return null;
  source = img.bakeOrientation(source);
  if (math.max(source.width, source.height) > 1600) {
    source = source.width >= source.height
        ? img.copyResize(source,
            width: 1600, interpolation: img.Interpolation.average)
        : img.copyResize(source,
            height: 1600, interpolation: img.Interpolation.average);
  }
  // traced at a bigger size, so thin letters do not break up
  var big = source;
  final long = math.max(source.width, source.height);
  if (long < 3000) {
    final f = 3000 / long;
    big = img.copyResize(source,
        width: (source.width * f).round(),
        height: (source.height * f).round(),
        interpolation: img.Interpolation.cubic);
  }
  final w = big.width, h = big.height;
  final rgb = Uint8List(w * h * 3);
  var k = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final p = big.getPixel(x, y);
      rgb[k++] = p.r.toInt();
      rgb[k++] = p.g.toInt();
      rgb[k++] = p.b.toInt();
    }
  }
  final traced = traceColours(rgb, w, h, job.$2, source.width / w);
  return (
    source.width.toDouble(),
    source.height.toDouble(),
    Uint8List.fromList(img.encodeJpg(source, quality: 90)),
    traced
  );
}

// ---- CORE (plain Dart) ----

/// One finished piece: points as x,y pairs in groups of anchor, in, out.
class TracedShape {
  TracedShape(this.colour, this.points, this.breaks, this.area);
  final int colour;
  final List<double> points;
  final List<int> breaks;
  final double area;
}

class Traced {
  Traced(this.background, this.shapes, this.seam);
  final int background;
  final List<TracedShape> shapes;
  final double seam;
}

typedef P = math.Point<double>;

Traced traceColours(Uint8List rgb, int w, int h, int count, double scale) {
  final n = w * h;
  int far(int i, List<int> c) {
    final r = rgb[i * 3] - c[0], g = rgb[i * 3 + 1] - c[1];
    final b = rgb[i * 3 + 2] - c[2];
    return r * r + g * g + b * b;
  }

  // flat pixels look like their neighbours; soft edge pixels do not
  final flat = Uint8List(n);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      var same = true;
      for (final j in [
        if (x > 1) i - 2,
        if (x < w - 2) i + 2,
        if (y > 1) i - 2 * w,
        if (y < h - 2) i + 2 * w
      ]) {
        final c = [rgb[j * 3], rgb[j * 3 + 1], rgb[j * 3 + 2]];
        if (far(i, c) > 300) {
          same = false;
          break;
        }
      }
      if (same) flat[i] = 1;
    }
  }

  // main colours come from the flat parts only, so edge mixtures are not picked
  var sample = [for (var i = 0; i < n; i += 37) if (flat[i] == 1) i];
  if (sample.length < 200) sample = [for (var i = 0; i < n; i += 37) i];
  List<int> at(int i) => [rgb[i * 3], rgb[i * 3 + 1], rgb[i * 3 + 2]];
  final colours = [at(sample.first)];
  while (colours.length < count) {
    var best = sample.first;
    var most = -1;
    for (final i in sample) {
      var d = 1 << 30;
      for (final c in colours) {
        d = math.min(d, far(i, c));
      }
      if (d > most) {
        most = d;
        best = i;
      }
    }
    if (most < 900) break;
    colours.add(at(best));
  }
  int nearest(int i) {
    var a = 0, d = far(i, colours[0]);
    for (var c = 1; c < colours.length; c++) {
      final e = far(i, colours[c]);
      if (e < d) {
        d = e;
        a = c;
      }
    }
    return a;
  }

  for (var round = 0; round < 8; round++) {
    final sum = List.generate(colours.length, (_) => [0, 0, 0, 0]);
    for (final i in sample) {
      final s = sum[nearest(i)];
      s[0] += rgb[i * 3];
      s[1] += rgb[i * 3 + 1];
      s[2] += rgb[i * 3 + 2];
      s[3]++;
    }
    for (var c = 0; c < colours.length; c++) {
      final s = sum[c];
      if (s[3] > 0) {
        colours[c] = [s[0] ~/ s[3], s[1] ~/ s[3], s[2] ~/ s[3]];
      }
    }
  }

  // two almost equal shades become one, so no faint patches appear
  for (var i = colours.length - 1; i > 0; i--) {
    for (var j = 0; j < i; j++) {
      var d = 0;
      for (var k = 0; k < 3; k++) {
        d += (colours[i][k] - colours[j][k]) * (colours[i][k] - colours[j][k]);
      }
      if (d < 900) {
        colours.removeAt(i);
        break;
      }
    }
  }

  // every pixel: colour [first], partly mixed with colour [second]
  final label = Uint8List(n);
  for (var i = 0; i < n; i++) {
    label[i] = nearest(i);
  }
  final first = Uint8List.fromList(label);
  final second = Uint8List.fromList(label);
  final cover = Float32List(n)..fillRange(0, n, 1);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      if (flat[i] == 1) continue;
      final near = <int>{};
      for (var dy = -3; dy <= 3; dy += 3) {
        for (var dx = -3; dx <= 3; dx += 3) {
          final xx = x + dx, yy = y + dy;
          if (xx >= 0 && yy >= 0 && xx < w && yy < h) {
            near.add(label[yy * w + xx]);
          }
        }
      }
      if (near.length < 2) continue;
      // which two neighbour colours is this pixel a mixture of?
      var best = double.infinity;
      var a = label[i], b = label[i], t = 0.0;
      final list = near.toList();
      for (var p = 0; p < list.length; p++) {
        for (var q = p + 1; q < list.length; q++) {
          final ca = colours[list[p]], cb = colours[list[q]];
          var dot = 0.0, len = 0.0;
          for (var k = 0; k < 3; k++) {
            dot += (rgb[i * 3 + k] - ca[k]) * (cb[k] - ca[k]);
            len += (cb[k] - ca[k]) * (cb[k] - ca[k]);
          }
          final u = len == 0 ? 0.0 : (dot / len).clamp(0.0, 1.0);
          var off = 0.0;
          for (var k = 0; k < 3; k++) {
            final d = rgb[i * 3 + k] - (ca[k] + (cb[k] - ca[k]) * u);
            off += d * d;
          }
          if (off < best) {
            best = off;
            a = list[p];
            b = list[q];
            t = u;
          }
        }
      }
      if (best > 2500) continue; // a real colour of its own
      first[i] = t <= 0.5 ? a : b;
      second[i] = t <= 0.5 ? b : a;
      cover[i] = t <= 0.5 ? 1 - t : t;
    }
  }

  final size = List.filled(colours.length, 0);
  for (var i = 0; i < n; i++) {
    size[first[i]]++;
  }
  var back = 0;
  for (var c = 1; c < colours.length; c++) {
    if (size[c] > size[back]) back = c;
  }
  int argb(int c) =>
      0xFF000000 | colours[c][0] << 16 | colours[c][1] << 8 | colours[c][2];

  final shapes = <TracedShape>[];
  final field = Float32List(n);
  for (var c = 0; c < colours.length; c++) {
    if (c == back || size[c] == 0) continue;
    for (var i = 0; i < n; i++) {
      field[i] = first[i] == c
          ? cover[i]
          : (second[i] == c && cover[i] < 1 ? 1 - cover[i] : 0);
    }
    _pieces(_contours(field, w, h), argb(c), scale, shapes);
  }
  final joined = _joinSmall(shapes, math.max(w, h) * scale);
  // big pieces first, so smaller ones lie on top
  joined.sort((a, b) => b.area.compareTo(a.area));
  return Traced(
      argb(back),
      joined.length > 500 ? joined.sublist(0, 500) : joined,
      math.max(0.6, scale * 0.8));
}

/// Small neighbouring pieces of one colour (the letters of a line) become one
/// shape. [long] is the longer side of the page.
List<TracedShape> _joinSmall(List<TracedShape> all, double long) {
  final limit = long * 0.04;
  final out = <TracedShape>[];
  final small = <(TracedShape, math.Rectangle<double>)>[];
  for (final s in all) {
    var l = double.infinity, t = double.infinity;
    var r = -double.infinity, b = -double.infinity;
    for (var i = 0; i < s.points.length; i += 2) {
      l = math.min(l, s.points[i]);
      r = math.max(r, s.points[i]);
      t = math.min(t, s.points[i + 1]);
      b = math.max(b, s.points[i + 1]);
    }
    if (b - t > limit || r - l > limit * 2) {
      out.add(s);
    } else {
      small.add((s, math.Rectangle(l, t, r - l, b - t)));
    }
  }
  small.sort((a, b) => a.$2.left.compareTo(b.$2.left));
  final lines = <(List<TracedShape>, math.Rectangle<double>)>[];
  for (final (s, box) in small) {
    var found = false;
    for (var i = 0; i < lines.length; i++) {
      final (list, line) = lines[i];
      final middle = box.top + box.height / 2;
      if (list.first.colour == s.colour &&
          box.left - line.right < limit * 0.6 &&
          middle > line.top - limit * 0.2 &&
          middle < line.bottom + limit * 0.2) {
        list.add(s);
        lines[i] = (list, line.boundingBox(box));
        found = true;
        break;
      }
    }
    if (!found) lines.add(([s], box));
  }
  for (final (list, _) in lines) {
    final points = <double>[];
    final breaks = <int>[];
    var area = 0.0;
    for (final s in list) {
      final start = points.length ~/ 6;
      if (start > 0) breaks.add(start);
      breaks.addAll([for (final k in s.breaks) start + k]);
      points.addAll(s.points);
      area = math.max(area, s.area);
    }
    out.add(TracedShape(list.first.colour, points, breaks, area));
  }
  return out;
}

/// Closed outlines where the field crosses one half (marching squares).
List<List<P>> _contours(Float32List f, int w, int h) {
  double v(int x, int y) =>
      x < 0 || y < 0 || x >= w || y >= h ? 0 : f[y * w + x];
  final row = w + 3;
  final next = <int, int>{};
  final place = <int, P>{};
  // key of a cell side: 2*(corner) for a level side, +1 for an upright side
  int key(int x, int y, bool upright) =>
      ((y + 1) * row + (x + 1)) * 2 + (upright ? 1 : 0);
  for (var y = -1; y < h; y++) {
    for (var x = -1; x < w; x++) {
      final a = v(x, y), b = v(x + 1, y), c = v(x + 1, y + 1), d = v(x, y + 1);
      final ia = a >= 0.5, ib = b >= 0.5, ic = c >= 0.5, id = d >= 0.5;
      if (ia == ib && ib == ic && ic == id) continue;
      double cut(double p, double q) => (0.5 - p) / (q - p);
      // going round the cell: where the outline enters and leaves
      final ins = <int>[], outs = <int>[];
      void side(bool from, bool to, int k, P Function() at) {
        if (from == to) return;
        (from ? outs : ins).add(k);
        place[k] ??= at();
      }

      side(ia, ib, key(x, y, false), () => P(x + 0.5 + cut(a, b), y + 0.5));
      side(ib, ic, key(x + 1, y, true), () => P(x + 1.5, y + 0.5 + cut(b, c)));
      side(ic, id, key(x, y + 1, false),
          () => P(x + 1.5 - cut(c, d), y + 1.5));
      side(id, ia, key(x, y, true), () => P(x + 0.5, y + 1.5 - cut(d, a)));
      if (ins.length == 1) {
        next[outs[0]] = ins[0];
      } else {
        // two diagonal corners: ins and outs are in going-round order
        final middle = (a + b + c + d) / 4 >= 0.5;
        final swap = ia ? !middle : middle;
        next[outs[0]] = ins[swap ? 1 : 0];
        next[outs[1]] = ins[swap ? 0 : 1];
      }
    }
  }
  final loops = <List<P>>[];
  while (next.isNotEmpty) {
    var k = next.keys.first;
    final loop = <P>[];
    while (next.containsKey(k)) {
      loop.add(place[k]!);
      k = next.remove(k)!;
    }
    if (loop.length > 5) loops.add(loop);
  }
  return loops;
}

double _area(List<P> p) {
  var a = 0.0;
  for (var i = 0; i < p.length; i++) {
    final u = p[i], v = p[(i + 1) % p.length];
    a += u.x * v.y - v.x * u.y;
  }
  return a / 2;
}

bool _inside(P q, List<P> p) {
  var odd = false;
  for (var i = 0; i < p.length; i++) {
    final a = p[i], b = p[(i + 1) % p.length];
    if ((a.y > q.y) != (b.y > q.y) &&
        q.x < a.x + (q.y - a.y) / (b.y - a.y) * (b.x - a.x)) {
      odd = !odd;
    }
  }
  return odd;
}

/// Turns the outlines of one colour into shapes with their holes.
void _pieces(
    List<List<P>> loops, int colour, double scale, List<TracedShape> out) {
  final all = [for (final l in loops) (l, _area(l))]
    ..removeWhere((e) => e.$2.abs() < 8) // skip dust
    ..sort((a, b) => b.$2.abs().compareTo(a.$2.abs()));
  if (all.isEmpty) return;
  // the biggest loop of a colour is always an outer one
  final sign = all.first.$2.sign;
  final holes = <int, List<List<P>>>{};
  for (final (loop, area) in all) {
    if (area.sign == sign) continue;
    for (var i = all.length - 1; i >= 0; i--) {
      if (all[i].$2.sign == sign &&
          all[i].$2.abs() > area.abs() &&
          _inside(loop.first, all[i].$1)) {
        (holes[i] ??= []).add(loop);
        break;
      }
    }
  }
  for (var i = 0; i < all.length; i++) {
    if (all[i].$2.sign != sign) continue;
    final points = <double>[];
    final breaks = <int>[];
    for (final ring in [all[i].$1, ...?holes[i]]) {
      if (points.isNotEmpty) breaks.add(points.length ~/ 6);
      for (final node in _curves(ring)) {
        for (final p in node) {
          points.addAll([p.x * scale, p.y * scale]);
        }
      }
    }
    out.add(TracedShape(
        colour, points, breaks, all[i].$2.abs() * scale * scale));
  }
}

P _unit(P p) => p.magnitude == 0 ? const P(0, 0) : p * (1 / p.magnitude);
double _dot(P a, P b) => a.x * b.x + a.y * b.y;

/// A closed outline as smooth curves. Each node is [anchor, in, out].
/// Real corners stay sharp.
List<List<P>> _curves(List<P> raw) {
  final n = raw.length;
  P get(List<P> p, int i) => p[(i % n + n) % n];
  final reach = math.min(6, math.max(2, n ~/ 8));
  // how sharply the outline turns at every point
  final bend = [
    for (var i = 0; i < n; i++)
      math.acos(_dot(_unit(raw[i] - get(raw, i - reach)),
              _unit(get(raw, i + reach) - raw[i]))
          .clamp(-1.0, 1.0))
  ];
  final corners = <int>[];
  for (var i = 0; i < n; i++) {
    if (bend[i] < 0.75) continue;
    var top = true;
    for (var j = 1; j <= reach && top; j++) {
      top = bend[i] >= bend[(i - j + n) % n] && bend[i] > bend[(i + j) % n];
    }
    if (top) corners.add(i);
  }
  // smooth the small shake, but never move a corner
  var p = raw;
  for (var pass = 0; pass < 3; pass++) {
    final old = p;
    p = [
      for (var i = 0; i < n; i++)
        corners.contains(i)
            ? old[i]
            : (get(old, i - 1) + old[i] * 2 + get(old, i + 1)) * 0.25
    ];
  }
  final sharp = corners.toSet();
  final ends = corners.length >= 2
      ? corners
      : {
          if (corners.isNotEmpty) corners.first,
          for (var k = 0; k < 4; k++)
            ((corners.isEmpty ? 0 : corners.first) + k * n ~/ 4) % n
        }.toList()
    ..sort();

  final cubics = <List<P>>[];
  for (var e = 0; e < ends.length; e++) {
    final a = ends[e], b = ends[(e + 1) % ends.length];
    final length = (b - a + n) % n == 0 ? n : (b - a + n) % n;
    final part = [for (var i = 0; i <= length; i++) get(p, a + i)];
    final m = math.min(4, length);
    // at a smooth joint both sides share one direction
    final t1 = sharp.contains(a)
        ? _unit(part[m] - part[0])
        : _unit(get(p, a + 3) - get(p, a - 3));
    final t2 = sharp.contains(b)
        ? _unit(part[length - m] - part[length])
        : _unit(get(p, b - 3) - get(p, b + 3));
    _fit(part, t1, t2, cubics, 0);
  }
  return [
    for (var i = 0; i < cubics.length; i++)
      [cubics[i][0], cubics[(i - 1 + cubics.length) % cubics.length][2], cubics[i][1]]
  ];
}

/// Fits one Bezier curve to the points; splits where it is not close enough.
void _fit(List<P> d, P t1, P t2, List<List<P>> out, int depth) {
  final first = d.first, last = d.last;
  final third = first.distanceTo(last) / 3;
  if (d.length <= 2) {
    out.add([first, first + t1 * third, last + t2 * third, last]);
    return;
  }
  final u = <double>[0];
  for (var i = 1; i < d.length; i++) {
    u.add(u.last + d[i].distanceTo(d[i - 1]));
  }
  for (var i = 0; i < u.length; i++) {
    u[i] /= u.last == 0 ? 1 : u.last;
  }
  var c00 = 0.0, c01 = 0.0, c11 = 0.0, x0 = 0.0, x1 = 0.0;
  for (var i = 0; i < d.length; i++) {
    final s = u[i], r = 1 - s;
    final a = t1 * (3 * r * r * s), b = t2 * (3 * r * s * s);
    final rest = d[i] -
        first * (r * r * r + 3 * r * r * s) -
        last * (3 * r * s * s + s * s * s);
    c00 += _dot(a, a);
    c01 += _dot(a, b);
    c11 += _dot(b, b);
    x0 += _dot(a, rest);
    x1 += _dot(b, rest);
  }
  final det = c00 * c11 - c01 * c01;
  var k1 = det == 0 ? third : (x0 * c11 - x1 * c01) / det;
  var k2 = det == 0 ? third : (c00 * x1 - c01 * x0) / det;
  final most = u.isEmpty ? third : third * 4;
  if (k1 < 0.01 || k2 < 0.01 || k1 > most || k2 > most) k1 = k2 = third;
  final c = [first, first + t1 * k1, last + t2 * k2, last];
  var worst = 0.0, split = d.length ~/ 2;
  for (var i = 1; i < d.length - 1; i++) {
    final s = u[i], r = 1 - s;
    final q = c[0] * (r * r * r) +
        c[1] * (3 * r * r * s) +
        c[2] * (3 * r * s * s) +
        c[3] * (s * s * s);
    final away = q.distanceTo(d[i]);
    if (away > worst) {
      worst = away;
      split = i;
    }
  }
  if (worst <= 1.3 || d.length < 5 || depth > 14) {
    out.add(c);
    return;
  }
  split = split.clamp(2, d.length - 3);
  final middle = _unit(d[split - 2] - d[split + 2]);
  _fit(d.sublist(0, split + 1), t1, middle, out, depth + 1);
  _fit(d.sublist(split), middle * -1, t2, out, depth + 1);
}
