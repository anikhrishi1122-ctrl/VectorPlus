import 'lang.dart';
import 'cmyk.dart';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'store.dart';
import 'editor.dart';

const gradientSets = [
  [0xFFFF5F6D, 0xFFFFC371],
  [0xFFF12711, 0xFFF5AF19],
  [0xFFFF5F7E, 0xFF6A82FB],
  [0xFF8E2DE2, 0xFF4A00E0],
  [0xFF2193B0, 0xFF6DD5ED],
  [0xFF11998E, 0xFF38EF7D],
];

/// Arrow, dot, square and diamond ends of an open line.
List<Path> lineHeads(Shape s) {
  if (!s.isLine || (s.headA == 0 && s.headB == 0)) return [];
  final ms = s.path.computeMetrics().toList();
  if (ms.isEmpty) return [];
  final size = math.max(s.width, 2) * 3 * s.headSize;
  Path head(int kind, Offset at, Offset dir) {
    final d = dir * (size / 2), n = Offset(-d.dy, d.dx);
    if (kind == 2) {
      return Path()..addOval(Rect.fromCircle(center: at, radius: size / 2));
    }
    return Path()
      ..addPolygon([
        if (kind == 1) ...[at + d, at - d + n, at - d - n],
        if (kind == 3) ...[at + d + n, at - d + n, at - d - n, at + d - n],
        if (kind == 4) ...[at + d, at + n, at - d, at - n],
      ], true);
  }

  final a = ms.first.getTangentForOffset(0);
  final b = ms.last.getTangentForOffset(ms.last.length);
  return [
    if (s.headA > 0 && a != null) head(s.headA, a.position, -a.vector),
    if (s.headB > 0 && b != null) head(s.headB, b.position, b.vector),
  ];
}

// A custom width is kept inside [Shape.profile]: 100 plus five numbers
// (0 to 20, meaning 0% to 200%) written in base 21.
List<int> widthPoints(int profile) {
  var v = profile - 100;
  return [
    for (var i = 0; i < 5; i++, v ~/= 21) v % 21
  ];
}

int packWidths(List<int> points) =>
    100 + points.reversed.fold(0, (int sum, p) => sum * 21 + p);

double _widthAt(int profile, double t) {
  final p = widthPoints(profile);
  final at = (t * 4).clamp(0.0, 3.999);
  final i = at.floor();
  final k = at - i;
  final soft = k * k * (3 - 2 * k);
  return (p[i] + (p[i + 1] - p[i]) * soft) / 10;
}

/// Outline of a border whose width changes along the line.
/// profile: 1 both ends thin, 2 thin start, 3 thin end, 4 swell.
List<List<Offset>> profileShapes(Shape s) {
  final w = math.max(s.width, 2).toDouble();
  final out = <List<Offset>>[];
  for (final m in s.path.computeMetrics()) {
    final n = (m.length / 3).ceil().clamp(8, 600);
    final left = <Offset>[], right = <Offset>[];
    for (var i = 0; i <= n; i++) {
      final t = i / n;
      final at = m.getTangentForOffset(m.length * t);
      if (at == null) continue;
      final f = switch (s.profile) {
        >= 100 => _widthAt(s.profile, t),
        1 => math.sin(math.pi * t),
        2 => math.min(1.0, t / 0.6),
        3 => math.min(1.0, (1 - t) / 0.6),
        _ => 0.6 + 0.9 * math.sin(math.pi * t),
      };
      final side = Offset(-at.vector.dy, at.vector.dx) * (w * f / 2);
      left.add(at.position + side);
      right.add(at.position - side);
    }
    out.add([...left, ...right.reversed]);
  }
  return out;
}

/// The last colours that were used.
Future<List<int>> recentColours() async {
  final p = await Store.getInstance();
  return List<int>.from(jsonDecode(p.getString('recent') ?? '[]'));
}

Future<void> addRecent(Color c) async {
  final list = await recentColours();
  final v = c.toARGB32();
  list
    ..remove(v)
    ..insert(0, v);
  final p = await Store.getInstance();
  await p.setString('recent', jsonEncode(list.take(10).toList()));
}

Widget dot(int v, ValueChanged<Color> onPick) => GestureDetector(
      onTap: () => onPick(Color(v)),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
            color: Color(v),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white24)),
      ),
    );

/// The most common colours of a photo from the phone.
Future<List<int>> coloursFromImage() async {
  final file = await ImagePicker()
      .pickImage(source: ImageSource.gallery, maxWidth: 80, maxHeight: 80);
  if (file == null) return [];
  final codec = await ui.instantiateImageCodec(await file.readAsBytes(),
      targetWidth: 60);
  final image = (await codec.getNextFrame()).image;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (data == null) return [];
  final Uint8List px = data.buffer.asUint8List();
  final count = <int, int>{};
  for (var i = 0; i + 3 < px.length; i += 4) {
    if (px[i + 3] < 128) continue;
    // group colours that look nearly the same
    final key = (px[i] >> 5) << 6 | (px[i + 1] >> 5) << 3 | px[i + 2] >> 5;
    count[key] = (count[key] ?? 0) + 1;
  }
  final keys = count.keys.toList()
    ..sort((a, b) => count[b]!.compareTo(count[a]!));
  return [
    for (final k in keys.take(8))
      0xFF000000 |
          ((k >> 6) * 32 + 16) << 16 |
          (((k >> 3) & 7) * 32 + 16) << 8 |
          ((k & 7) * 32 + 16)
  ];
}

/// A colour field that is dragged with a finger.
class _Pad extends StatelessWidget {
  const _Pad(this.height, this.layers, this.x, this.y, this.onMove);
  final double height, x, y;
  final List<Gradient> layers;
  final void Function(double, double) onMove;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, box) {
        final w = box.maxWidth;
        void at(Offset p) => onMove(
            (p.dx / w).clamp(0.0, 1.0), (p.dy / height).clamp(0.0, 1.0));
        return GestureDetector(
          onTapDown: (d) => at(d.localPosition),
          onVerticalDragUpdate: (d) => at(d.localPosition),
          onHorizontalDragUpdate: (d) => at(d.localPosition),
          child: SizedBox(
            height: height,
            child: Stack(clipBehavior: Clip.none, children: [
              for (final g in layers)
                Positioned.fill(
                    child: DecoratedBox(
                        decoration: BoxDecoration(
                            gradient: g,
                            borderRadius: BorderRadius.circular(10)))),
              Positioned(
                left: x * w - 9,
                top: y * height - 9,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: const [BoxShadow(blurRadius: 3)]),
                ),
              ),
            ]),
          ),
        );
      });
}

/// Colour square, colour bar, see-through bar and hex code.
class ColorPicker extends StatefulWidget {
  const ColorPicker(this.color, this.onPick,
      {super.key, this.middle = const [], this.more = true});
  final Color color;
  final ValueChanged<Color> onPick;
  final List<Widget> middle; // shown right under the colour code box
  final bool more; // CMYK, RGB, Harmony, Image

  @override
  State<ColorPicker> createState() => _ColorPickerState();
}

class _ColorPickerState extends State<ColorPicker> {
  late HSVColor hsv = HSVColor.fromColor(widget.color);
  late int sent = widget.color.toARGB32();
  int harmony = -1;
  List<int> fromImage = [];

  static const harmonies = [
    ('Complement', [180.0]),
    ('Analogous', [-30.0, 30.0]),
    ('Triadic', [120.0, 240.0]),
    ('Split', [150.0, 210.0]),
    ('Tetradic', [90.0, 180.0, 270.0]),
    ('Mono', <double>[]),
  ];

  List<int> get matching => [
        if (harmony == 5)
          for (final v in [0.35, 0.55, 0.75, 1.0])
            hsv.withValue(v).toColor().toARGB32()
        else
          for (final turn in harmonies[harmony].$2)
            hsv.withHue((hsv.hue + turn) % 360).toColor().toARGB32()
      ];

  @override
  void didUpdateWidget(ColorPicker old) {
    super.didUpdateWidget(old);
    // keep the colour bar in place while the colour is black or grey
    if (widget.color.toARGB32() != sent) {
      sent = widget.color.toARGB32();
      hsv = HSVColor.fromColor(widget.color);
    }
  }

  void use(HSVColor next) {
    setState(() => hsv = next);
    sent = next.toColor().toARGB32();
    widget.onPick(next.toColor());
  }

  @override
  Widget build(BuildContext context) {
    final pure = HSVColor.fromAHSV(1, hsv.hue, 1, 1).toColor();
    final solid = hsv.withAlpha(1).toColor();
    final hex = (solid.toARGB32() & 0xFFFFFF)
        .toRadixString(16)
        .padLeft(6, '0')
        .toUpperCase();
    return Column(children: [
      _Pad(
          150,
          [
            LinearGradient(colors: [Colors.white, pure]),
            const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0xFF000000)]),
          ],
          hsv.saturation,
          1 - hsv.value,
          (x, y) => use(hsv.withSaturation(x).withValue(1 - y))),
      const SizedBox(height: 14),
      _Pad(
          18,
          [
            LinearGradient(colors: [
              for (var h = 0; h <= 360; h += 60)
                HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor()
            ])
          ],
          hsv.hue / 360,
          0.5,
          (x, _) => use(hsv.withHue(x * 360))),
      const SizedBox(height: 14),
      _Pad(
          18,
          [
            LinearGradient(colors: [solid.withValues(alpha: 0), solid])
          ],
          hsv.alpha,
          0.5,
          (x, _) => use(hsv.withAlpha(x))),
      const SizedBox(height: 10),
      TextFormField(
        key: ValueKey(hex),
        initialValue: hex,
        maxLength: 6,
        decoration: const InputDecoration(
            prefixText: '# ', counterText: '', isDense: true, filled: true),
        onFieldSubmitted: (t) {
          final v = int.tryParse(t, radix: 16);
          if (v != null && t.length == 6) {
            use(HSVColor.fromColor(Color(0xFF000000 | v)));
          }
        },
      ),
      ...widget.middle,
      if (widget.more)
        CmykBox(solid, (c) => use(HSVColor.fromColor(c).withAlpha(hsv.alpha)),
            key: ValueKey('cmyk$hex')),
      if (widget.more)
        ExpansionTile(
        title: const Text('RGB, Harmony, Image',
            style: TextStyle(fontSize: 13)),
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        children: [
          for (final (i, name) in const ['R', 'G', 'B'].indexed)
            Row(children: [
              Text(name),
              Expanded(
                child: Slider(
                    max: 255,
                    value: ((solid.toARGB32() >> (16 - 8 * i)) & 255)
                        .toDouble(),
                    onChanged: (v) {
                      final shift = 16 - 8 * i;
                      final rgb = (solid.toARGB32() & ~(255 << shift)) |
                          (v.round() << shift);
                      use(HSVColor.fromColor(Color(rgb))
                          .withAlpha(hsv.alpha));
                    }),
              ),
              SizedBox(
                  width: 28,
                  child: Text(
                      '${(solid.toARGB32() >> (16 - 8 * i)) & 255}',
                      style: const TextStyle(fontSize: 12))),
            ]),
          Wrap(spacing: 6, children: [
            for (final (i, h) in harmonies.indexed)
              ChoiceChip(
                  label: Text(h.$1),
                  selected: harmony == i,
                  onSelected: (_) => setState(() => harmony = i)),
          ]),
          if (harmony >= 0)
            Wrap(spacing: 8, children: [
              for (final v in matching) dot(v, widget.onPick)
            ]),
          TextButton.icon(
              icon: const Icon(Icons.image_outlined),
              label: Text(tr('Colors from image')),
              onPressed: () async {
                try {
                  final found = await coloursFromImage();
                  if (mounted) setState(() => fromImage = found);
                } catch (_) {}
              }),
          Wrap(spacing: 8, children: [
            for (final v in fromImage) dot(v, widget.onPick)
          ]),
        ],
      ),
    ]);
  }
}

/// Type the four printing inks, 0 to 100.
class CmykBox extends StatefulWidget {
  const CmykBox(this.color, this.onPick, {super.key});
  final Color color;
  final ValueChanged<Color> onPick;

  @override
  State<CmykBox> createState() => _CmykBoxState();
}

class _CmykBoxState extends State<CmykBox> {
  late final boxes = () {
    final c = widget.color;
    return [
      for (final v in separate(c.r, c.g, c.b))
        TextEditingController(text: '${(v * 100).round()}')
    ];
  }();

  @override
  void dispose() {
    for (final b in boxes) {
      b.dispose();
    }
    super.dispose();
  }

  void apply() {
    final v = [
      for (final b in boxes)
        (double.tryParse(b.text) ?? 0).clamp(0, 100) / 100
    ];
    widget.onPick(Color(0xFF000000 | inkColour(v[0], v[1], v[2], v[3])));
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
        title: const Text('CMYK', style: TextStyle(fontSize: 13)),
        tilePadding: EdgeInsets.zero,
        shape: const Border(),
        children: [
          Row(children: [
            for (var i = 0; i < 4; i++)
              Expanded(
                  child: Padding(
                padding: const EdgeInsets.all(3),
                child: TextField(
                  controller: boxes[i],
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                      labelText: 'CMYK'[i], isDense: true, filled: true),
                ),
              )),
            IconButton(onPressed: apply, icon: const Icon(Icons.check)),
          ]),
        ],
      );
}
