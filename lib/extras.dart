// EXTRAS FILE V4: curved text, photo filters, background remove, ruler
import 'look.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'store.dart';

import 'editor.dart';
import 'lang.dart';
import 'textfx.dart';

// ---------- curved text ----------

/// Where the letter column at [x] goes (from points[0]), and its tilt.
(Offset, double) _place(Shape s, double x, Size z) {
  if (s.guide.length > 1) {
    final g = s.guide;
    var total = 0.0;
    for (var i = 1; i < g.length; i++) {
      total += (g[i] - g[i - 1]).distance;
    }
    var d = x - z.width / 2 + total * (0.5 + s.slide);
    if ((g.first - g.last).distance < 2 && total > 0) d %= total;
    var i = 1;
    var step = (g[1] - g[0]).distance;
    while (i < g.length - 1 && d > step) {
      d -= step;
      i++;
      step = (g[i] - g[i - 1]).distance;
    }
    final v = g[i] - g[i - 1];
    return (g[i - 1] + v * (d / math.max(1e-6, step)), v.direction);
  }
  final sweep = s.curve * math.pi / 180;
  if (sweep.abs() < 0.01) return (Offset(x, z.height / 2), 0);
  final r = z.width / sweep;
  final a = (x - z.width / 2) / r;
  return (
    Offset(z.width / 2 + r * math.sin(a), z.height / 2 + r * (1 - math.cos(a))),
    a,
  );
}

double _anchor(Shape s, TextPainter t) => s.guide.length > 1
    ? t.computeDistanceToActualBaseline(TextBaseline.alphabetic)
    : t.height / 2;

Rect bentBounds(Shape s) {
  final t = s.textPainter;
  final up = _anchor(s, t);
  Rect? all;
  for (var i = 0; i <= 60; i++) {
    final (p, a) = _place(s, t.width * i / 60, t.size);
    final n = Offset(-math.sin(a), math.cos(a));
    final r = Rect.fromPoints(p - n * up, p + n * (t.height - up));
    all = all == null ? r : all.expandToInclude(r);
  }
  return all!;
}

/// Draws the whole line once, then bends it in thin strips.
/// This keeps Bangla joined letters correct.
void paintBent(Canvas canvas, Shape s) {
  final t = s.textPainter;
  final up = _anchor(s, t);
  final recorder = ui.PictureRecorder();
  final local = Canvas(recorder);
  paintText(local, s, Offset.zero, Offset.zero & t.size);
  final art = recorder.endRecording();
  // room for tails of letters, outlines, glow and 3D
  final edge = s.outline + s.fx.spread + s.size * 0.2;
  final full = t.width + edge * 2;
  final count = (full / 3).ceil().clamp(1, 500);
  final strip = full / count;
  for (var i = 0; i < count; i++) {
    final x = -edge + strip * (i + 0.5);
    final (p, a) = _place(s, x, t.size);
    canvas.save();
    canvas.translate(s.points[0].dx + p.dx, s.points[0].dy + p.dy);
    canvas.rotate(a);
    canvas.translate(-x, -up);
    canvas.clipRect(
      Rect.fromLTRB(
        x - strip / 2 - 0.6,
        -edge,
        x + strip / 2 + 0.6,
        t.height + edge,
      ),
      doAntiAlias: false,
    );
    canvas.drawPicture(art);
    canvas.restore();
  }
}

// ---------- photo filters ----------

const filterNames = [
  'Normal',
  'B & W',
  'Sepia',
  'Vivid',
  'Warm',
  'Cool',
  'Invert',
];

List<double> _mix(List<double> a, List<double> b) => [
  for (var r = 0; r < 4; r++)
    for (var c = 0; c < 5; c++)
      a[r * 5] * b[c] +
          a[r * 5 + 1] * b[5 + c] +
          a[r * 5 + 2] * b[10 + c] +
          a[r * 5 + 3] * b[15 + c] +
          (c == 4 ? a[r * 5 + 4] : 0),
];

List<double> _tone(double k, double r, [double? g, double? b]) => [
  k, 0, 0, 0, r, //
  0, k, 0, 0, g ?? r, //
  0, 0, k, 0, b ?? r, //
  0, 0, 0, 1, 0,
];

List<double> _saturate(double v) {
  final r = 0.2126 * (1 - v), g = 0.7152 * (1 - v), b = 0.0722 * (1 - v);
  return [
    r + v, g, b, 0, 0, //
    r, g + v, b, 0, 0, //
    r, g, b + v, 0, 0, //
    0, 0, 0, 1, 0,
  ];
}

/// Turns every colour round the wheel; greys stay grey.
List<double> _hue(double a) {
  final c = math.cos(a), s = math.sin(a);
  const r = 0.213, g = 0.715, b = 0.072;
  return [
    r + c * (1 - r) - s * r, g - c * g - s * g, b - c * b + s * (1 - b), 0, 0, //
    r - c * r + s * 0.143, g + c * (1 - g) + s * 0.140,
    b - c * b - s * 0.283, 0, 0, //
    r - c * r - s * (1 - r), g - c * g + s * g, b + c * (1 - b) + s * b, 0, 0,
    0, 0, 0, 1, 0,
  ];
}

ColorFilter? photoFilter(Shape s) {
  if (s.filter == 0 &&
      s.bright == 0 &&
      s.contrast == 0 &&
      s.satur == 0 &&
      s.exposure == 0 &&
      s.warmth == 0 &&
      s.tint == 0 &&
      s.hue == 0 &&
      s.washed == 0) {
    return null;
  }
  var m = _tone(1, 0);
  if (s.filter == 1) m = _saturate(0);
  if (s.filter == 2) {
    m = [
      .393, .769, .189, 0, 0, .349, .686, .168, 0, 0, //
      .272, .534, .131, 0, 0, 0, 0, 0, 1, 0,
    ];
  }
  if (s.filter == 3) m = _mix(_tone(1.1, -13), _saturate(1.5));
  if (s.filter == 4) m = _tone(1, 25, 8, -20);
  if (s.filter == 5) m = _tone(1, -20, 0, 25);
  if (s.filter == 6) m = _tone(-1, 255);
  final k = 1 + s.contrast;
  m = _mix(_saturate(1 + s.satur), m);
  if (s.hue != 0) m = _mix(_hue(s.hue * math.pi / 180), m);
  if (s.exposure != 0) {
    m = _mix(_tone(math.pow(2, s.exposure).toDouble(), 0), m);
  }
  final w = s.warmth, t = s.tint;
  m = _mix(_tone(1, 30 * w + 12 * t, 6 * w - 25 * t, -30 * w + 12 * t), m);
  m = _mix(_tone(k, 128 * (1 - k) + s.bright * 100), m);
  // faded: the dark parts are lifted
  if (s.washed != 0) m = _mix(_tone(1 - 0.25 * s.washed, 55 * s.washed), m);
  return ColorFilter.matrix(m);
}

// ---------- background remove ----------

Uint8List _erase((Uint8List, int, int, double, List<int>) job) {
  final (source, w, h, tolerance, taps) = job;
  final out = Uint8List.fromList(source);
  final gone = Uint8List(w * h);
  final limit = tolerance * tolerance * 3;
  void fill(Iterable<int> seeds) {
    for (final seed in seeds) {
      if (gone[seed] == 1) continue;
      final r = source[seed * 4],
          g = source[seed * 4 + 1],
          b = source[seed * 4 + 2];
      final todo = <int>[seed];
      gone[seed] = 1;
      while (todo.isNotEmpty) {
        final i = todo.removeLast();
        out.fillRange(i * 4, i * 4 + 4, 0);
        final x = i % w;
        for (final n in [
          if (x > 0) i - 1,
          if (x < w - 1) i + 1,
          if (i >= w) i - w,
          if (i < w * (h - 1)) i + w,
        ]) {
          if (gone[n] == 1) continue;
          final dr = source[n * 4] - r,
              dg = source[n * 4 + 1] - g,
              db = source[n * 4 + 2] - b;
          if (dr * dr + dg * dg + db * db <= limit) {
            gone[n] = 1;
            todo.add(n);
          }
        }
      }
    }
  }

  // start from the middle of each side and the four corners, then taps
  fill([
    0, w - 1, w * (h - 1), w * h - 1, //
    w ~/ 2, w * (h - 1) + w ~/ 2, w * (h ~/ 2), w * (h ~/ 2) + w - 1,
  ]);
  fill(taps);
  // soften the edge
  for (var i = w; i < w * (h - 1); i++) {
    if (gone[i] == 0 &&
        (gone[i - 1] + gone[i + 1] + gone[i - w] + gone[i + w]) > 0) {
      for (var c = 0; c < 4; c++) {
        out[i * 4 + c] = out[i * 4 + c] * 2 ~/ 3;
      }
    }
  }
  return out;
}

class CutScreen extends StatefulWidget {
  const CutScreen(this.image, {super.key});
  final ui.Image image;

  @override
  State<CutScreen> createState() => _CutScreenState();
}

class _CutScreenState extends State<CutScreen> {
  Uint8List? source;
  ui.Image? result;
  double tolerance = 30;
  final taps = <int>[];
  bool busy = true;

  @override
  void initState() {
    super.initState();
    widget.image.toByteData().then((d) {
      source = d!.buffer.asUint8List();
      run();
    });
  }

  Future<void> run() async {
    if (!mounted || source == null) return;
    setState(() => busy = true);
    final w = widget.image.width, h = widget.image.height;
    final pixels = await compute(_erase, (source!, w, h, tolerance, [...taps]));
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      w,
      h,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    final image = await done.future;
    if (mounted) {
      setState(() {
        result = image;
        busy = false;
      });
    }
  }

  Future<void> finish() async {
    final png = await result!.toByteData(format: ui.ImageByteFormat.png);
    if (mounted) {
      Navigator.pop(context, base64Encode(png!.buffer.asUint8List()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.image.width, h = widget.image.height;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Remove background')),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: busy
                ? null
                : () {
                    taps.clear();
                    run();
                  },
          ),
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: busy ? null : finish,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (busy) const LinearProgressIndicator(),
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: w / h,
                  child: LayoutBuilder(
                    builder: (c, box) => GestureDetector(
                      onTapUp: (e) {
                        if (busy) return;
                        final x = (e.localPosition.dx / box.maxWidth * w)
                            .floor()
                            .clamp(0, w - 1);
                        final y = (e.localPosition.dy / box.maxHeight * h)
                            .floor()
                            .clamp(0, h - 1);
                        taps.add(y * w + x);
                        run();
                      },
                      child: ColoredBox(
                        color: const Color(0xFF777777),
                        child: RawImage(image: result, fit: BoxFit.fill),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Text(both('Tap the background that is left', 'বাকি থাকা ব্যাকগ্রাউন্ডে ট্যাপ করুন')),
            _named(
              '${both('Strength', 'কতটা মুছবে')} ${tolerance.round()}',
              Slider(
                min: 5,
                max: 100,
                value: tolerance,
                onChanged: (v) => setState(() => tolerance = v),
                onChangeEnd: (_) => run(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------- ruler ----------

void paintRuler(Canvas canvas, Size size, double zoom, Offset pan, Rect? pick) {
  const thick = 20.0;
  final back = Paint()..color = const Color(0xEE1C1C20);
  final line = Paint()..color = Colors.white54;
  final mark = Paint()..color = const Color(0x66FF7A3D);
  // round numbers in the chosen unit
  var each = 0.05;
  for (final s in const [
    0.05, 0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0, //
    500.0, 1000.0, 2000.0
  ]) {
    each = s;
    if (each * unitSize * zoom >= 48) break;
  }
  final step = each * unitSize;
  for (final flat in const [true, false]) {
    final length = flat ? size.width : size.height;
    final shift = flat ? pan.dx : pan.dy;
    canvas.save();
    if (!flat) {
      // the left ruler is the top ruler mirrored over the diagonal
      canvas.transform(
        Float64List.fromList([0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
      );
    }
    canvas.drawRect(Rect.fromLTWH(0, 0, length, thick), back);
    if (pick != null) {
      canvas.drawRect(
        Rect.fromLTRB(
          (flat ? pick.left : pick.top) * zoom + shift,
          0,
          (flat ? pick.right : pick.bottom) * zoom + shift,
          thick,
        ),
        mark,
      );
    }
    final small = step / 5;
    for (
      var i = (-shift / zoom / small).floor();
      i * small * zoom + shift < length;
      i++
    ) {
      final at = i * small * zoom + shift;
      canvas.drawLine(Offset(at, i % 5 == 0 ? 8 : 15), Offset(at, thick), line);
    }
    canvas.restore();
    for (
      var i = (-shift / zoom / step).floor();
      i * step * zoom + shift < length;
      i++
    ) {
      final at = i * step * zoom + shift;
      final label = TextPainter(
        text: TextSpan(
          text: unitNumber(i * step),
          style: const TextStyle(fontSize: 8, color: Colors.white),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      if (flat) {
        canvas.translate(at + 2, 0);
      } else {
        canvas.translate(0, at - 2);
        canvas.rotate(-math.pi / 2);
      }
      label.paint(canvas, Offset.zero);
      canvas.restore();
    }
  }
  canvas.drawRect(const Rect.fromLTWH(0, 0, thick, thick), back);
}

// ---------- eraser ----------

class _Stroke {
  _Stroke(this.restore, this.width, this.soft, Offset at)
    : path = Path()
        ..moveTo(at.dx, at.dy)
        ..lineTo(at.dx + 0.1, at.dy);
  final bool restore;
  final double width;
  final double soft; // 0 = sharp edge, 1 = very soft
  final Path path;
}

/// A slider with its name and value in front.
Widget _named(String label, Widget slider) => Padding(
  padding: const EdgeInsets.only(left: 16),
  child: Row(
    children: [
      SizedBox(
        width: 100,
        child: Text(label, style: const TextStyle(fontSize: 12)),
      ),
      Expanded(child: slider),
    ],
  ),
);

void _paintErased(Canvas canvas, ui.Image image, List<_Stroke> strokes,
    [ui.Image? source]) {
  final bounds = Rect.fromLTWH(
    0,
    0,
    image.width.toDouble(),
    image.height.toDouble(),
  );
  final original = ImageShader(
    source ?? image,
    TileMode.decal,
    TileMode.decal,
    Float64List.fromList([1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
  );
  canvas.saveLayer(bounds, Paint());
  canvas.drawImage(image, Offset.zero, Paint());
  for (final s in strokes) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = s.width * (1 - s.soft * 0.5);
    if (s.soft > 0) {
      paint.maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        s.width * s.soft * 0.2,
      );
    }
    if (s.restore) {
      paint.shader = original;
    } else {
      // takes away as much as the soft edge covers
      paint.blendMode = BlendMode.dstOut;
    }
    canvas.drawPath(s.path, paint);
  }
  canvas.restore();
}

class EraseScreen extends StatefulWidget {
  const EraseScreen(this.image, {this.original, super.key});
  final ui.Image image;

  /// The photo before BG removal: Restore paints from this.
  final ui.Image? original;

  @override
  State<EraseScreen> createState() => _EraseScreenState();
}

class _EraseScreenState extends State<EraseScreen> {
  final strokes = <_Stroke>[];
  bool restore = false;
  bool move = false; // zoom and move instead of erasing
  final view = TransformationController();
  double brush = 30; // on screen
  double soft = 0;

  Future<void> finish() async {
    final recorder = ui.PictureRecorder();
    _paintErased(Canvas(recorder), widget.image, strokes, widget.original);
    final image = await recorder.endRecording().toImage(
      widget.image.width,
      widget.image.height,
    );
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (mounted) {
      Navigator.pop(context, base64Encode(png!.buffer.asUint8List()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.image.width, h = widget.image.height;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Eraser')),
        actions: [
          IconButton(
            icon: Icon(move ? Icons.brush : Icons.zoom_in),
            onPressed: () => setState(() => move = !move),
          ),
          IconButton(
            icon: const Icon(Icons.undo),
            onPressed: () => setState(() {
              if (strokes.isNotEmpty) strokes.removeLast();
            }),
          ),
          IconButton(icon: const Icon(Icons.check), onPressed: finish),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (move) Text(both('Zoom with two fingers, then press the brush icon', 'দুই আঙুলে zoom করুন, তারপর ব্রাশ আইকন চাপুন')),
            Expanded(
              child: InteractiveViewer(
                transformationController: view,
                panEnabled: move,
                scaleEnabled: move,
                maxScale: 8,
                child: Center(
                  child: AspectRatio(
                    aspectRatio: w / h,
                    child: LayoutBuilder(
                      builder: (c, box) {
                        final k = w / box.maxWidth;
                        return GestureDetector(
                          onPanDown: move
                              ? null
                              : (e) => setState(
                                  () => strokes.add(
                                    _Stroke(
                                      restore,
                                      brush *
                                          k /
                                          view.value.getMaxScaleOnAxis(),
                                      soft,
                                      e.localPosition * k,
                                    ),
                                  ),
                                ),
                          onPanUpdate: move
                              ? null
                              : (e) => setState(() {
                                  final p = e.localPosition * k;
                                  strokes.last.path.lineTo(p.dx, p.dy);
                                }),
                          child: ColoredBox(
                            color: const Color(0xFF777777),
                            child: CustomPaint(
                              size: Size.infinite,
                              painter:
                                  _ErasePainter(widget.image, strokes, widget.original),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text(both('Erase', 'মুছুন'))),
                ButtonSegment(value: true, label: Text(both('Restore', 'ফিরিয়ে আনুন'))),
              ],
              selected: {restore},
              onSelectionChanged: (v) => setState(() => restore = v.first),
            ),
            _named(
              '${both('Brush size', 'ব্রাশের মাপ')} ${brush.round()}',
              Slider(
                min: 5,
                max: 100,
                value: brush,
                onChanged: (v) => setState(() => brush = v),
              ),
            ),
            _named(
              '${both('Softness', 'নরম কিনারা')} ${(soft * 100).round()}%',
              Slider(value: soft, onChanged: (v) => setState(() => soft = v)),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErasePainter extends CustomPainter {
  _ErasePainter(this.image, this.strokes, this.source);
  final ui.Image image;
  final ui.Image? source;
  final List<_Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / image.width);
    _paintErased(canvas, image, strokes, source);
  }

  @override
  bool shouldRepaint(_ErasePainter old) => true;
}

// ---------- saved colours ----------

class Palette extends StatefulWidget {
  const Palette(this.current, this.onPick, {super.key});
  final Color current;
  final ValueChanged<Color> onPick;

  @override
  State<Palette> createState() => _PaletteState();
}

class _PaletteState extends State<Palette> {
  List<int> saved = [];

  @override
  void initState() {
    super.initState();
    Store.getInstance().then((p) {
      final data = p.getString('palette');
      if (data != null && mounted) {
        setState(() => saved = List<int>.from(jsonDecode(data)));
      }
    });
  }

  Future<void> store(List<int> next) async {
    setState(() => saved = next);
    final p = await Store.getInstance();
    await p.setString('palette', jsonEncode(next));
  }

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 10,
    runSpacing: 10,
    children: [
      ActionChip(
        label: Text(both('+ Save colour', '+ রং সেভ')),
        onPressed: () {
          final v = widget.current.toARGB32();
          if (!saved.contains(v)) store([...saved, v]);
        },
      ),
      for (final v in saved)
        GestureDetector(
          onTap: () => widget.onPick(Color(v)),
          onLongPress: () => store([...saved]..remove(v)),
          child: CircleAvatar(radius: 17, backgroundColor: Color(v)),
        ),
    ],
  );
}

// ---------- stickers ----------

const stickers = [
  '😀', '😂', '😍', '😎', '🥳', '😭', '👍', '👏', '🙏', '💪', //
  '❤️', '💔', '⭐', '✨', '🔥', '💯', '✅', '❌', '⚡', '🎉', //
  '🎁', '🎂', '🌹', '🌸', '🌙', '☀️', '🌈', '🕌', '🪔', '🐘', //
  '📞', '📍', '🛒', '💰', '📢', '🏆', '👑', '📷', '🎵', '🚀',
];
