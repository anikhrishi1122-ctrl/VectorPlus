// DECO FILE V2
// Warp / perspective, fill patterns and ready colour palettes.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'editor.dart';
import 'lang.dart';
import 'paint.dart';

// ---------- math ----------

const warpNames = [
  'None', 'Arc', 'Arch top', 'Bulge', 'Wave', 'Flag', 'Rise', 'Perspective' //
];

/// Where the point (u, v) of a 1 x 1 box goes. a and b are -1..1.
(double, double) warpPoint(
    int kind, double a, double b, double u, double v) {
  final t = 2 * u - 1, hill = 1 - t * t;
  return switch (kind) {
    1 => (u, v - a * 0.5 * hill),
    2 => (u, v - a * 0.5 * hill * (1 - v)),
    3 => (u, 0.5 + (v - 0.5) * (1 + a * 0.8 * hill)),
    4 => (u, v + a * 0.25 * math.sin(u * 2 * math.pi)),
    5 => (u, v + a * 0.35 * u * math.sin(u * 2 * math.pi)),
    6 => (u, v - a * (u - 0.5)),
    7 => (
        0.5 + (u - 0.5) * (1 + b * 1.2 * (v - 0.5)),
        0.5 + (v - 0.5) * (1 + a * 1.2 * (u - 0.5))
      ),
    _ => (u, v),
  };
}

int _light(int c) =>
    ((c >> 16) & 255) * 299 + ((c >> 8) & 255) * 587 + (c & 255) * 114;

/// Which new colour every used colour becomes: dark stays dark, light
/// stays light. See-through amounts are kept.
Map<int, int> recolorMap(Iterable<int> used, List<int> palette) {
  final old = {
    for (final c in used)
      if (c >>> 24 != 0) c & 0xFFFFFF
  }.toList()
    ..sort((a, b) => _light(a).compareTo(_light(b)));
  final next = [for (final c in palette) c & 0xFFFFFF]
    ..sort((a, b) => _light(a).compareTo(_light(b)));
  int pick(int i) => old.length == 1
      ? palette.first & 0xFFFFFF
      : next[(i * (next.length - 1) / (old.length - 1)).round()];
  return {
    for (final c in used)
      if (c >>> 24 != 0)
        c: (c & 0xFF000000) | pick(old.indexOf(c & 0xFFFFFF))
  };
}

const palettes = <(String, List<int>)>[
  ('Royal', [0xFF1B1F3B, 0xFF53357A, 0xFFB4418E, 0xFFF2C14E, 0xFFFFF8E7]),
  ('Ocean', [0xFF0077B6, 0xFF03045E, 0xFF00B4D8, 0xFF90E0EF, 0xFFFFFFFF]),
  ('Nature', [0xFF2D6A4F, 0xFF1B4332, 0xFF74C69D, 0xFFD8F3DC, 0xFFFFB703]),
  ('Food', [0xFFD62828, 0xFF3D0C02, 0xFFF77F00, 0xFFFCBF49, 0xFFFFF3D6]),
  ('Tech', [0xFF2563EB, 0xFF0F172A, 0xFF22D3EE, 0xFFA5B4FC, 0xFFF8FAFC]),
  ('Candy', [0xFFFF5D8F, 0xFF6A4C93, 0xFFFFCA3A, 0xFF8AC926, 0xFFFFFFFF]),
  ('Mono', [0xFF111111, 0xFF444444, 0xFF888888, 0xFFCCCCCC, 0xFFFFFFFF]),
  ('বাংলা', [0xFF006A4E, 0xFFF42A41, 0xFF0B3D2E, 0xFFFFD166, 0xFFFFF8E7]),
];

// ---------- stored on a shape ----------

const patternNames = [
  'None', 'Dots', 'Stripes', 'Diagonal', 'Grid', 'Checker', 'Zigzag' //
];

class Deco {
  const Deco(
      {this.warp = 0,
      this.bend = 0.5,
      this.bend2 = 0,
      this.pattern = 0,
      this.color = 0x80FFFFFF,
      this.size = 40});
  final int warp, pattern, color;
  final double bend, bend2, size;

  bool get active => warp != 0 || pattern != 0;

  Deco copy(
          {int? warp,
          double? bend,
          double? bend2,
          int? pattern,
          int? color,
          double? size}) =>
      Deco(
          warp: warp ?? this.warp,
          bend: bend ?? this.bend,
          bend2: bend2 ?? this.bend2,
          pattern: pattern ?? this.pattern,
          color: color ?? this.color,
          size: size ?? this.size);

  Map<String, dynamic> toJson() => {
        'w': warp,
        'a': bend,
        'b': bend2,
        'p': pattern,
        'c': color,
        's': size
      };

  static Deco fromJson(dynamic j) => j == null
      ? const Deco()
      : Deco(
          warp: j['w'] ?? 0,
          bend: (j['a'] as num?)?.toDouble() ?? 0.5,
          bend2: (j['b'] as num?)?.toDouble() ?? 0,
          pattern: j['p'] ?? 0,
          color: j['c'] ?? 0x80FFFFFF,
          size: (j['s'] as num?)?.toDouble() ?? 40);
}

// ---------- drawing ----------

final _tiles = <(int, int), ui.Image>{};

ui.Image _tile(int kind, int color) => _tiles.putIfAbsent((kind, color), () {
      const s = 128.0;
      final recorder = ui.PictureRecorder();
      final c = Canvas(recorder);
      final fill = Paint()..color = Color(color);
      final line = Paint()
        ..color = Color(color)
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.22;
      switch (kind) {
        case 1:
          c.drawCircle(const Offset(s / 2, s / 2), s * 0.24, fill);
        case 2:
          c.drawRect(const Rect.fromLTWH(0, 0, s / 2, s), fill);
        case 3:
          c.drawPath(
              Path()
                ..addPolygon(const [Offset(0, 0), Offset(s / 2, 0),
                  Offset(0, s / 2)], true)
                ..addPolygon(const [Offset(s, 0), Offset(s, s / 2),
                  Offset(s / 2, s), Offset(0, s)], true),
              fill);
        case 4:
          c.drawRect(const Rect.fromLTWH(0, 0, s, s * 0.12), fill);
          c.drawRect(const Rect.fromLTWH(0, s * 0.12, s * 0.12, s * 0.88), fill);
        case 5:
          c.drawRect(const Rect.fromLTWH(0, 0, s / 2, s / 2), fill);
          c.drawRect(const Rect.fromLTWH(s / 2, s / 2, s / 2, s / 2), fill);
        default:
          c.drawPath(
              Path()
                ..moveTo(-s / 4, s * 0.25)
                ..lineTo(s / 4, s * 0.75)
                ..lineTo(s * 0.75, s * 0.25)
                ..lineTo(s * 1.25, s * 0.75),
              line);
      }
      return recorder.endRecording().toImageSync(s.toInt(), s.toInt());
    });

/// Paint that repeats the pattern of [d].
Paint patternPaint(Deco d) {
  final k = d.size / 128;
  return Paint()
    ..shader = ui.ImageShader(
        _tile(d.pattern, d.color),
        TileMode.repeated,
        TileMode.repeated,
        Float64List.fromList(
            [k, 0, 0, 0, 0, k, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
        filterQuality: FilterQuality.medium);
}

/// Draws [content] into a picture, then bends that picture over a mesh.
/// [box] is the shape, [area] is everything it paints.
/// [sharp] is how many screen dots there are to one unit of the canvas.
void paintWarped(Canvas canvas, Deco d, Rect box, Rect area,
    void Function(Canvas) content,
    {double sharp = 1}) {
  if (box.width <= 0 || box.height <= 0) return content(canvas);
  final m = canvas.getTransform();
  var k = math.sqrt(m[0] * m[0] + m[1] * m[1]) * sharp;
  k = math.min(k, 3072 / area.longestSide).clamp(0.05, 8.0);
  final wide = math.max(1, (area.width * k).ceil());
  final high = math.max(1, (area.height * k).ceil());
  final recorder = ui.PictureRecorder();
  content(Canvas(recorder)
    ..scale(k)
    ..translate(-area.left, -area.top));
  final picture = recorder.endRecording();
  final image = picture.toImageSync(wide, high);

  const columns = 32, rows = 16;
  final places = <Offset>[], texture = <Offset>[];
  for (var j = 0; j <= rows; j++) {
    for (var i = 0; i <= columns; i++) {
      final x = area.left + area.width * i / columns;
      final y = area.top + area.height * j / rows;
      final (u, v) = warpPoint(d.warp, d.bend, d.bend2,
          (x - box.left) / box.width, (y - box.top) / box.height);
      places.add(
          Offset(box.left + u * box.width, box.top + v * box.height));
      texture.add(Offset((x - area.left) * k, (y - area.top) * k));
    }
  }
  final order = <int>[
    for (var j = 0; j < rows; j++)
      for (var i = 0; i < columns; i++)
        for (final (di, dj) in const [
          (0, 0), (1, 0), (0, 1), (1, 0), (1, 1), (0, 1) //
        ])
          (j + dj) * (columns + 1) + i + di
  ];
  canvas.drawVertices(
      ui.Vertices(ui.VertexMode.triangles, places,
          textureCoordinates: texture, indices: order),
      BlendMode.srcOver,
      Paint()
        ..shader = ui.ImageShader(image, TileMode.clamp, TileMode.clamp,
            Matrix4.identity().storage,
            filterQuality: FilterQuality.medium));
  image.dispose();
  picture.dispose();
}

// ---------- panels ----------

class DecoPanel extends StatefulWidget {
  const DecoPanel(this.shape, this.apply, {super.key});
  final Shape shape;
  final void Function(Shape Function(Shape)) apply;

  @override
  State<DecoPanel> createState() => _DecoPanelState();
}

class _DecoPanelState extends State<DecoPanel> {
  int tab = 0;
  bool picker = false;

  void set(Deco Function(Deco) f) =>
      widget.apply((x) => x.copy(deco: f(x.deco)));

  Widget slider(String label, double value, double min, double max,
          ValueChanged<double> onChanged) =>
      Row(children: [
        SizedBox(width: 80, child: Text(label)),
        Expanded(
            child: Slider(
                min: min,
                max: max,
                value: value.clamp(min, max).toDouble(),
                onChanged: onChanged)),
      ]);

  Widget chips(List<String> names, int now, ValueChanged<int> pick) => Wrap(
        spacing: 8,
        children: [
          for (final (i, name) in names.indexed)
            ChoiceChip(
                label: Text(name),
                selected: now == i,
                onSelected: (_) => pick(i)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final d = widget.shape.deco;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        Center(
            child: chips(const ['Warp', 'Pattern'], tab,
                (i) => setState(() => tab = i))),
        const Divider(),
        if (tab == 0) ...[
          chips(warpNames, d.warp, (i) => set((x) => x.copy(warp: i))),
          if (d.warp != 0)
            slider(d.warp == 7 ? 'Left/Right' : 'Amount', d.bend, -1, 1,
                (v) => set((x) => x.copy(bend: v))),
          if (d.warp == 7)
            slider('Up/Down', d.bend2, -1, 1,
                (v) => set((x) => x.copy(bend2: v))),
        ] else ...[
          chips(patternNames, d.pattern,
              (i) => set((x) => x.copy(pattern: i))),
          if (d.pattern != 0) ...[
            slider('Size', d.size, 8, 160, (v) => set((x) => x.copy(size: v))),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final v in const [
                0x80FFFFFF, 0x55000000, 0xFFFFFFFF, 0xFF000000, //
                0xFFF5A623, 0xFFE53935, 0xFF2B7FFF, 0xFF46A75A,
              ])
                dot(v, (c) => set((x) => x.copy(color: c.toARGB32()))),
              IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.palette_outlined),
                  onPressed: () => setState(() => picker = !picker)),
            ]),
            if (picker)
              ColorPicker(Color(d.color),
                  (c) => set((x) => x.copy(color: c.toARGB32()))),
          ],
        ],
      ],
    );
  }
}

/// Rows of ready palettes. A tap on a colour or on a name.
Widget paletteRows(
        {ValueChanged<Color>? onColour, ValueChanged<List<int>>? onSet}) =>
    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (name, colours) in palettes)
        InkWell(
          onTap: onSet == null ? null : () => onSet(colours),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              SizedBox(
                  width: 64,
                  child: Text(inEnglish(name),
                      style: const TextStyle(fontSize: 12))),
              for (final v in colours)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: onColour == null
                      ? Container(width: 30, height: 30, color: Color(v))
                      : dot(v, onColour),
                ),
            ]),
          ),
        ),
    ]);
