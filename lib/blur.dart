// VERSION 2
// Blur for any shape, text or photo, and the photo inside a shape.
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'editor.dart';
import 'lang.dart';
import 'look.dart';

/// Kinds of blur. The number is saved in the design: add new ones at the end.
const blurKinds = [
  (Icons.block, 'None'),
  (Icons.blur_on, 'Gaussian'),
  (Icons.swap_horiz, 'Motion H'),
  (Icons.swap_vert, 'Motion V'),
  (Icons.zoom_out_map, 'Zoom'),
  (Icons.rotate_right, 'Spin'),
  (Icons.light_mode_outlined, 'Glow'),
  (Icons.auto_awesome, 'Dreamy'),
  (Icons.blur_linear, 'Frosted'),
  (Icons.water_drop_outlined, 'Liquid'),
];

/// Softness in page pixels. It grows with the shape.
double _sigma(Shape s) =>
    s.blurAmount / 100 * s.box.shortestSide.clamp(20, 600) * 0.2;

/// Blur of the things seen through frosted glass.
double frostSigma(Shape s) => _sigma(s);

/// How far the blur can reach outside the shape.
double blurReach(Shape s) {
  // frosted glass stays inside the shape
  if (s.blurStyle == 0 || s.blurStyle >= 8 || s.blurAmount <= 0) return 0;
  return switch (s.blurStyle) {
    2 || 3 => _sigma(s) * 6,
    4 || 5 => s.box.longestSide * s.blurAmount / 100 * 0.35,
    _ => _sigma(s) * 3,
  };
}

/// Draws [draw] (the sharp shape) with the blur of [s].
void paintBlurred(Canvas canvas, Shape s, void Function(Canvas) draw) {
  final c = s.box.center;
  final sigma = _sigma(s);
  final amount = s.blurAmount / 100;
  final area = s.box.inflate(blurReach(s) +
      s.width * 4 +
      s.outline +
      s.fx.spread +
      s.size * 0.3 +
      (s.deco.warp == 0 ? 0 : s.box.longestSide * 0.7));

  void rotate(double a) {
    canvas.translate(c.dx, c.dy);
    canvas.rotate(a);
    canvas.translate(-c.dx, -c.dy);
  }

  /// One blurred copy. The blur turns together with the shape.
  void soft(double x, double y, [Paint? paint]) {
    canvas.save();
    rotate(s.angle);
    canvas.saveLayer(
        area,
        (paint ?? Paint())
          ..imageFilter = ui.ImageFilter.blur(
              sigmaX: x, sigmaY: y, tileMode: TileMode.decal));
    rotate(-s.angle);
    draw(canvas);
    canvas.restore();
    canvas.restore();
  }

  /// Many faint copies added together (zoom and spin).
  void trail(void Function(double t) move) {
    const copies = 15;
    canvas.saveLayer(null, Paint());
    for (var i = 0; i < copies; i++) {
      canvas.saveLayer(
          null,
          Paint()
            ..color = const Color.fromRGBO(0, 0, 0, 1 / copies)
            ..blendMode = BlendMode.plus);
      move(i / (copies - 1));
      draw(canvas);
      canvas.restore();
    }
    canvas.restore();
  }

  switch (s.blurStyle) {
    case 2:
      soft(sigma * 2, 0.01);
    case 3:
      soft(0.01, sigma * 2);
    case 4:
      trail((t) {
        final k = 1 + t * amount * 0.5;
        canvas.translate(c.dx, c.dy);
        canvas.scale(k);
        canvas.translate(-c.dx, -c.dy);
      });
    case 5:
      trail((t) => rotate((t - 0.5) * amount * 0.6));
    case 6: // glow: a soft light around the sharp shape
      canvas.saveLayer(null, Paint());
      soft(sigma, sigma);
      soft(sigma, sigma);
      draw(canvas);
      canvas.restore();
    case 7: // dreamy: sharp shape with a light haze over it
      canvas.saveLayer(null, Paint());
      draw(canvas);
      soft(
          sigma * 0.7,
          sigma * 0.7,
          Paint()
            ..color = const Color.fromRGBO(0, 0, 0, 0.7)
            ..blendMode = BlendMode.screen);
      canvas.restore();
    default:
      soft(sigma, sigma);
  }
}

/// Fills a closed shape with its photo. Shape.crop keeps zoom and place:
/// width = 1 / zoom, centre = place.
void paintShapePhoto(Canvas canvas, Shape s, ColorFilter? filter) {
  final image = s.picture?.image;
  if (image == null) return;
  final r = s.box;
  final k = math.max(r.width / image.width, r.height / image.height) /
      s.crop.width.clamp(0.2, 1);
  final w = image.width * k, h = image.height * k;
  final px = ((s.crop.center.dx - 0.5) * 2).clamp(-1.0, 1.0);
  final py = ((s.crop.center.dy - 0.5) * 2).clamp(-1.0, 1.0);
  canvas.save();
  canvas.clipPath(s.path);
  canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Rect.fromCenter(
          center: r.center -
              Offset(px * (w - r.width) / 2, py * (h - r.height) / 2),
          width: w,
          height: h),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = filter);
  canvas.restore();
}

/// The buttons and the strength slider of the Blur sheet.
class BlurPanel extends StatelessWidget {
  const BlurPanel(this.shape, this.apply, {super.key});
  final Shape shape;
  final void Function(Shape Function(Shape)) apply;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      child: LayoutBuilder(builder: (context, limits) {
        final wide = ((limits.maxWidth - 32) / 5).floorToDouble();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 10),
              child: Text(tr('Blur'),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.bold)),
            ),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
              for (var i = 0; i < blurKinds.length; i++)
                Material(
                  color: shape.blurStyle == i
                      ? look.accent.withValues(alpha: 0.18)
                      : Colors.white10,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => apply((x) => x.copy(blurStyle: i)),
                    child: SizedBox(
                      width: wide,
                      height: 60,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(blurKinds[i].$1,
                              size: 22,
                              color: shape.blurStyle == i
                                  ? look.accent
                                  : Colors.white),
                          const SizedBox(height: 4),
                          Text(tr(blurKinds[i].$2),
                              maxLines: 1,
                              style: const TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  ),
                ),
            ])),
            if (shape.blurStyle != 0) ...[
              const SizedBox(height: 12),
              Row(children: [
                Text('${tr('Strength')} ${shape.blurAmount.round()}',
                    style: const TextStyle(fontSize: 12)),
                Expanded(
                  child: Slider(
                      min: 1,
                      max: 100,
                      value: shape.blurAmount.clamp(1, 100).toDouble(),
                      onChanged: (v) =>
                          apply((x) => x.copy(blurAmount: v))),
                ),
              ]),
            ],
          ],
        );
      }),
    );
  }
}
