// STUDIO FILE V2
// Small preview, logo mockup and free distort.
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'editor.dart';
import 'export.dart';
import 'lang.dart';
import 'look.dart';
import 'pathtools.dart';

/// The design as small as people see it on a phone.
Future<void> smallPreview(BuildContext context, Doc d) => showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(both('Small preview', 'ছোট প্রিভিউ')),
        content: Column(children: [
          for (final (label, wide) in const [
            ('Home feed', 260.0),
            ('Suggested', 168.0),
            ('Search, small', 110.0)
          ]) ...[
            SizedBox(
              width: wide,
              child: AspectRatio(
                aspectRatio: d.w / d.h,
                child: ColoredBox(
                  color: d.clear ? Colors.grey : Colors.white,
                  child: FittedBox(
                    child: SizedBox(
                      width: d.w,
                      height: d.h,
                      child: CustomPaint(
                          painter: ArtPainter(d.shapes, -1,
                              background: !d.clear)),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 14),
              child: Text(label,
                  style:
                      const TextStyle(fontSize: 11, color: Colors.white54)),
            ),
          ],
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: Text(tr('OK'))),
        ],
      ),
    );

/// The logo alone: no page, no locked background, cut to its own size.
Future<ui.Image?> _logoImage(Doc d) async {
  final parts = [
    for (final s in d.shapes)
      if (!s.hidden && s.name != 'Background') s
  ];
  if (parts.isEmpty) return null;
  final only = onlyShapes(d, parts);
  final k = 1000 / (only.w > only.h ? only.w : only.h);
  final record = ui.PictureRecorder();
  ArtPainter(only.shapes, -1, background: false)
      .paint(Canvas(record)..scale(k), Size(only.w, only.h));
  return record.endRecording().toImage(
      (only.w * k).ceil().clamp(1, 1100), (only.h * k).ceil().clamp(1, 1100));
}

/// The logo on a card, a T-shirt or a signboard.
class MockupScreen extends StatefulWidget {
  const MockupScreen(this.doc, {super.key});
  final Doc doc;

  @override
  State<MockupScreen> createState() => _MockupScreenState();
}

class _MockupScreenState extends State<MockupScreen> {
  ui.Image? logo;
  bool ready = false;
  int kind = 0;
  Color colour = Colors.white;
  double size = 1;

  @override
  void initState() {
    super.initState();
    _logoImage(widget.doc).then((v) {
      if (mounted) {
        setState(() {
          logo = v;
          ready = true;
        });
      }
    });
  }

  Future<void> share() async {
    final record = ui.PictureRecorder();
    _Scene(logo, kind, colour, size)
        .paint(Canvas(record)..scale(1.5), const Size(1000, 1000));
    final image = await record.endRecording().toImage(1500, 1500);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    await SharePlus.instance.share(ShareParams(files: [
      XFile.fromData(data!.buffer.asUint8List(), mimeType: 'image/png')
    ], fileNameOverrides: const [
      'VectorPlus_mockup.png'
    ]));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(both('Logo mockup', 'লোগো মকআপ'))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          AspectRatio(
            aspectRatio: 1,
            child: FittedBox(
              child: CustomPaint(
                  size: const Size(1000, 1000),
                  painter: _Scene(logo, kind, colour, size)),
            ),
          ),
          if (ready && logo == null)
            Text(both('Draw something first', 'আগে কিছু আঁকুন')),
          const SizedBox(height: 12),
          Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
            for (final (i, name)
                in const ['Card', 'T-shirt', 'Signboard'].indexed)
              ChoiceChip(
                  label: Text(name),
                  selected: kind == i,
                  onSelected: (_) => setState(() => kind = i)),
          ]),
          const SizedBox(height: 8),
          Wrap(alignment: WrapAlignment.center, spacing: 10, children: [
            for (final c in const [
              Colors.white,
              Color(0xFF151518),
              Color(0xFF1E3A8A),
              Color(0xFFB91C1C),
              Color(0xFF166534)
            ])
              InkWell(
                onTap: () => setState(() => colour = c),
                child: CircleAvatar(
                    radius: 18,
                    backgroundColor:
                        colour == c ? look.accent : Colors.white24,
                    child: CircleAvatar(radius: 15, backgroundColor: c)),
              ),
          ]),
          Row(children: [
            SizedBox(
                width: 110,
                child: Text(
                    '${both('Logo size', 'লোগোর মাপ')} ${(size * 100).round()}%',
                    style: const TextStyle(fontSize: 12))),
            Expanded(
                child: Slider(
                    min: 0.4,
                    max: 1.4,
                    value: size,
                    onChanged: (v) => setState(() => size = v))),
          ]),
          FilledButton.icon(
              onPressed: logo == null ? null : share,
              icon: const Icon(Icons.ios_share),
              label: Text(both('Share picture', 'ছবি শেয়ার করুন'))),
        ]),
      );
}

/// Drawn on a 1000 by 1000 table.
class _Scene extends CustomPainter {
  _Scene(this.logo, this.kind, this.colour, this.size);
  final ui.Image? logo;
  final int kind;
  final Color colour;
  final double size;

  @override
  void paint(Canvas canvas, Size _) {
    canvas.drawRect(const Rect.fromLTWH(0, 0, 1000, 1000),
        Paint()..color = const Color(0xFFCBC6BD));
    final body = Paint()..color = colour;
    void shadow(Path p) =>
        canvas.drawShadow(p, const Color(0xFF000000), 14, false);
    final Rect place;
    if (kind == 0) {
      final card = Path()
        ..addRRect(RRect.fromRectAndRadius(
            const Rect.fromLTWH(120, 260, 760, 460),
            const Radius.circular(24)));
      shadow(card);
      canvas.drawPath(card, body);
      place = const Rect.fromLTWH(300, 350, 400, 280);
    } else if (kind == 1) {
      final shirt = Path()
        ..moveTo(360, 150)
        ..quadraticBezierTo(500, 250, 640, 150)
        ..lineTo(900, 270)
        ..lineTo(820, 440)
        ..lineTo(720, 400)
        ..lineTo(730, 880)
        ..lineTo(270, 880)
        ..lineTo(280, 400)
        ..lineTo(180, 440)
        ..lineTo(100, 270)
        ..close();
      shadow(shirt);
      canvas.drawPath(shirt, body);
      place = const Rect.fromLTWH(370, 330, 260, 240);
    } else {
      final post = Paint()..color = const Color(0xFF4B4B50);
      canvas.drawRect(const Rect.fromLTWH(230, 640, 34, 300), post);
      canvas.drawRect(const Rect.fromLTWH(736, 640, 34, 300), post);
      final board = Path()..addRect(const Rect.fromLTWH(80, 220, 840, 430));
      shadow(board);
      canvas.drawPath(board, body);
      canvas.drawRect(
          const Rect.fromLTWH(80, 220, 840, 430),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 18
            ..color = const Color(0xFF4B4B50));
      place = const Rect.fromLTWH(200, 280, 600, 310);
    }
    final image = logo;
    if (image == null) return;
    final from = Offset.zero &
        Size(image.width.toDouble(), image.height.toDouble());
    final fit = (place.width / from.width < place.height / from.height
            ? place.width / from.width
            : place.height / from.height) *
        size;
    canvas.drawImageRect(
        image,
        from,
        Rect.fromCenter(
            center: place.center,
            width: from.width * fit,
            height: from.height * fit),
        Paint()..filterQuality = FilterQuality.high);
  }

  @override
  bool shouldRepaint(_Scene old) => true;
}

/// Drag the four corners; the chosen objects follow. Returns the new list.
class DistortScreen extends StatefulWidget {
  const DistortScreen(this.doc, this.ids, {super.key});
  final Doc doc;
  final List<int> ids;

  @override
  State<DistortScreen> createState() => _DistortScreenState();
}

class _DistortScreenState extends State<DistortScreen> {
  late final Rect start = widget.ids
      .map((i) => widget.doc.shapes[i].worldPath.getBounds())
      .reduce((a, b) => a.expandToInclude(b));
  late List<Offset> corners = [
    start.topLeft,
    start.topRight,
    start.bottomRight,
    start.bottomLeft
  ];
  late List<Shape> shown = widget.doc.shapes;
  int held = -1;
  Offset grab = Offset.zero;

  Offset move(Offset p) {
    final u = (p.dx - start.left) / (start.width < 1 ? 1 : start.width);
    final v = (p.dy - start.top) / (start.height < 1 ? 1 : start.height);
    return Offset.lerp(Offset.lerp(corners[0], corners[1], u),
        Offset.lerp(corners[3], corners[2], u), v)!;
  }

  void redo() {
    final next = [...widget.doc.shapes];
    for (final i in widget.ids) {
      next[i] = warpShape(widget.doc.shapes[i], move);
    }
    shown = next;
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.doc;
    return Scaffold(
      appBar: AppBar(title: Text(both('Free Distort', 'Free Distort')), actions: [
        TextButton(
            onPressed: () => setState(() {
                  corners = [
                    start.topLeft,
                    start.topRight,
                    start.bottomRight,
                    start.bottomLeft
                  ];
                  shown = d.shapes;
                }),
            child: Text(tr('Reset'))),
        TextButton(
            onPressed: () => Navigator.pop(
                context, identical(shown, d.shapes) ? null : shown),
            child: Text(both('Apply', 'প্রয়োগ'))),
      ]),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, limits) {
          // room around the page, so a corner can be pulled outside it
          final k = 0.8 *
              (limits.maxWidth / d.w < limits.maxHeight / d.h
                  ? limits.maxWidth / d.w
                  : limits.maxHeight / d.h);
          final at = Offset(
              (limits.maxWidth - d.w * k) / 2,
              (limits.maxHeight - d.h * k) / 2);
          Offset onScreen(Offset p) => at + p * k;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (e) {
              held = -1;
              var best = 48.0;
              for (var i = 0; i < 4; i++) {
                final far =
                    (onScreen(corners[i]) - e.localPosition).distance;
                if (far < best) {
                  best = far;
                  held = i;
                  grab = onScreen(corners[i]) - e.localPosition;
                }
              }
            },
            onPanUpdate: (e) {
              if (held < 0) return;
              setState(() {
                corners[held] = (e.localPosition + grab - at) / k;
                redo();
              });
            },
            child: CustomPaint(
                size: Size.infinite,
                painter: _Distort(d, shown,
                    [for (final c in corners) onScreen(c)], at, k)),
          );
        }),
      ),
    );
  }
}

class _Distort extends CustomPainter {
  _Distort(this.doc, this.shapes, this.corners, this.at, this.zoom);
  final Doc doc;
  final List<Shape> shapes;
  final List<Offset> corners;
  final Offset at;
  final double zoom;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(zoom);
    final page = Size(doc.w, doc.h);
    if (doc.clear) {
      canvas.drawRect(Offset.zero & page, Paint()..color = Colors.grey);
    }
    ArtPainter(shapes, -1, background: !doc.clear).paint(canvas, page);
    canvas.restore();
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = look.accent;
    canvas.drawPath(Path()..addPolygon(corners, true), line);
    for (final c in corners) {
      canvas.drawCircle(c, 10, Paint()..color = Colors.white);
      canvas.drawCircle(c, 10, line);
    }
  }

  @override
  bool shouldRepaint(_Distort old) => true;
}
