// PDF FILE V4: a PDF made of real curves, in RGB or CMYK.
// Photos and soft effects (shadow, blur, glow, pattern) go in as pictures.
import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'blur.dart';
import 'combo.dart';
import 'editor.dart';
import 'outline.dart';
import 'paint.dart';

String _n(double v) => v.isFinite ? v.toStringAsFixed(3) : '0';
String _xy(Offset p) => '${_n(p.dx)} ${_n(p.dy)}';

/// Simple screen colour to printing ink sum (no printer profile).
List<double> _inks(double r, double g, double b) {
  final double top = math.max(r, math.max(g, b));
  final k = 1.0 - top;
  if (k >= 0.999) return [0, 0, 0, 1];
  return [
    (1 - r - k) / (1 - k),
    (1 - g - k) / (1 - k),
    (1 - b - k) / (1 - k),
    k
  ];
}

class _Pdf {
  _Pdf(this.cmyk);
  final bool cmyk;
  var body = StringBuffer();
  int groups = 0;
  final objects = <List<int>>[];
  final states = <String, String>{}; // settings -> name
  final shades = <String>[];
  final images = <String>[];
  // what lies under the shape being written, for frosted glass
  List<Shape> behind = const [];
  Size page = Size.zero;

  String get space => cmyk ? '/DeviceCMYK' : '/DeviceRGB';

  List<double> parts(Color c) =>
      cmyk ? _inks(c.r, c.g, c.b) : [c.r, c.g, c.b];

  String colour(Color c, {bool line = false}) {
    final v = parts(c).map(_n).join(' ');
    if (cmyk) return '$v ${line ? 'K' : 'k'}\n';
    return '$v ${line ? 'RG' : 'rg'}\n';
  }

  /// Adds an object and gives its number. Numbers 1-4 are kept for the page.
  int add(String head, [List<int>? stream]) {
    final out = <int>[...head.codeUnits, 10];
    if (stream != null) {
      out.addAll('stream\n'.codeUnits);
      out.addAll(stream);
      out.addAll('\nendstream\n'.codeUnits);
    }
    objects.add(out);
    return objects.length + 4;
  }

  /// The list of everything the drawing uses; object number 4.
  String get resources => '<< /ExtGState << ${[
        for (final e in states.entries) '/${e.value} << ${e.key} >>'
      ].join(' ')} >> /Shading << ${shades.join(' ')} >> '
      '/XObject << ${images.join(' ')} >> >>';

  /// See-through and blend settings.
  void state(double fill, double line, int blend) {
    const names = [
      'Normal', 'Multiply', 'Screen', 'Overlay', 'Darken', 'Lighten' //
    ];
    final key = '/ca ${_n(fill)} /CA ${_n(line)} /BM /${names[blend]}';
    final name = states.putIfAbsent(key, () => 'G${states.length}');
    body.write('/$name gs\n');
  }
}

String _move(Offset p) => '${_xy(p)} m\n';
String _line(Offset p) => '${_xy(p)} l\n';
String _cubic(Offset a, Offset b, Offset c) =>
    '${_xy(a)} ${_xy(b)} ${_xy(c)} c\n';

String _polygon(List<Offset> p, {bool close = true}) {
  if (p.isEmpty) return '';
  final out = StringBuffer(_move(p.first));
  for (final q in p.skip(1)) {
    out.write(_line(q));
  }
  if (close) out.write('h\n');
  return out.toString();
}

/// Any path, as very short straight pieces.
String _flat(ui.Path path, {bool close = true}) {
  final out = StringBuffer();
  for (final m in path.computeMetrics()) {
    final steps = (m.length / 0.4).ceil().clamp(8, 20000);
    final points = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final at = m.getTangentForOffset(m.length * i / steps);
      if (at != null) points.add(at.position);
    }
    out.write(_polygon(points, close: close || m.isClosed));
  }
  return out.toString();
}

/// A box whose corners may each have their own radius.
String _box(Shape s, Rect r) {
  final b = s.rounded(r).scaleRadii();
  const k = 0.5523;
  final tl = b.tlRadiusX, tr = b.trRadiusX, br = b.brRadiusX, bl = b.blRadiusX;
  final out = StringBuffer()
    ..write(_move(Offset(b.left + tl, b.top)))
    ..write(_line(Offset(b.right - tr, b.top)))
    ..write(_cubic(Offset(b.right - tr + tr * k, b.top),
        Offset(b.right, b.top + tr - tr * k), Offset(b.right, b.top + tr)))
    ..write(_line(Offset(b.right, b.bottom - br)))
    ..write(_cubic(Offset(b.right, b.bottom - br + br * k),
        Offset(b.right - br + br * k, b.bottom), Offset(b.right - br, b.bottom)))
    ..write(_line(Offset(b.left + bl, b.bottom)))
    ..write(_cubic(Offset(b.left + bl - bl * k, b.bottom),
        Offset(b.left, b.bottom - bl + bl * k), Offset(b.left, b.bottom - bl)))
    ..write(_line(Offset(b.left, b.top + tl)))
    ..write(_cubic(Offset(b.left, b.top + tl - tl * k),
        Offset(b.left + tl - tl * k, b.top), Offset(b.left + tl, b.top)))
    ..write('h\n');
  return out.toString();
}

String _geometry(Shape s) {
  final p = s.points;
  if (s.type == 'rect') return _box(s, s.box);
  if (s.type == 'oval') {
    final r = s.box, c = r.center;
    const k = 0.5523;
    final x = r.width / 2, y = r.height / 2;
    Offset at(double a, double b) => c + Offset(a * x, b * y);
    return '${_move(at(1, 0))}'
        '${_cubic(at(1, k), at(k, 1), at(0, 1))}'
        '${_cubic(at(-k, 1), at(-1, k), at(-1, 0))}'
        '${_cubic(at(-1, -k), at(-k, -1), at(0, -1))}'
        '${_cubic(at(k, -1), at(1, -k), at(1, 0))}h\n';
  }
  if (s.type == 'pen') {
    final out = StringBuffer();
    for (final (from, to) in s.parts) {
      final a = from * 3, b = to * 3;
      if (b <= a) continue;
      out.write(_move(p[a]));
      for (var i = a + 3; i < b; i += 3) {
        out.write(_cubic(p[i - 1], p[i + 1], p[i]));
      }
      if (s.closed) {
        out.write('${_cubic(p[b - 1], p[a + 1], p[a])}h\n');
      }
    }
    return out.toString();
  }
  if (s.type == 'poly' && s.isRound) {
    final n = p.length;
    final round = s.cornerRadii;
    final out = StringBuffer();
    var last = Offset.zero;
    for (var i = 0; i < n; i++) {
      final v = p[i];
      Offset toward(Offset o) {
        final d = o - v;
        if (d.distance == 0) return v;
        return v + d / d.distance * math.min(round[i], d.distance / 2);
      }

      final a = toward(p[(i + n - 1) % n]);
      final b = toward(p[(i + 1) % n]);
      out.write(i == 0 ? _move(a) : _line(a));
      last = a;
      // a curve with one handle, written as a curve with two
      out.write(_cubic(last + (v - last) * (2 / 3), b + (v - b) * (2 / 3), b));
      last = b;
    }
    out.write('h\n');
    return out.toString();
  }
  if (s.type == 'combo') {
    final out = StringBuffer();
    for (final ring in comboCurves(s)) {
      if (ring.isEmpty) continue;
      out.write(_move(ring.first[0]));
      for (final c in ring) {
        out.write(_cubic(c[1], c[2], c[3]));
      }
      out.write('h\n');
    }
    return out.toString();
  }
  return _polygon(p, close: s.type == 'poly');
}

/// '*' = even-odd filling, the same choice the screen makes.
String _rule(Shape s) =>
    s.type == 'combo' || (s.type == 'pen' && s.breaks.isNotEmpty) ? '*' : '';

/// Effects that have no simple PDF form are drawn as a picture.
bool _asPicture(Shape s) {
  if (s.type == 'image' || s.blurStyle != 0 || s.fade != 0) return true;
  if (s.deco.warp != 0 || s.deco.pattern != 0 || s.picture != null) return true;
  if (s.color2 != null && !s.isLine && s.stopList.any((e) => e.$2.a < 0.999)) {
    return true;
  }
  return false;
}

bool textAsCurves(Shape s) =>
    !s.underline &&
    !s.strike &&
    s.picture == null &&
    s.deco.pattern == 0 &&
    !s.hasShadow &&
    s.blurStyle == 0 &&
    s.fade == 0 &&
    s.opacity >= 0.999 &&
    s.color.a >= 0.999 &&
    s.fx.glow == 0 &&
    s.fx.depth == 0 &&
    (s.color2 == null || s.stopList.every((e) => e.$2.a >= 0.999)) &&
    // emoji have their own colours, curves would lose them
    !s.text.runes.any((r) => r >= 0x1F000 || (r >= 0x2600 && r <= 0x27BF));

/// [shadowOnly]: only the soft shadow; the shape itself follows as curves.
Future<void> _picture(_Pdf pdf, Shape s, {bool shadowOnly = false}) async {
  final area = s.visual.inflate(s.width * 2 +
      s.outline +
      s.fx.spread +
      s.shadow * 2 +
      s.blur * 2 +
      blurReach(s) +
      (s.type == 'text' ? s.size * 0.3 : 0) +
      (s.isLine ? math.max(s.width, 2) * 5 * s.headSize : 0) +
      (s.deco.warp == 0 ? 0 : s.visual.longestSide * 0.7));
  if (area.width <= 0 || area.height <= 0) return;
  final k = math.min(3.0, math.sqrt(4000000 / (area.width * area.height)));
  final w = math.max(1, (area.width * k).ceil());
  final h = math.max(1, (area.height * k).ceil());
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..scale(k)
    ..translate(-area.left, -area.top);
  // the blend is set in the PDF itself
  final painter = ArtPainter(const [], -1);
  if (shadowOnly) {
    final sigma = s.blur / 2;
    canvas.saveLayer(
        null,
        Paint()
          ..colorFilter =
              const ColorFilter.mode(Color(0x73000000), BlendMode.srcIn)
          ..imageFilter = ui.ImageFilter.blur(
              sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal));
    canvas.translate(s.shadow, s.shadow);
    painter.drawShape(canvas, s.copy(blend: 0));
    canvas.restore();
  } else if (s.frosted) {
    painter.paintFrosted(canvas, pdf.page, pdf.behind, s.copy(blend: 0));
  } else {
    painter.drawWithShadow(canvas, s.copy(blend: 0));
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(w, h);
  final data =
      await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  image.dispose();
  picture.dispose();
  if (data == null) throw StateError('no picture');
  final rgba = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  final n = pdf.cmyk ? 4 : 3;
  final colours = Uint8List(w * h * n);
  final alpha = Uint8List(w * h);
  for (var i = 0; i < w * h; i++) {
    final o = i * 4;
    alpha[i] = rgba[o + 3];
    if (pdf.cmyk) {
      final v = _inks(rgba[o] / 255, rgba[o + 1] / 255, rgba[o + 2] / 255);
      for (var c = 0; c < 4; c++) {
        colours[i * 4 + c] = (v[c] * 255).round().clamp(0, 255);
      }
    } else {
      colours.setRange(i * 3, i * 3 + 3, rgba, o);
    }
  }
  final size = '/Type /XObject /Subtype /Image /Width $w /Height $h '
      '/BitsPerComponent 8 /Filter /FlateDecode';
  final soft = zlib.encode(alpha);
  final mask = pdf.add(
      '<< $size /ColorSpace /DeviceGray /Length ${soft.length} >>', soft);
  final packed = zlib.encode(colours);
  final id = pdf.add(
      '<< $size /ColorSpace ${pdf.space} /SMask $mask 0 R '
      '/Length ${packed.length} >>',
      packed);
  final name = 'P${pdf.images.length}';
  pdf.images.add('/$name $id 0 R');
  pdf.body.write('q\n');
  pdf.state(1, 1, s.blend);
  pdf.body.write('${_n(w / k)} 0 0 ${_n(-h / k)} ${_n(area.left)} '
      '${_n(area.top + h / k)} cm /$name Do\nQ\n');
}

void _gradient(_Pdf pdf, Shape s) {
  final stops = [...s.stopList];
  if (stops.first.$1 > 0) stops.insert(0, (0.0, stops.first.$2));
  if (stops.last.$1 < 1) stops.add((1.0, stops.last.$2));
  final at = [for (final e in stops) e.$1];
  // PDF wants every limit inside 0..1 and larger than the one before
  for (var i = 1; i < at.length - 1; i++) {
    at[i] = math.max(at[i], at[i - 1] + 0.00001);
  }
  for (var i = at.length - 2; i > 0; i--) {
    at[i] = math.min(at[i], at[i + 1] - 0.00001);
  }
  String two(int i) => '<< /FunctionType 2 /Domain [0 1] /N 1 '
      '/C0 [${pdf.parts(stops[i].$2).map(_n).join(' ')}] '
      '/C1 [${pdf.parts(stops[i + 1].$2).map(_n).join(' ')}] >>';
  final count = stops.length - 1;
  final function = count == 1
      ? two(0)
      : '<< /FunctionType 3 /Domain [0 1] '
          '/Functions [${[for (var i = 0; i < count; i++) two(i)].join(' ')}] '
          '/Bounds [${[for (var i = 1; i < count; i++) at[i].toStringAsFixed(6)].join(' ')}] '
          '/Encode [${List.filled(count, '0 1').join(' ')}] >>';
  final r = s.box, c = r.center;
  final a = s.turnColor * math.pi / 180;
  final half = Offset(math.cos(a), math.sin(a)) * (r.width / 2);
  final where = s.radial
      ? '/ShadingType 3 /Coords [${_xy(c)} 0 ${_xy(c)} '
          '${_n(r.shortestSide * 0.7)}]'
      : '/ShadingType 2 /Coords [${_xy(c - half)} ${_xy(c + half)}]';
  final id = pdf.add('<< $where /ColorSpace ${pdf.space} '
      '/Function $function /Extend [true true] >>');
  final name = 'S${pdf.shades.length}';
  pdf.shades.add('/$name $id 0 R');
  pdf.body.write('/$name sh\n');
}

/// The border of a shape; [geometry] is its outline.
void _border(_Pdf pdf, Shape s, String geometry) {
  final w = s.isLine ? math.max(s.width, 2).toDouble() : s.width;
  if (!s.isLine && s.width <= 0) return;
  final body = pdf.body;
  body.write('q\n');
  pdf.state(s.stroke.a * s.opacity, s.stroke.a * s.opacity, s.blend);
  final clips = s.type != 'clip' && s.type != 'image';
  if (s.profile > 0 && clips) {
    body.write(pdf.colour(s.stroke));
    for (final part in profileShapes(s)) {
      body.write('${_polygon(part)}f\n');
    }
  } else {
    final shifted = clips && !s.isLine && s.side != 0;
    if (shifted) {
      if (s.side == 1) {
        body.write('${geometry}W${_rule(s)} n\n');
      } else {
        final b = s.box.inflate(w * 4);
        body.write('${_polygon([
              b.topLeft,
              b.topRight,
              b.bottomRight,
              b.bottomLeft
            ])}${geometry}W* n\n');
      }
    }
    body.write(pdf.colour(s.stroke, line: true));
    body.write('${_n(shifted ? w * 2 : w)} w 4 M\n');
    final cap = s.cap == 0 || s.dash >= 3 ? 1 : (s.cap == 1 ? 0 : 2);
    body.write('${clips ? cap : 0} J ${clips ? const [1, 0, 2][s.join] : 0} j\n');
    if (s.dash > 0 && clips) {
      final gaps = linePatterns[s.dash]
          .map((v) => _n(v * math.max(s.width, 2)))
          .join(' ');
      body.write('[$gaps] 0 d\n');
    }
    body.write('${geometry}S\n');
  }
  body.write('Q\n');
  if (clips) {
    for (final head in lineHeads(s)) {
      body.write('q\n');
      pdf.state(s.stroke.a * s.opacity, 1, s.blend);
      body.write('${pdf.colour(s.stroke)}${_flat(head)}f\nQ\n');
    }
  }
}

Future<void> _shape(_Pdf pdf, Shape s) async {
  if (s.hidden) return;
  if (s.frosted) return _picture(pdf, s);
  // can the shape, without shadow and see-through, be written as curves?
  final plain = s.copy(shadow: 0, blur: 0, opacity: 1, blend: 0);
  final curves =
      s.type == 'text' ? textAsCurves(plain) : !_asPicture(plain);
  if (curves && s.hasShadow) {
    await _picture(pdf, s, shadowOnly: true);
    return _shape(pdf, s.copy(shadow: 0, blur: 0));
  }
  if (curves && (s.opacity < 0.999 || s.blend != 0)) {
    return _group(pdf, s, plain);
  }
  if (s.type == 'text') {
    if (textAsCurves(s)) {
      final made = await outlineText(s, 0);
      if (made.isNotEmpty) {
        for (final piece in made) {
          await _shape(pdf, piece);
        }
        return;
      }
    }
    return _picture(pdf, s);
  }
  if (_asPicture(s)) return _picture(pdf, s);
  final body = pdf.body;
  final c = s.box.center;
  final cos = math.cos(s.angle), sin = math.sin(s.angle);
  body.write('q\n');
  body.write('${_n(cos)} ${_n(sin)} ${_n(-sin)} ${_n(cos)} '
      '${_n(c.dx - cos * c.dx + sin * c.dy)} '
      '${_n(c.dy - sin * c.dx - cos * c.dy)} cm\n');
  if (s.type == 'clip') {
    final m = s.mapping;
    body.write('q\n');
    pdf.state(s.opacity, s.opacity, s.blend);
    body.write('${_n(m[0])} 0 0 ${_n(m[5])} ${_n(m[12])} ${_n(m[13])} cm\n');
    body.write('${_flat(s.kids.last.worldPath)}W${_rule(s.kids.last)} n\n');
    for (var i = 0; i < s.kids.length - 1; i++) {
      await _shape(pdf, s.kids[i]);
    }
    body.write('Q\n');
    _border(pdf, s, _flat(s.path));
  } else {
    final geometry = _geometry(s);
    if (!s.isLine && geometry.isNotEmpty) {
      final rule = _rule(s);
      if (s.color2 != null) {
        body.write('q\n');
        pdf.state(s.opacity, s.opacity, s.blend);
        body.write('${geometry}W$rule n\n');
        _gradient(pdf, s);
        body.write('Q\n');
      } else if (s.color.a > 0) {
        // "No fill" objects are skipped, so they stay empty
        body.write('q\n');
        pdf.state(s.color.a * s.opacity, 1, s.blend);
        body.write('${pdf.colour(s.color)}${geometry}f$rule\nQ\n');
      }
    }
    if (geometry.isNotEmpty) _border(pdf, s, geometry);
  }
  body.write('Q\n');
}

/// Draws [plain] on its own sheet first, then lays that sheet on the page
/// with the see-through and blend of [s]. Everything stays as curves.
Future<void> _group(_Pdf pdf, Shape s, Shape plain) async {
  final page = pdf.body;
  final sheet = StringBuffer();
  pdf.body = sheet;
  await _shape(pdf, plain);
  pdf.body = page;
  final packed = zlib.encode(sheet.toString().codeUnits);
  final id = pdf.add(
      '<< /Type /XObject /Subtype /Form '
      '/BBox [-100000 -100000 100000 100000] '
      '/Group << /S /Transparency /CS ${pdf.space} >> /Resources 4 0 R '
      '/Filter /FlateDecode /Length ${packed.length} >>',
      packed);
  final name = 'F${pdf.groups++}';
  pdf.images.add('/$name $id 0 R');
  page.write('q\n');
  pdf.state(s.opacity, s.opacity, s.blend);
  page.write('/$name Do\nQ\n');
}

/// A box that fills the whole page is stretched into the bleed.
Shape _bleeding(Shape s, Doc d, double extra) {
  if (s.type != 'rect' || s.angle != 0) return s;
  final r = s.box;
  if (r.left > 0.5 || r.top > 0.5 || r.right < d.w - 0.5 ||
      r.bottom < d.h - 0.5) {
    return s;
  }
  final big = r.inflate(extra);
  return s.copy(points: [big.topLeft, big.bottomRight], radius: 0, width: 0);
}

/// A one page PDF of the design.
/// [marks]: 3 mm bleed around the page and crop marks outside it.
Future<Uint8List> vectorPdf(Doc d,
    {bool cmyk = false,
    bool marks = false,
    double times = 1,
    List<Doc>? pages}) async {
  final pdf = _Pdf(cmyk);
  // the app counts 300 design pixels to an inch, a PDF 72 points
  // [times]: 10 prints a 1:10 banner drawing at its real size
  final unit = 72 / 300 * times;
  const bleed = 3 * 72 / 25.4; // 3 mm in points
  const long = 18.0; // length of a crop mark
  final edge = marks ? bleed + long : 0.0;
  final extra = marks ? bleed / unit : 0.0; // the bleed in design pixels
  final kids = <int>[];
  var first = '';
  final list = pages ?? [d];
  for (final d in list) {
  pdf.body = StringBuffer();
  final w = d.w * unit, h = d.h * unit;
  // from here on, places are design pixels counted from the top left
  pdf.body.write('q\n$unit 0 0 -$unit ${_n(edge)} ${_n(h + edge)} cm\n');
  final paper = '${_n(-extra)} ${_n(-extra)} '
      '${_n(d.w + extra * 2)} ${_n(d.h + extra * 2)} re';
  if (marks) pdf.body.write('$paper W n\n');
  pdf.body.write(pdf.colour(Colors.white));
  pdf.body.write('$paper f\n');
  pdf.page = Size(d.w, d.h);
  for (var i = 0; i < d.shapes.length; i++) {
    final s = d.shapes[i];
    pdf.behind = d.shapes.sublist(0, i);
    await _shape(pdf, marks ? _bleeding(s, d, extra) : s);
  }
  pdf.body.write('Q\n');
  if (marks) {
    // all four inks, so that the marks show on every printing plate
    pdf.body.write('${cmyk ? '1 1 1 1 K' : '0 0 0 RG'}\n0.25 w\n');
    for (final x in [edge, edge + w]) {
      for (final y in [edge, edge + h]) {
        final dx = x == edge ? -1 : 1, dy = y == edge ? -1 : 1;
        pdf.body
          ..write('${_n(x + dx * bleed)} ${_n(y)} m '
              '${_n(x + dx * edge)} ${_n(y)} l S\n')
          ..write('${_n(x)} ${_n(y + dy * bleed)} m '
              '${_n(x)} ${_n(y + dy * edge)} l S\n');
      }
    }
  }

  final content = zlib.encode(pdf.body.toString().codeUnits);
  final drawing = pdf.add(
      '<< /Filter /FlateDecode /Length ${content.length} >>', content);
  final page = '<< /Type /Page /Parent 2 0 R '
      '/MediaBox [0 0 ${_n(w + edge * 2)} ${_n(h + edge * 2)}] '
      '/TrimBox [${_n(edge)} ${_n(edge)} ${_n(w + edge)} ${_n(h + edge)}] '
      '/BleedBox [${_n(edge - (marks ? bleed : 0))} '
      '${_n(edge - (marks ? bleed : 0))} '
      '${_n(w + edge + (marks ? bleed : 0))} '
      '${_n(h + edge + (marks ? bleed : 0))}] '
      '/Group << /S /Transparency /CS ${pdf.space} >> '
      '/Resources 4 0 R /Contents $drawing 0 R >>\n';
  if (first.isEmpty) {
    first = page;
  } else {
    kids.add(pdf.add(page));
  }
  }
  final all = <List<int>>[
    '<< /Type /Catalog /Pages 2 0 R >>\n'.codeUnits,
    '<< /Type /Pages /Kids [3 0 R ${kids.map((i) => '$i 0 R').join(' ')}] '
            '/Count ${kids.length + 1} >>\n'
        .codeUnits,
    first.codeUnits,
    '${pdf.resources}\n'.codeUnits,
    ...pdf.objects,
  ];
  final out = <int>[...'%PDF-1.4\n'.codeUnits];
  final starts = <int>[];
  for (final object in all) {
    starts.add(out.length);
    out.addAll('${starts.length} 0 obj\n'.codeUnits);
    out.addAll(object);
    out.addAll('endobj\n'.codeUnits);
  }
  final table = out.length;
  out.addAll('xref\n0 ${starts.length + 1}\n0000000000 65535 f \n'.codeUnits);
  for (final at in starts) {
    out.addAll('${'$at'.padLeft(10, '0')} 00000 n \n'.codeUnits);
  }
  out.addAll('trailer\n<< /Size ${starts.length + 1} /Root 1 0 R >>\n'
          'startxref\n$table\n%%EOF'
      .codeUnits);
  return Uint8List.fromList(out);
}
