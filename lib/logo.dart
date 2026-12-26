// LOGO FILE V1
// Point editing, equal spacing, shape library and badges.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'editor.dart';

// ---------- math ----------

/// An anchor point with its two handles.
typedef Node = ({Offset p, Offset i, Offset o});

Node corner(Offset p) => (p: p, i: p, o: p);

/// Adds a point in the middle of the line after [at]; the look stays.
List<Node> addNode(List<Node> list, int at, bool closed) {
  final next = [...list];
  final a = !closed && at >= next.length - 1 ? next.length - 2 : at;
  final b = (a + 1) % next.length;
  final from = next[a], to = next[b];
  Offset half(Offset x, Offset y) => (x + y) / 2;
  if (from.o == from.p && to.i == to.p) {
    next.insert(a + 1, corner(half(from.p, to.p)));
    return next;
  }
  final ab = half(from.p, from.o), bc = half(from.o, to.i);
  final cd = half(to.i, to.p);
  final abc = half(ab, bc), bcd = half(bc, cd);
  next[a] = (p: from.p, i: from.i, o: ab);
  next[b] = (p: to.p, i: cd, o: to.o);
  next.insert(a + 1, (p: half(abc, bcd), i: abc, o: bcd));
  return next;
}

/// Round bend through point [at], following its two neighbours.
Node smoothNode(List<Node> list, int at, bool closed) {
  final n = list.length, p = list[at].p;
  final before = closed || at > 0 ? list[(at + n - 1) % n].p : p;
  final after = closed || at < n - 1 ? list[(at + 1) % n].p : p;
  final d = after - before;
  if (d.distance == 0) return list[at];
  final way = d / d.distance;
  return (
    p: p,
    i: p - way * ((p - before).distance / 3),
    o: p + way * ((after - p).distance / 3)
  );
}

/// Where each item should move so the gaps between them are equal.
/// Items are (start, length) along one direction.
List<double> spaceOut(List<(double, double)> items) {
  final move = List<double>.filled(items.length, 0);
  if (items.length < 3) return move;
  final order = [for (var i = 0; i < items.length; i++) i]
    ..sort((a, b) => (items[a].$1 + items[a].$2 / 2)
        .compareTo(items[b].$1 + items[b].$2 / 2));
  final first = items.map((e) => e.$1).reduce(math.min);
  final last = items.map((e) => e.$1 + e.$2).reduce(math.max);
  final gap = (last - first - items.fold(0.0, (s, e) => s + e.$2)) /
      (items.length - 1);
  var x = first;
  for (final i in order) {
    move[i] = x - items[i].$1;
    x += items[i].$2 + gap;
  }
  return move;
}

// ---------- shapes ----------

/// op: 'add', 'delete', 'corner' or 'smooth' on anchor number [at].
/// Gives null when that cannot be done.
Shape? editPoint(Shape x, int at, String op) {
  if (!const ['poly', 'pen', 'line', 'pencil'].contains(x.type)) return null;
  if (x.breaks.isNotEmpty) return _editPart(x, at, op);
  final bezier = x.type == 'pen';
  final closed = x.type == 'poly' || (bezier && x.closed);
  var list = <Node>[
    if (bezier)
      for (var i = 0; i + 2 < x.points.length; i += 3)
        (p: x.points[i], i: x.points[i + 1], o: x.points[i + 2])
    else
      for (final p in x.points) corner(p)
  ];
  if (at < 0 || at >= list.length || list.length < 2) return null;
  var type = x.type;
  switch (op) {
    case 'add':
      list = addNode(list, at, closed);
      if (type == 'line') type = 'pencil';
    case 'delete':
      if (list.length <= (closed ? 3 : 2)) return null;
      list.removeAt(at);
    case 'corner':
      list[at] = corner(list[at].p);
    case 'smooth':
      list[at] = smoothNode(list, at, closed);
      type = 'pen';
    default:
      return null;
  }
  final points = [
    for (final n in list)
      if (type == 'pen') ...[n.p, n.i, n.o] else n.p
  ];
  var next = x.copy(points: points);
  if (type != x.type) {
    final j = next.toJson();
    j['t'] = type;
    j['z'] = closed;
    next = Shape.fromJson(j);
  }
  // keep a turned shape in its place
  final k = x.box.center - next.box.center;
  return next.shift(k - turn(k, Offset.zero, x.angle));
}

/// The same, inside one part of outlined letters.
Shape? _editPart(Shape x, int at, String op) {
  if (at < 0) return null;
  for (final (from, to) in x.parts) {
    if (at >= to) continue;
    // edit this part alone, then put it back
    final j = x.toJson()
      ..remove('bk')
      ..['a'] = 0.0
      ..['p'] = [
        for (final q in x.points.sublist(from * 3, to * 3)) ...[q.dx, q.dy]
      ];
    final part = editPoint(Shape.fromJson(j), at - from, op);
    if (part == null) return null;
    final grown = part.points.length ~/ 3 - (to - from);
    final next = x.copy(points: [
      ...x.points.sublist(0, from * 3),
      ...part.points,
      ...x.points.sublist(to * 3),
    ], breaks: [
      for (final b in x.breaks) b >= to ? b + grown : b
    ]);
    final k = x.box.center - next.box.center;
    return next.shift(k - turn(k, Offset.zero, x.angle));
  }
  return null;
}

List<Offset> _ring(int n, [double inner = 1]) => [
      for (var i = 0; i < n; i++)
        Offset(
            0.5 +
                (i.isOdd ? inner : 1) *
                    0.5 *
                    math.sin(i * 2 * math.pi / n),
            0.5 -
                (i.isOdd ? inner : 1) *
                    0.5 *
                    math.cos(i * 2 * math.pi / n))
    ];

List<Offset> _xy(List<double> v) =>
    [for (var i = 0; i < v.length; i += 2) Offset(v[i], v[i + 1])];

/// name -> (curved?, points in a 1 x 1 square).
/// Curved shapes list: point, handle in, handle out.
final library = <String, (bool, List<Offset>)>{
  'Heart': (true, _xy([
    .5, .25, .4, .02, .6, .02, //
    .98, .3, .98, .04, .98, .55, //
    .5, .95, .7, .75, .3, .75, //
    .02, .3, .02, .55, .02, .04,
  ])),
  'Shield': (true, _xy([
    .5, .02, .35, .12, .65, .12, //
    .94, .16, .8, .16, .94, .16, //
    .94, .5, .94, .5, .94, .75, //
    .5, .98, .72, .9, .28, .9, //
    .06, .5, .06, .75, .06, .5, //
    .06, .16, .06, .16, .2, .16,
  ])),
  'Drop': (true, _xy([
    .5, .02, .38, .22, .62, .22, //
    .85, .65, .85, .45, .85, .84, //
    .5, .98, .7, .98, .3, .98, //
    .15, .65, .15, .84, .15, .45,
  ])),
  'Bubble': (false, _xy([
    0, .05, 1, .05, 1, .75, .45, .75, .2, .98, .25, .75, 0, .75
  ])),
  'Banner': (false, _xy([
    0, .3, 1, .3, .88, .5, 1, .7, 0, .7, .12, .5
  ])),
  'Bookmark': (false, _xy([.2, 0, .8, 0, .8, 1, .5, .76, .2, 1])),
  'Diamond': (false, _ring(4)),
  'Hexagon': (false, _ring(6)),
  'Octagon': (false, _ring(8)),
  'Burst': (false, _ring(24, .7)),
  'Seal': (false, _ring(48, .9)),
  'Sparkle': (false, _ring(8, .3)),
  'Cross': (false, _xy([
    .35, 0, .65, 0, .65, .35, 1, .35, 1, .65, .65, .65, //
    .65, 1, .35, 1, .35, .65, 0, .65, 0, .35, .35, .35
  ])),
  'Bolt': (false, _xy([
    .6, 0, .15, .58, .45, .58, .35, 1, .85, .4, .55, .4
  ])),
  'Check': (false, _xy([
    0, .55, .15, .4, .38, .62, .85, .15, 1, .3, .38, .92
  ])),
  'Chevron': (false, _xy([
    .15, 0, .55, 0, 1, .5, .55, 1, .15, 1, .6, .5
  ])),
};

Shape libraryShape(String name, Rect r, Color color,
    {Color line = const Color(0xFF000000), double width = 0}) {
  final (curved, unit) = library[name]!;
  return Shape(
      curved ? 'pen' : 'poly',
      [
        for (final p in unit)
          Offset(r.left + p.dx * r.width, r.top + p.dy * r.height)
      ],
      color,
      closed: true,
      stroke: line,
      width: width);
}

// ---------- badges ----------

const badgeNames = ['Circle', 'Shield', 'Seal', 'Ribbon'];

/// A ready logo badge of side [d] around [c]. All parts share one group.
List<Shape> badge(String name, Offset c, double d, int group) {
  Rect r(double k, [double dy = 0]) => Rect.fromCenter(
      center: c + Offset(0, d * dy), width: d * k, height: d * k);
  Shape oval(double k, int color, {int line = 0, double width = 0}) => Shape(
      'oval', [r(k).topLeft, r(k).bottomRight], Color(color),
      stroke: Color(line), width: d * width);
  Shape text(String value, double dy, double size, int color) {
    final s = Shape('text', [Offset.zero], Color(color),
        text: value,
        size: d * size,
        width: 0,
        bold: true,
        font: 'HindSiliguri');
    final z = s.textPainter.size;
    return s.shift(c + Offset(-z.width / 2, d * dy - z.height / 2));
  }

  const dark = 0xFF1E1E22, gold = 0xFFFFC83D, white = 0xFFFFFFFF;
  final parts = switch (name) {
    'Shield' => [
        libraryShape('Shield', r(1), const Color(dark)),
        libraryShape('Shield', r(.86), const Color(0x00000000),
            line: const Color(gold), width: d * .02),
        text('BRAND', -.04, .17, white),
        text('EST. 2026', .15, .07, gold),
      ],
    'Seal' => [
        libraryShape('Seal', r(1), const Color(gold)),
        oval(.78, dark),
        oval(.68, 0, line: gold, width: .012),
        text('সেরা মান', -.03, .13, white),
        text('১০০%', .15, .08, gold),
      ],
    'Ribbon' => [
        oval(.82, 0xFF2456D6),
        oval(.72, 0, line: white, width: .015),
        libraryShape('Banner', r(1.2, .12), const Color(gold)),
        text('BRAND NAME', .12, .11, dark),
        text('★★★', -.17, .1, white),
      ],
    _ => [
        oval(1, dark),
        oval(.86, 0, line: gold, width: .02),
        text('BRAND', -.05, .18, white),
        text('আপনার স্লোগান', .15, .07, gold),
      ],
  };
  return [for (final s in parts) s.copy(group: group)];
}

/// Grid of ready shapes or badges; gives back the tapped name.
Widget libraryGrid(bool badges, void Function(String) onPick) =>
    GridView.count(
      shrinkWrap: true,
      crossAxisCount: badges ? 2 : 4,
      padding: const EdgeInsets.all(12),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: [
        for (final name in badges ? badgeNames : library.keys)
          InkWell(
            onTap: () => onPick(name),
            child: Column(children: [
              Expanded(
                child: FittedBox(
                  child: SizedBox(
                    width: 130,
                    height: 130,
                    child: CustomPaint(
                        painter: ArtPainter(
                            badges
                                ? badge(name, const Offset(65, 65), 104, 1)
                                : [
                                    libraryShape(
                                        name,
                                        const Rect.fromLTWH(15, 15, 100, 100),
                                        const Color(0xFFFF7A3D))
                                  ],
                            -1,
                            background: false)),
                  ),
                ),
              ),
              Text(name, style: const TextStyle(fontSize: 12)),
            ]),
          ),
      ],
    );
