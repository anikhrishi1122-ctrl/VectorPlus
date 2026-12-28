// Design check for thumbnails and logos. Works offline, by simple rules.
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'editor.dart';
import 'lang.dart';

typedef Fix = List<Shape> Function(List<Shape>);

/// One problem. [key] names rule and item; [fix] is null for advice only.
class Finding {
  Finding(this.key, this.text, [this.fix, this.cost = 12]);
  final String key, text;
  final int cost; // points taken from the score
  final Fix? fix;
}

/// Makes [s] bigger or smaller around its middle, then moves it by [move].
Shape _resize(Shape s, double f, [Offset move = Offset.zero]) {
  final mid = s.box.center;
  final n = s.copy(
      points: [for (final q in s.points) mid + (q - mid) * f],
      size: s.size * f,
      width: s.width * f,
      outline: s.outline * f,
      shadow: s.shadow * f,
      blur: s.blur * f);
  final back = mid + move - n.box.center;
  return n.copy(points: [for (final q in n.points) q + back]);
}

Fix _swap(Shape old, Shape made) =>
    (list) => [for (final x in list) identical(x, old) ? made : x];

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

double _area(Rect r) =>
    r.width <= 0 || r.height <= 0 ? 0 : r.width * r.height;

/// A wide, low, filled box: the kind a short text sits on.
bool _isBar(Shape s, Size page) =>
    (s.type == 'rect' || (s.type == 'poly' && s.points.length == 4)) &&
    s.angle.abs() < 0.02 &&
    s.color.opacity > 0 &&
    s.box.width > s.box.height * 2.5 &&
    s.box.height < page.height * 0.3 &&
    s.box.width < page.width * 0.9;

/// Puts [s] just under [mark] (under = drawn earlier).
List<Shape> _under(List<Shape> list, Shape s, Shape mark) {
  final out = [...list]..remove(s);
  out.insert(out.indexOf(mark), s);
  return out;
}

/// A fresh layout for a thumbnail: texts in one column, the last one on its
/// bar, the other shapes together on the other side. Locked things stay.
List<Shape> _arrange(List<Shape> list, Size page) {
  bool backdrop(Shape s) =>
      s.box.width >= page.width * 0.9 && s.box.height >= page.height * 0.9;
  final free = [
    for (final s in list)
      if (!s.hidden && !s.locked && !backdrop(s)) s
  ];
  final texts = [
    for (final s in free)
      if (s.type == 'text') s
  ]..sort((a, b) => a.box.center.dy.compareTo(b.box.center.dy));
  final bars = [
    for (final s in free)
      if (_isBar(s, page)) s
  ];
  // the smallest text goes to the bottom, on the bar
  Shape? last;
  if (texts.length > 1) {
    last = texts.reduce((a, b) => a.size <= b.size ? a : b);
    texts
      ..remove(last)
      ..add(last);
  }
  final bar = last != null && bars.isNotEmpty ? bars.first : null;
  final decor = [
    for (final s in free)
      if (s.type != 'text' && !identical(s, bar)) s
  ];

  final wide = page.width > page.height * 1.2;
  final W = page.width, H = page.height;
  final column = wide
      ? Rect.fromLTWH(W * 0.06, H * 0.08, W * 0.55, H * 0.84)
      : Rect.fromLTWH(W * 0.08, H * 0.06, W * 0.84, H * 0.5);
  final side = wide
      ? Rect.fromLTWH(W * 0.64, H * 0.12, W * 0.32, H * 0.66)
      : Rect.fromLTWH(W * 0.15, H * 0.6, W * 0.7, H * 0.34);
  final area = decor.isEmpty && wide
      ? Rect.fromLTWH(W * 0.08, H * 0.08, W * 0.84, H * 0.84)
      : column;
  final made = <Shape, Shape>{};

  if (texts.isNotEmpty) {
    final biggest = texts.map((s) => s.size).reduce(math.max);
    var sized = [
      for (final s in texts)
        () {
          final straight = s.copy(angle: 0);
          final tall = identical(s, last) && texts.length > 2
              ? 0.11
              : (s.size == biggest ? 0.24 : 0.18);
          final f = math.min(area.width * 0.96 / straight.box.width,
              H * tall / straight.box.height);
          return _resize(straight, f);
        }()
    ];
    final gap = H * 0.05;
    final total = sized.fold<double>(0, (n, s) => n + s.box.height) +
        gap * (sized.length - 1);
    if (total > area.height) {
      sized = [for (final s in sized) _resize(s, area.height / total)];
    }
    var y = area.center.dy - math.min(total, area.height) / 2;
    for (var i = 0; i < sized.length; i++) {
      final s = sized[i];
      final onBar = bar != null && identical(texts[i], last);
      final pad = onBar ? s.box.height * 0.3 : 0.0;
      final left = area.left + (onBar ? pad * 2 : 0);
      final moved =
          _resize(s, 1, Offset(left, y + pad) - s.box.topLeft);
      made[texts[i]] = moved;
      if (onBar) {
        final to = Rect.fromLTRB(area.left, moved.box.top - pad,
            moved.box.right + pad * 2, moved.box.bottom + pad);
        final from = bar.box;
        made[bar] = bar.copy(points: [
          for (final q in bar.points)
            Offset(to.left + (q.dx - from.left) / from.width * to.width,
                to.top + (q.dy - from.top) / from.height * to.height)
        ]);
      }
      y += s.box.height + gap;
    }
  }

  if (decor.isNotEmpty) {
    final boxes = [for (final s in decor) s.visual];
    final all = boxes.reduce((a, b) => a.expandToInclude(b));
    // up to three shapes are stacked on one centre; more keep their places
    final stack = decor.length <= 3;
    final big = stack
        ? Size(boxes.map((b) => b.width).reduce(math.max),
            boxes.map((b) => b.height).reduce(math.max))
        : all.size;
    final f = math.min(side.width / big.width, side.height / big.height);
    for (final s in decor) {
      final mid = stack
          ? side.center
          : side.center + (s.box.center - all.center) * f;
      made[s] = _resize(s, f, mid - s.box.center);
    }
  }

  final out = [for (final s in list) made[s] ?? s];
  // order: shapes, then the bar, then the texts; larger shapes lie lower
  final front = <Shape>[
    if (decor.length <= 3)
      ...([for (final s in decor) made[s]!]..sort(
          (a, b) => _area(b.box).compareTo(_area(a.box)))),
    if (decor.length > 3)
      for (final s in decor) made[s]!,
    if (bar != null) made[bar]!,
    for (final s in texts) made[s]!,
  ];
  out.removeWhere((s) => front.any((t) => identical(s, t)));
  return [...out, ...front];
}

/// The average colour of the page inside [box], drawn from [below].
Future<Color?> _behind(List<Shape> below, Size page, Rect box) async {
  final area = box.intersect(Offset.zero & page);
  if (area.width < 1 || area.height < 1) return null;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(16 / area.width, 16 / area.height)
    ..translate(-area.left, -area.top);
  ArtPainter(below, -1).paint(canvas, page);
  final image = await recorder.endRecording().toImage(16, 16);
  final data = await image.toByteData();
  image.dispose();
  if (data == null) return null;
  var r = 0, g = 0, b = 0;
  for (var i = 0; i < 1024; i += 4) {
    r += data.getUint8(i);
    g += data.getUint8(i + 1);
    b += data.getUint8(i + 2);
  }
  return Color.fromARGB(255, r ~/ 256, g ~/ 256, b ~/ 256);
}

Future<List<Finding>> analyze(List<Shape> shapes, Size page, bool logo) async {
  final found = <Finding>[];
  final all = [
    for (final s in shapes)
      if (!s.hidden) s
  ];
  bool backdrop(Shape s) =>
      s.box.width >= page.width * 0.9 && s.box.height >= page.height * 0.9;
  final items = [
    for (final s in all)
      if (!backdrop(s)) s
  ];
  final texts = [
    for (final s in all)
      if (s.type == 'text' && !s.locked) s
  ]..sort((a, b) => b.size.compareTo(a.size));
  if (all.isEmpty) {
    return [Finding('empty', both('The page is empty', 'পাতা খালি'))];
  }
  final short = page.shortestSide;

  if ({for (final s in texts) s.font}.length > 2) {
    final main = texts.first.font;
    found.add(Finding(
        'fonts',
        both('Too many fonts. Use one or two', 'ফন্ট বেশি। এক-দুটি রাখুন'),
        (list) => [
              for (final x in list)
                x.type == 'text' && !x.locked ? x.copy(font: main) : x
            ]));
  }

  if (logo) {
    if (items.isNotEmpty) {
      final box = items.map((s) => s.box).reduce((a, b) => a.expandToInclude(b));
      final fill = math.max(box.width / page.width, box.height / page.height);
      final centre = (Offset.zero & page).center;
      if (fill > 0.86 ||
          fill < 0.5 ||
          (box.center - centre).distance > short * 0.03) {
        final f = 0.74 / fill;
        found.add(Finding(
            'frame',
            both('Logo should be centred with even space around it',
                'লোগো মাঝখানে, চারপাশে সমান ফাঁকা থাকা ভালো'),
            (list) => [
                  for (final x in list)
                    items.contains(x) && !x.locked
                        ? _resize(x, f,
                            centre + (x.box.center - box.center) * f - x.box.center)
                        : x
                ]));
      }
    }
    final colours = {
      for (final s in items)
        if (s.type != 'image') s.color.value
    };
    if (colours.length > 3) {
      found.add(Finding('colours',
          both('More than 3 colours. Use fewer', '৩টির বেশি রং। কমান')));
    }
    if (items.length > 12) {
      found.add(Finding('busy',
          both('Too many parts. Simplify', 'অংশ বেশি। সহজ করুন')));
    }
    for (var i = 0; i < items.length; i++) {
      final s = items[i];
      if (s.locked || s.type == 'image') continue;
      if (s.type == 'text' && s.size < short * 0.07) {
        found.add(Finding(
            'small$i',
            both('"${s.text}" disappears in a small icon',
                '"${s.text}" ছোট আইকনে পড়া যাবে না'),
            _swap(s, _resize(s, short * 0.08 / s.size))));
      }
      if (s.type != 'text' && s.width > 0 && s.width < short * 0.008) {
        found.add(Finding(
            'thin$i',
            both('A very thin line', 'একটি দাগ খুব সরু'),
            _swap(s, s.copy(width: short * 0.01))));
      }
    }
    return found;
  }

  // thumbnail
  if (!all.any((s) => s.type == 'image')) {
    found.add(Finding('photo',
        both('Add a photo or face; it draws the eye', 'ছবি বা মুখ দিন, চোখে পড়বে')));
  }
  if (texts.isEmpty) {
    found.add(Finding(
        'title', both('Add a short title', 'ছোট একটি শিরোনাম দিন')));
  }
  if (texts.fold<int>(0, (n, s) => n + s.text.trim().split(RegExp(r'\s+')).length) >
      8) {
    found.add(Finding('words',
        both('Too many words. Keep 3 to 6', 'শব্দ বেশি। ৩–৬টি রাখুন')));
  }
  if (texts.length > 1 && texts[1].size > texts[0].size * 0.85) {
    found.add(Finding(
        'order',
        both('One text should clearly be the biggest',
            'একটি লেখা স্পষ্টভাবে বড় হওয়া উচিত'),
        _swap(texts[1], _resize(texts[1], texts[0].size * 0.65 / texts[1].size))));
  }
  for (var i = 0; i < texts.length; i++) {
    final s = texts[i];
    final name = '"${s.text.split('\n').first}"';
    if (s.angle.abs() > 0.14) {
      found.add(Finding(
          'tilt$i',
          both('$name is tilted', '$name বাঁকা হয়ে আছে'),
          _swap(s, s.copy(angle: 0))));
    }
    final at = shapes.indexOf(s);
    for (final o in items) {
      if (o.type == 'text' || o.locked || shapes.indexOf(o) < at) continue;
      if (_area(o.visual.intersect(s.visual)) > _area(s.visual) * 0.15) {
        found.add(Finding(
            'cover$i',
            both('A shape covers $name', 'একটি শেপ $name-কে ঢেকে দিচ্ছে'),
            (list) => _under(list, o, s),
            18));
        break;
      }
    }
  }
  for (var i = 0; i < items.length; i++) {
    final s = items[i];
    if (s.type == 'text' || s.type == 'image' || s.locked) continue;
    final seen = _area(s.visual.intersect(Offset.zero & page));
    if (seen < _area(s.visual) * 0.97) {
      final box = s.visual;
      final f = math.min(1.0,
          math.min(page.width / box.width, page.height / box.height) * 0.92);
      final halfW = box.width * f / 2, halfH = box.height * f / 2;
      final to = Offset(box.center.dx.clamp(halfW, page.width - halfW),
          box.center.dy.clamp(halfH, page.height - halfH));
      found.add(Finding(
          'out$i',
          both('A shape goes outside the page', 'একটি শেপ পাতার বাইরে চলে গেছে'),
          _swap(s, _resize(s, f, to - box.center)),
          8));
    }
  }
  if (texts.length > 1) {
    final small = texts.last;
    for (final o in items) {
      if (!_isBar(o, page) || o.locked) continue;
      if (texts.any((t) => o.box.contains(t.box.center))) continue;
      found.add(Finding(
          'bar',
          both('A bar has no text on it', 'একটি বারের ওপরে কোনো লেখা নেই'),
          (list) {
            final moved = _resize(o, 1, small.box.center - o.box.center);
            final out = [for (final x in list) identical(x, o) ? moved : x];
            return _under(out, moved, small);
          },
          15));
      break;
    }
  }
  final safe = (Offset.zero & page).deflate(short * 0.04);
  for (var i = 0; i < texts.length; i++) {
    final s = texts[i];
    final box = s.box;
    final name = '"${s.text.split('\n').first}"';
    if (s.size < page.height * 0.08) {
      found.add(Finding(
          'small$i',
          both('$name is too small for a phone', '$name ফোনে খুব ছোট দেখাবে'),
          _swap(s, _resize(s, page.height * 0.1 / s.size))));
    }
    if (box.left < safe.left ||
        box.top < safe.top ||
        box.right > safe.right ||
        box.bottom > safe.bottom) {
      final f = math.min(1.0,
          math.min(safe.width / box.width, safe.height / box.height));
      final w = box.width * f / 2, h = box.height * f / 2;
      final to = Offset(
          box.center.dx.clamp(safe.left + w, math.max(safe.left + w, safe.right - w)),
          box.center.dy.clamp(safe.top + h, math.max(safe.top + h, safe.bottom - h)));
      found.add(Finding(
          'edge$i',
          both('$name is too near the edge', '$name কিনারার খুব কাছে'),
          _swap(s, _resize(s, f, to - box.center))));
    }
    final badge = Rect.fromLTRB(
        page.width * 0.8, page.height * 0.84, page.width, page.height);
    if (page.width > page.height && box.overlaps(badge)) {
      found.add(Finding(
          'badge$i',
          both('$name is under the YouTube time box',
              '$name YouTube-এর সময়ের ঘরে ঢাকা পড়বে'),
          _swap(s,
              _resize(s, 1, Offset(0, badge.top - box.bottom - short * 0.01)))));
    }
    final at = shapes.indexOf(s);
    final back = await _behind(shapes.sublist(0, at), page, box);
    if (back != null &&
        _contrast(s.color, back) < 4.5 &&
        (s.outline < s.size * 0.04 || _contrast(s.color, s.stroke) < 4.5)) {
      final edge = s.color.computeLuminance() > 0.35
          ? const Color(0xFF101014)
          : Colors.white;
      found.add(Finding(
          'read$i',
          both('$name is hard to read on this background',
              '$name পেছনের রঙে ভালো পড়া যায় না'),
          _swap(
              s,
              s.copy(
                  stroke: edge,
                  outline: s.size * 0.09,
                  shadow: s.size * 0.05,
                  blur: s.size * 0.06))));
    }
    for (var j = 0; j < i; j++) {
      final other = texts[j].visual;
      final mine = s.visual;
      if (_area(mine.intersect(other)) >
          math.min(_area(mine), _area(other)) * 0.08) {
        final below = other.bottom + short * 0.02 - mine.top;
        final above = other.top - short * 0.02 - mine.bottom;
        final dy = other.bottom + mine.height < safe.bottom ? below : above;
        found.add(Finding(
            'over$i',
            both('$name covers another text', '$name অন্য লেখার ওপরে পড়েছে'),
            _swap(s, _resize(s, 1, Offset(0, dy))),
            22));
        break;
      }
    }
  }
  return found;
}

/// The list of problems with fix buttons. Pulls up to 80% of the screen.
Future<void> showAnalyzer(BuildContext context, Size page,
    List<Shape> Function() read, void Function(List<Shape>) write) async {
  final logo = await showDialog<bool>(
      context: context,
      builder: (c) => SimpleDialog(
            title: Text(both('Analyse design', 'ডিজাইন বিশ্লেষণ')),
            children: [
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, false),
                  child: Text(both('Thumbnail', 'থাম্বনেইল'))),
              SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, true),
                  child: Text(both('Logo', 'লোগো'))),
            ],
          ));
  if (logo == null || !context.mounted) return;
  var result = analyze(read(), page, logo);
  var busy = false;

  /// Fixes one after another, each rule once, as a single undo step.
  Future<void> fixAll() async {
    var list = read();
    final done = <String>{};
    for (var n = 0; n < 30; n++) {
      final next = (await analyze(list, page, logo))
          .where((f) => f.fix != null && !done.contains(f.key));
      if (next.isEmpty) break;
      done.add(next.first.key);
      list = next.first.fix!(list);
    }
    if (done.isNotEmpty) write(list);
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    barrierColor: Colors.black12,
    builder: (c) => StatefulBuilder(
      builder: (c, setSheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.45,
        maxChildSize: 0.8,
        builder: (c, scroll) => FutureBuilder<List<Finding>>(
          future: result,
          builder: (c, snap) {
            final list = snap.data;
            if (list == null || busy) {
              return const Center(child: CircularProgressIndicator());
            }
            final score =
                  math.max(0, 100 - list.fold<int>(0, (n, f) => n + f.cost));
            return ListView(controller: scroll, children: [
              ListTile(
                title: Text(both('Score: $score / 100', 'স্কোর: $score / ১০০')),
                subtitle: list.isEmpty
                    ? Text(both('No problem found', 'কোনো সমস্যা পাওয়া যায়নি'))
                    : null,
                trailing: list.any((f) => f.fix != null)
                    ? FilledButton(
                        onPressed: () async {
                          setSheet(() => busy = true);
                          await fixAll();
                          if (!c.mounted) return;
                          setSheet(() {
                            busy = false;
                            result = analyze(read(), page, logo);
                          });
                        },
                        child: Text(both('Fix all', 'সব ঠিক করো')))
                    : null,
              ),
              if (!logo)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: OutlinedButton.icon(
                      onPressed: () => setSheet(() {
                            write(_arrange(read(), page));
                            result = analyze(read(), page, logo);
                          }),
                      icon: const Icon(Icons.dashboard_customize_outlined),
                      label: Text(both('Arrange again', 'নতুন করে সাজিয়ে দাও'))),
                ),
              for (final f in list)
                ListTile(
                  leading: Icon(f.fix == null
                      ? Icons.lightbulb_outline
                      : Icons.warning_amber),
                  title: Text(f.text),
                  trailing: f.fix == null
                      ? null
                      : TextButton(
                          onPressed: () => setSheet(() {
                                write(f.fix!(read()));
                                result = analyze(read(), page, logo);
                              }),
                          child: Text(both('Fix', 'ঠিক করো'))),
                ),
            ]);
          },
        ),
      ),
    ),
  );
}
