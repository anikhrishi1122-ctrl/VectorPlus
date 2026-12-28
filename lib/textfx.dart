// TEXT FX FILE V5
// More outlines, glow, 3D and word colours, with ready-made styles.
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'deco.dart';
import 'editor.dart';
import 'lang.dart';
import 'paint.dart';

/// Extra looks of a text. The first outline is Shape.outline / Shape.stroke.
class TextFx {
  const TextFx(
      {this.rings = const [],
      this.glow = 0,
      this.glowColor = 0xFF00E5FF,
      this.depth = 0,
      this.depthAngle = 45,
      this.depthColor = 0xFF1E1E22,
      this.words = const {},
      this.kern = const {},
      this.box = 0,
      this.boxPad = 16,
      this.boxRound = 0.2});

  /// More outlines, inner first: (thickness, colour).
  final List<(double, int)> rings;
  final double glow, depth, depthAngle;
  final int glowColor, depthColor;

  /// Words with their own colour: word number (from 0) -> colour.
  final Map<int, int> words;

  /// Extra room after one letter: letter number (from 0) -> pixels.
  final Map<int, double> kern;

  /// The highlight box behind the text: colour (0 = none), room, corners.
  final int box;
  final double boxPad, boxRound;

  bool get active =>
      rings.isNotEmpty ||
      glow > 0 ||
      depth > 0 ||
      words.isNotEmpty ||
      kern.isNotEmpty ||
      box != 0;

  double get ringWidth => rings.fold(0.0, (a, r) => a + r.$1);

  /// How far the extra looks can reach outside the first outline.
  double get spread =>
      ringWidth + depth + glow * 2 + (box == 0 ? 0 : boxPad);

  TextFx copy(
          {List<(double, int)>? rings,
          double? glow,
          int? glowColor,
          double? depth,
          double? depthAngle,
          int? depthColor,
          Map<int, int>? words,
          Map<int, double>? kern,
          int? box,
          double? boxPad,
          double? boxRound}) =>
      TextFx(
          rings: rings ?? this.rings,
          glow: glow ?? this.glow,
          glowColor: glowColor ?? this.glowColor,
          depth: depth ?? this.depth,
          depthAngle: depthAngle ?? this.depthAngle,
          depthColor: depthColor ?? this.depthColor,
          words: words ?? this.words,
          kern: kern ?? this.kern,
          box: box ?? this.box,
          boxPad: boxPad ?? this.boxPad,
          boxRound: boxRound ?? this.boxRound);

  /// Used when the text is made bigger or smaller.
  TextFx scaled(double k) => copy(
      rings: [for (final r in rings) (r.$1 * k, r.$2)],
      glow: glow * k,
      depth: depth * k,
      boxPad: boxPad * k,
      kern: {for (final e in kern.entries) e.key: e.value * k});

  Map<String, dynamic> toJson() => {
        'r': [
          for (final r in rings) [r.$1, r.$2]
        ],
        'g': glow,
        'gc': glowColor,
        'd': depth,
        'da': depthAngle,
        'dc': depthColor,
        if (box != 0) ...{'bx': box, 'bp': boxPad, 'br': boxRound},
        if (words.isNotEmpty)
          'wd': {for (final e in words.entries) '${e.key}': e.value},
        if (kern.isNotEmpty)
          'kn': {for (final e in kern.entries) '${e.key}': e.value},
      };

  static TextFx fromJson(dynamic j) => j == null
      ? const TextFx()
      : TextFx(
          rings: [
              for (final r in j['r'] ?? [])
                ((r[0] as num).toDouble(), r[1] as int)
            ],
          glow: (j['g'] as num?)?.toDouble() ?? 0,
          glowColor: j['gc'] ?? 0xFF00E5FF,
          depth: (j['d'] as num?)?.toDouble() ?? 0,
          depthAngle: (j['da'] as num?)?.toDouble() ?? 45,
          depthColor: j['dc'] ?? 0xFF1E1E22,
          box: j['bx'] ?? 0,
          kern: {
            for (final e in (j['kn'] as Map? ?? const {}).entries)
              int.parse(e.key as String): (e.value as num).toDouble()
          },
          boxPad: (j['bp'] as num?)?.toDouble() ?? 16,
          boxRound: (j['br'] as num?)?.toDouble() ?? 0.2,
          words: {
              for (final e in (j['wd'] as Map? ?? const {}).entries)
                int.parse(e.key as String): e.value as int
            });
}

// -- letters (pure) --
/// The letters of a text as a reader sees them. A Bangla joined letter and
/// its vowel signs count as one, so it is never cut apart.
List<String> lettersOf(String text) {
  const joiners = [0x09CD, 0x094D, 0x200D];
  final out = <String>[];
  for (final c in text.characters) {
    if (out.isNotEmpty && joiners.contains(out.last.runes.last)) {
      out.last += c;
    } else {
      out.add(c);
    }
  }
  return out;
}

/// Keeps the spacing next to unchanged letters when the text is edited.
Map<int, double> shiftKern(String old, String now, Map<int, double> kern) {
  final a = lettersOf(old), b = lettersOf(now);
  var front = 0, back = 0;
  while (front < a.length && front < b.length && a[front] == b[front]) {
    front++;
  }
  while (back < a.length - front &&
      back < b.length - front &&
      a[a.length - 1 - back] == b[b.length - 1 - back]) {
    back++;
  }
  return {
    for (final e in kern.entries)
      if (e.key + 1 < front)
        e.key: e.value
      else if (e.key >= a.length - back)
        e.key + b.length - a.length: e.value
  };
}
// -- end letters --

/// The words of a text, in order.
List<String> wordsOf(String text) =>
    [for (final m in RegExp(r'\S+').allMatches(text)) m[0]!];

/// Draws a text from back to front: glow, 3D, outlines, letters.
void paintText(Canvas canvas, Shape s, Offset at, Rect area) {
  final fx = s.fx;
  final edge = s.outline + fx.ringWidth; // outer side of the last outline

  TextPainter line(int color, double reach) => s.paintedWith(Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = reach * 2
    ..color = Color(color));

  /// The whole text in one colour, [reach] thicker on every side.
  List<TextPainter> solid(int color, double reach) => [
        if (reach > 0) line(color, reach),
        s.paintedWith(Paint()..color = Color(color)),
      ];

  if (fx.box != 0) {
    final r = (at & s.textPainter.size).inflate(fx.boxPad);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            r, Radius.circular(r.height / 2 * fx.boxRound)),
        Paint()..color = Color(fx.box));
  }

  if (fx.glow > 0) {
    final light = solid(fx.glowColor, edge + fx.glow / 4);
    final soft = Paint()
      ..imageFilter = ui.ImageFilter.blur(
          sigmaX: fx.glow / 2,
          sigmaY: fx.glow / 2,
          tileMode: TileMode.decal);
    for (var pass = 0; pass < 2; pass++) {
      canvas.saveLayer(null, soft);
      for (final t in light) {
        t.paint(canvas, at);
      }
      canvas.restore();
    }
  }

  if (fx.depth > 0) {
    final side = solid(fx.depthColor, edge);
    final a = fx.depthAngle * math.pi / 180;
    final way = Offset(math.cos(a), math.sin(a));
    final steps = fx.depth.ceil().clamp(1, 60);
    for (var i = steps; i > 0; i--) {
      for (final t in side) {
        t.paint(canvas, at + way * (fx.depth * i / steps));
      }
    }
  }

  var reach = edge;
  for (final ring in fx.rings.reversed) {
    line(ring.$2, reach).paint(canvas, at);
    reach -= ring.$1;
  }
  if (s.outline > 0) s.outlinePainter.paint(canvas, at);
  s.fillPainter(area).paint(canvas, at);
  if (s.deco.pattern != 0) {
    s.paintedWith(patternPaint(s.deco)).paint(canvas, at);
  }
}

/// A ready-made style. Thickness numbers are for letters 100 high.
class _Preset {
  const _Preset(this.name, this.color,
      {this.color2,
      this.outline = 0,
      this.stroke = 0xFF000000,
      this.fx = const TextFx()});
  final String name;
  final int color, stroke;
  final int? color2;
  final double outline;
  final TextFx fx;

  Shape on(Shape s) {
    final k = s.size / 100;
    return s.copy(
        color: Color(color),
        color2: color2 == null ? null : Color(color2!),
        noGradient: color2 == null,
        turnColor: 90,
        radial: false,
        noPicture: true,
        outline: outline * k,
        stroke: Color(stroke),
        fx: fx.scaled(k).copy(kern: s.fx.kern));
  }
}

const _presets = [
  _Preset('Plain', 0xFF000000),
  _Preset('Sticker', 0xFFE53935,
      outline: 7,
      stroke: 0xFFFFFFFF,
      fx: TextFx(rings: [(3, 0xFF1E1E22)])),
  _Preset('Double', 0xFFFFFFFF,
      outline: 4,
      stroke: 0xFF2456D6,
      fx: TextFx(rings: [(4, 0xFFFFFFFF), (4, 0xFF2456D6)])),
  _Preset('Neon', 0xFFFFFFFF,
      outline: 2,
      stroke: 0xFF00E5FF,
      fx: TextFx(glow: 18)),
  _Preset('3D', 0xFFFFC83D,
      outline: 2,
      stroke: 0xFF1E1E22,
      fx: TextFx(depth: 12, depthColor: 0xFFB3541E)),
  _Preset('Gold 3D', 0xFFFFF3B0,
      color2: 0xFFD99A00,
      outline: 2,
      stroke: 0xFF5A3A00,
      fx: TextFx(depth: 10, depthColor: 0xFF7A4E00)),
  _Preset('Thumbnail', 0xFFFFEB3B,
      outline: 9,
      stroke: 0xFF000000,
      fx: TextFx(depth: 8, depthAngle: 90, depthColor: 0xFF000000)),
  _Preset('Fire', 0xFFFFF176,
      color2: 0xFFFF3D00,
      outline: 3,
      stroke: 0xFF3E0000,
      fx: TextFx(glow: 14, glowColor: 0xFFFF6D00)),
  _Preset('Breaking', 0xFFFFFFFF, outline: 14, stroke: 0xFFD50000),
  _Preset('Offer', 0xFFFFEA00, outline: 12, stroke: 0xFF111111),
  _Preset('Vlog', 0xFF111111, outline: 12, stroke: 0xFFFFFFFF),
  _Preset('Cool', 0xFF00E5FF, outline: 10, stroke: 0xFF1A237E),
  _Preset('Gold', 0xFFFFD54F, outline: 8, stroke: 0xFF4E2A00),
];

class TextFxPanel extends StatefulWidget {
  const TextFxPanel(this.shape, this.apply, {super.key});
  final Shape shape;
  final void Function(Shape Function(Shape)) apply;

  @override
  State<TextFxPanel> createState() => _TextFxPanelState();
}

class _TextFxPanelState extends State<TextFxPanel> {
  int tab = 0;
  String open = ''; // which colour shows the full picker
  final chosen = <int>{}; // words picked for colouring

  Shape get s => widget.shape;
  TextFx get fx => s.fx;

  void setFx(TextFx Function(TextFx) f) =>
      widget.apply((x) => x.copy(fx: f(x.fx)));

  Widget slider(String label, double value, double max,
          ValueChanged<double> onChanged) =>
      Row(children: [
        SizedBox(width: 80, child: Text(label)),
        Expanded(
            child: Slider(
                max: math.max(max, value),
                value: math.max(0, value),
                onChanged: onChanged)),
        SizedBox(width: 32, child: Text('${value.round()}')),
      ]);

  Widget colours(String id, int now, ValueChanged<Color> pick) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final v in const [
            0xFF000000, 0xFFFFFFFF, 0xFFE53935, 0xFFF5A623, 0xFFF4D026, //
            0xFF46A75A, 0xFF00E5FF, 0xFF2B7FFF, 0xFF9B51E0, 0xFFE0449A,
          ])
            dot(v, pick),
          IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.palette_outlined),
              onPressed: () =>
                  setState(() => open = open == id ? '' : id)),
        ]),
        if (open == id)
          ColorPicker(Color(now), pick, key: ValueKey(id)),
      ]);

  List<Widget> presets() => [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in _presets)
            InkWell(
              onTap: () => widget.apply(p.on),
              child: Column(children: [
                Container(
                  width: 96,
                  height: 64,
                  color: Colors.white24,
                  child: CustomPaint(painter: _Sample(p, s)),
                ),
                Text(p.name, style: const TextStyle(fontSize: 12)),
              ]),
            ),
        ]),
      ];

  List<Widget> outlines() => [
        Text(tr('Outline 1')),
        slider('Size', s.outline, 60,
            (v) => widget.apply((x) => x.copy(outline: v))),
        colours('o1', s.stroke.toARGB32(),
            (c) => widget.apply((x) => x.copy(stroke: c))),
        for (final (i, ring) in fx.rings.indexed) ...[
          const Divider(),
          Row(children: [
            Text('Outline ${i + 2}'),
            const Spacer(),
            IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () {
                  setState(() => open = '');
                  setFx((f) => f.copy(rings: [...f.rings]..removeAt(i)));
                }),
          ]),
          slider(
              'Size',
              ring.$1,
              60,
              (v) => setFx((f) =>
                  f.copy(rings: [...f.rings]..[i] = (v, f.rings[i].$2)))),
          colours(
              'o${i + 2}',
              ring.$2,
              (c) => setFx((f) => f.copy(
                  rings: [...f.rings]
                    ..[i] = (f.rings[i].$1, c.toARGB32())))),
        ],
        if (fx.rings.length < 3)
          TextButton.icon(
              icon: const Icon(Icons.add),
              label: Text(tr('Add outline')),
              onPressed: () => setFx((f) => f.copy(rings: [
                    ...f.rings,
                    (s.size / 20, f.rings.length.isEven ? 0xFFFFFFFF : 0xFF000000)
                  ]))),
      ];

  List<Widget> glow() => [
        slider('Glow', fx.glow, 60, (v) => setFx((f) => f.copy(glow: v))),
        colours('g', fx.glowColor,
            (c) => setFx((f) => f.copy(glowColor: c.toARGB32()))),
      ];

  List<Widget> depth() => [
        slider('Depth', fx.depth, 80, (v) => setFx((f) => f.copy(depth: v))),
        slider('Direction', fx.depthAngle, 360,
            (v) => setFx((f) => f.copy(depthAngle: v))),
        colours('d', fx.depthColor,
            (c) => setFx((f) => f.copy(depthColor: c.toARGB32()))),
      ];

  List<Widget> words() {
    final list = wordsOf(s.text);
    chosen.removeWhere((i) => i >= list.length);
    void paint(Color c) => setFx((f) => f.copy(words: {
          ...f.words,
          for (final i in chosen) i: c.toARGB32()
        }));
    return [
      Text(both('Tap a word, then pick a colour', 'শব্দে চাপ দিন, তারপর রং বাছুন')),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        for (final (i, word) in list.indexed)
          FilterChip(
              avatar: fx.words.containsKey(i)
                  ? CircleAvatar(backgroundColor: Color(fx.words[i]!))
                  : null,
              showCheckmark: false,
              label: Text(word,
                  style: TextStyle(
                      fontFamily: s.font.isEmpty ? null : s.font)),
              selected: chosen.contains(i),
              onSelected: (on) => setState(() {
                    on ? chosen.add(i) : chosen.remove(i);
                  })),
      ]),
      const SizedBox(height: 12),
      if (chosen.isNotEmpty) ...[
        colours('w', fx.words[chosen.first] ?? s.color.toARGB32(), paint),
        TextButton(
            onPressed: () => setFx((f) => f.copy(words: {
                  for (final e in f.words.entries)
                    if (!chosen.contains(e.key)) e.key: e.value
                })),
            child: Text(tr('Remove colour from chosen words'))),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          // five equal columns, always in one row
          Row(children: [
            for (final (i, name)
                in const ['Preset', 'Outline', 'Glow', '3D', 'Words']
                .indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: ChoiceChip(
                      // the filled colour shows the choice; a tick needs room
                      showCheckmark: false,
                      padding: EdgeInsets.zero,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                      label: SizedBox(
                          width: double.infinity,
                          child: FittedBox(
                              fit: BoxFit.scaleDown, child: Text(name))),
                      selected: tab == i,
                      onSelected: (_) => setState(() {
                            tab = i;
                            open = '';
                          })),
                ),
              ),
          ]),
          const SizedBox(height: 12),
          ...[presets, outlines, glow, depth, words][tab](),
        ],
      );
}

/// The small picture of a style, shown with the user's own font.
class _Sample extends CustomPainter {
  _Sample(this.preset, this.from);
  final _Preset preset;
  final Shape from;

  @override
  void paint(Canvas canvas, Size size) {
    final s = preset.on(Shape('text', [Offset.zero], Colors.black,
        text: 'Aআ', size: 34, font: from.font, bold: true));
    final box = s.textPainter.size;
    canvas.clipRect(Offset.zero & size);
    final at = Offset(
        (size.width - box.width) / 2, (size.height - box.height) / 2);
    paintText(canvas, s, at, at & box);
  }

  @override
  bool shouldRepaint(_Sample old) => old.from.font != from.font;
}
