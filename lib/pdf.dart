// PDF FILE V9: PDF and EPS made of real curves, in RGB or CMYK.
// Photos and soft effects (shadow, blur, glow, pattern) go in as pictures.
import 'dart:convert';
import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'blur.dart';
import 'cmyk.dart';
import 'combo.dart';
import 'editor.dart';
import 'export.dart' show fontFiles;
import 'fontfile.dart';
import 'outline.dart';
import 'paint.dart';

String _n(double v) => v.isFinite ? v.toStringAsFixed(3) : '0';
String _xy(Offset p) => '${_n(p.dx)} ${_n(p.dy)}';

class _Pdf {
  _Pdf(this.cmyk, {this.eps = false, this.editable = false});
  final bool editable; // texts stay texts where possible
  final fonts = <String>[];
  final fontNames = <String, String>{};
  final bool cmyk;
  final bool eps; // writing an EPS file, which has no see-through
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
      cmyk ? separate(c.r, c.g, c.b) : [c.r, c.g, c.b];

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
      '/XObject << ${images.join(' ')} >> /Font << ${fonts.join(' ')} >> >>';

  /// See-through and blend settings.
  void state(double fill, double line, int blend) {
    if (eps) return;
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
  if (s.uppers.any((u) => u.stopList.any((e) => e.$2.a < 0.999))) {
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
  // EPS pictures are made by _epsPatch; this kind would damage the file
  if (pdf.eps) throw StateError('not for EPS');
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
              ColorFilter.mode(s.shadowInk, BlendMode.srcIn)
          ..imageFilter = ui.ImageFilter.blur(
              sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal));
    canvas.translate(s.shadowOffset.dx, s.shadowOffset.dy);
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
      final v = separate(rgba[o] / 255, rgba[o + 1] / 255, rgba[o + 2] / 255);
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
  final mid =
      r.topLeft + Offset(s.centre[0] * r.width, s.centre[1] * r.height);
  final where = s.radial
      ? '/ShadingType 3 /Coords [${_xy(mid)} 0 ${_xy(mid)} '
          '${_n(r.shortestSide * s.centre[2])}]'
      : '/ShadingType 2 /Coords [${_xy(c - half)} ${_xy(c + half)}]';
  if (pdf.eps) {
    pdf.body.write('<< $where /ColorSpace ${pdf.space} '
        '/Function $function /Extend [true true] >> shfill\n');
    return;
  }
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

/// Joins the letters of one outlined text, so that the whole text arrives as
/// one object (not one object for every letter). [made] must not be turned.
/// Letters join only when fill and border are the same; [s] is the text.
List<Shape> _joinLetters(List<Shape> made, Shape s) {
  bool alike(Shape a, Shape b) =>
      a.color == b.color && a.stroke == b.stroke && a.width == b.width;
  final out = <Shape>[];
  var from = 0;
  while (from < made.length) {
    var to = from + 1;
    while (to < made.length && alike(made[from], made[to])) {
      to++;
    }
    final points = <Offset>[];
    final breaks = <int>[];
    for (final piece in made.sublist(from, to)) {
      final start = points.length ~/ 3;
      if (start > 0) breaks.add(start);
      breaks.addAll([for (final b in piece.breaks) start + b]);
      points.addAll(piece.points);
    }
    final one = made[from].copy(points: points, breaks: breaks);
    // a turned text turns around its own middle, not the middle of the group
    final c = one.box.center;
    out.add(one
        .shift(turn(c, s.box.center, s.angle) - c)
        .copy(angle: s.angle));
    from = to;
  }
  return out;
}

/// [solid]: joined letters are filled by direction (holes stay holes, and
/// letters that touch each other do not cut holes).
Future<void> _shape(_Pdf pdf, Shape s, {bool solid = false}) async {
  if (s.hidden) return;
  if (s.frosted) return _picture(pdf, s);
  // can the shape, without shadow and see-through, be written as curves?
  final plain = s.copy(shadow: 0, blur: 0, opacity: 1, blend: 0);
  final curves =
      s.type == 'text' ? textAsCurves(plain) : !_asPicture(plain);
  if (curves && s.hasShadow) {
    await _picture(pdf, s, shadowOnly: true);
    return _shape(pdf, s.copy(shadow: 0, blur: 0), solid: solid);
  }
  if (curves && (s.opacity < 0.999 || s.blend != 0)) {
    return _group(pdf, s, plain, solid);
  }
  if (s.type == 'text') {
    if (textAsCurves(s)) {
      if (pdf.editable && await _liveText(pdf, s)) return;
      final made = await outlineText(s.copy(angle: 0), 0);
      if (made.isNotEmpty) {
        for (final piece in _joinLetters(made, s)) {
          await _shape(pdf, piece, solid: true);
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
      final rule = solid ? '' : _rule(s);
      if (s.color2 != null) {
        body.write('q\n');
        pdf.state(s.opacity, s.opacity, s.blend);
        body.write('${geometry}W$rule n\n');
        _gradient(pdf, s);
        for (final u in s.uppers) {
          _gradient(pdf, u);
        }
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
Future<void> _group(_Pdf pdf, Shape s, Shape plain, bool solid) async {
  final page = pdf.body;
  final sheet = StringBuffer();
  pdf.body = sheet;
  await _shape(pdf, plain, solid: solid);
  pdf.body = page;
  final packed = zlib.encode(sheet.toString().codeUnits);
  // only what exists so far: a form must not list itself
  final id = pdf.add(
      '<< /Type /XObject /Subtype /Form '
      '/BBox [-100000 -100000 100000 100000] '
      '/Group << /S /Transparency /CS ${pdf.space} >> /Resources ${pdf.resources} '
      '/Filter /FlateDecode /Length ${packed.length} >>',
      packed);
  final name = 'F${pdf.groups++}';
  pdf.images.add('/$name $id 0 R');
  page.write('q\n');
  pdf.state(s.opacity, s.opacity, s.blend);
  page.write('/$name Do\nQ\n');
}

/// The room a shape needs, with border, shadow and glow.
Rect _room(Shape s) => s.visual.inflate(s.width * 4 +
    s.outline * 2 +
    s.shadow * 2 +
    s.blur * 3 +
    s.fx.spread * 2 +
    blurReach(s) +
    (s.type == 'text' ? s.size * 0.5 : 0) +
    (s.isLine ? math.max(s.width, 2) * 5 * s.headSize : 0) +
    (s.deco.warp == 0 ? 0 : s.visual.longestSide) +
    10);

/// The shapes in writing order, the members of a group next to each other.
/// A shape moves down to its group only if that changes nothing on the page
/// (it overlaps none of the shapes it passes).
List<Shape> _gathered(List<Shape> shapes) {
  final list = [...shapes];
  for (var i = 1; i < list.length; i++) {
    final s = list[i];
    if (s.group == 0 || s.frosted || list[i - 1].group == s.group) continue;
    final last = list.lastIndexWhere((x) => x.group == s.group, i - 1);
    if (last == -1) continue;
    final room = _room(s);
    if (list
        .sublist(last + 1, i)
        .every((x) => !x.frosted && !_room(x).overlaps(room))) {
      list
        ..removeAt(i)
        ..insert(last + 1, s);
    }
  }
  return list;
}

// ---------- text that stays editable (AI) ----------

/// Writes [s] as real text with its font inside the file. False: this text
/// cannot be written that way (Bangla, effects, phone font), use curves.
Future<bool> _liveText(_Pdf pdf, Shape s) async {
  if (s.outline > 0 || s.fx.rings.isNotEmpty || s.fx.words.isNotEmpty ||
      s.fx.kern.isNotEmpty || s.bent || s.deco.warp != 0 ||
      s.color2 != null || s.font.isEmpty || joinedFonts.contains(s.font)) {
    return false;
  }
  // English letters, digits and signs only
  if (!s.text.runes
      .every((r) => r == 10 || (r >= 32 && r <= 126) || (r >= 160 && r <= 255))) {
    return false;
  }
  final font = await _pdfFont(pdf, s);
  if (font == null) return false;
  final painter = s.textPainter;
  final lines = painter.computeLineMetrics();
  final rows = s.text.split('\n');
  if (lines.length != rows.length) return false;
  final out = StringBuffer();
  var from = 0;
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    if (row.isNotEmpty) {
      final boxes = painter.getBoxesForSelection(
          TextSelection(baseOffset: from, extentOffset: from + 1));
      if (boxes.isEmpty) return false;
      final at = s.points[0] +
          Offset(boxes.first.left + s.spacing / 2, lines[i].baseline);
      final hex = [
        for (final c in row.codeUnits) c.toRadixString(16).padLeft(2, '0')
      ].join();
      out.write('1 0 0 -1 ${_xy(at)} Tm <$hex> Tj\n');
    }
    from += row.length + 1;
  }
  final c = s.box.center;
  final cos = math.cos(s.angle), sin = math.sin(s.angle);
  pdf.body.write('q\n');
  pdf.state(1, 1, 0);
  pdf.body.write('${_n(cos)} ${_n(sin)} ${_n(-sin)} ${_n(cos)} '
      '${_n(c.dx - cos * c.dx + sin * c.dy)} '
      '${_n(c.dy - sin * c.dx - cos * c.dy)} cm\n');
  pdf.body.write('${pdf.colour(s.color)}BT /$font ${_n(s.size)} Tf '
      '${_n(s.spacing)} Tc\n${out}ET\nQ\n');
  return true;
}

/// Puts the font of [s] into the file (once) and gives its name there.
Future<String?> _pdfFont(_Pdf pdf, Shape s) async {
  final files = fontFiles[s.font] ?? const <String>[];
  String? file;
  for (final f in files) {
    if (f.contains('-Bold') == s.bold && f.contains('-Italic') == s.italic) {
      file = f;
    }
  }
  if (file == null && !s.bold && !s.italic && files.isNotEmpty) {
    file = files.first;
  }
  final mine = myFonts[s.font];
  if (file == null && (mine == null || s.bold || s.italic)) return null;
  final key = file ?? s.font;
  final made = pdf.fontNames[key];
  if (made != null) return made;
  try {
    final Uint8List bytes;
    if (file == null) {
      bytes = base64Decode(mine!);
    } else {
      final data = await rootBundle.load('fonts/$file');
      bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }
    final font = FontFile.read(bytes);
    if (font == null) return null;
    if (font.weight != null && font.weight != (s.bold ? 700 : 400)) return null;
    final d = ByteData.sublistView(bytes);
    final table = <String, int>{};
    for (var i = 0; i < d.getUint16(4); i++) {
      final at = 12 + i * 16;
      table[String.fromCharCodes(bytes, at, at + 4)] = d.getUint32(at + 8);
    }
    // only fonts with TrueType outlines can go in this way
    if (!table.containsKey('glyf')) return null;
    final head = table['head']!, hhea = table['hhea']!, hmtx = table['hmtx']!;
    final units = d.getUint16(head + 18);
    int scaled(int v) => (v * 1000 / units).round();
    final count = d.getUint16(hhea + 34);
    final widths = [
      for (var c = 32; c <= 255; c++)
        scaled(d.getUint16(hmtx + math.min(font.glyphOf(c), count - 1) * 4))
    ];
    // the font's real name, so that a PC which has it uses it
    var name = key.split('.').first;
    final names = table['name']!;
    final text = names + d.getUint16(names + 4);
    for (var i = 0; i < d.getUint16(names + 2); i++) {
      final r = names + 6 + i * 12;
      if (d.getUint16(r) == 3 && d.getUint16(r + 6) == 6) {
        final start = text + d.getUint16(r + 10);
        name = String.fromCharCodes([
          for (var j = 0; j < d.getUint16(r + 8); j += 2) d.getUint16(start + j)
        ]);
      }
    }
    name = name.replaceAll(RegExp('[^A-Za-z0-9-]'), '');
    final packed = zlib.encode(bytes);
    final inside = pdf.add(
        '<< /Filter /FlateDecode /Length ${packed.length} '
        '/Length1 ${bytes.length} >>',
        packed);
    final box = [
      for (final o in const [36, 38, 40, 42]) scaled(d.getInt16(head + o))
    ].join(' ');
    final up = scaled(d.getInt16(hhea + 4));
    final about = pdf.add('<< /Type /FontDescriptor /FontName /$name /Flags 32 '
        '/FontBBox [$box] /ItalicAngle ${s.italic ? -12 : 0} /Ascent $up '
        '/Descent ${scaled(d.getInt16(hhea + 6))} /CapHeight $up /StemV 80 '
        '/FontFile2 $inside 0 R >>');
    final id = pdf.add('<< /Type /Font /Subtype /TrueType /BaseFont /$name '
        '/Encoding /WinAnsiEncoding /FirstChar 32 /LastChar 255 '
        '/Widths [${widths.join(' ')}] /FontDescriptor $about 0 R >>');
    final short = 'T${pdf.fontNames.length}';
    pdf.fontNames[key] = short;
    pdf.fonts.add('/$short $id 0 R');
    return short;
  } catch (_) {
    return null; // an unusual font: the text goes in as curves
  }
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

/// What a tap on [typed] should open, or null when it is no link.
String? linkTarget(String typed) {
  // Bangla digits in a phone number work too
  var t = typed.trim().replaceAllMapped(RegExp('[০-৯]'),
      (m) => '${m[0]!.codeUnitAt(0) - '০'.codeUnitAt(0)}');
  if (t.isEmpty) return null;
  if (!RegExp(r'^(https?|mailto|tel|sms):', caseSensitive: false).hasMatch(t)) {
    if (RegExp(r'^\+?[0-9 ()\-]{5,}$').hasMatch(t)) {
      t = 'tel:${t.replaceAll(RegExp(r'[ ()\-]'), '')}';
    } else if (RegExp(r'^[^\s@/]+@[^\s@/]+\.[^\s@/]+$').hasMatch(t)) {
      t = 'mailto:$t';
    } else if (t.contains('.') && !t.contains(RegExp(r'\s'))) {
      t = 'https://$t';
    } else {
      return null;
    }
  }
  return Uri.tryParse(t)?.toString();
}

/// The tap areas of one page: a box around every shape that has a link.
/// [unit]: points to a design pixel, [edge]: room left for crop marks.
List<String> linkNotes(Doc d, double unit, double edge) {
  final notes = <String>[];
  for (final s in d.shapes) {
    if (s.hidden || s.link.isEmpty) continue;
    final target = linkTarget(s.link);
    if (target == null) continue;
    // thin lines get a little room for the finger
    final r = s.visual
        .inflate(math.max(s.width / 2, 2.0))
        .intersect(Offset.zero & Size(d.w, d.h));
    if (r.width <= 0 || r.height <= 0) continue;
    final address = target
        .replaceAll(r'\', r'\\')
        .replaceAll('(', r'\(')
        .replaceAll(')', r'\)');
    notes.add('<< /Type /Annot /Subtype /Link /F 4 /Border [0 0 0] '
        '/Rect [${_n(edge + r.left * unit)} '
        '${_n(edge + (d.h - r.bottom) * unit)} '
        '${_n(edge + r.right * unit)} '
        '${_n(edge + (d.h - r.top) * unit)}] '
        '/A << /S /URI /URI ($address) >> >>\n');
  }
  return notes;
}

/// A one page PDF of the design.
/// [marks]: 3 mm bleed around the page and crop marks outside it.
Future<Uint8List> vectorPdf(Doc d,
    {bool cmyk = false,
    bool marks = false,
    double times = 1,
    bool editable = false,
    List<Doc>? pages}) async {
  final pdf = _Pdf(cmyk, editable: editable);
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
  // shapes grouped in the app go inside one clip group, which drawing
  // programs show as a folder; the clip is larger than the shapes
  final shapes = _gathered(d.shapes);
  var i = 0;
  while (i < shapes.length) {
    final group = shapes[i].group;
    var end = i + 1;
    while (group != 0 && end < shapes.length && shapes[end].group == group) {
      end++;
    }
    final together = end - i > 1;
    if (together) {
      final r = shapes
          .sublist(i, end)
          .map(_room)
          .reduce((a, b) => a.expandToInclude(b));
      pdf.body.write('q\n${_xy(r.topLeft)} ${_n(r.width)} ${_n(r.height)} '
          're W n\n');
    }
    for (; i < end; i++) {
      final s = shapes[i];
      pdf.behind = shapes.sublist(0, i);
      await _shape(pdf, marks ? _bleeding(s, d, extra) : s);
    }
    if (together) pdf.body.write('Q\n');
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
  final links = [for (final n in linkNotes(d, unit, edge)) pdf.add(n)];
  final page = '<< /Type /Page /Parent 2 0 R '
      '/MediaBox [0 0 ${_n(w + edge * 2)} ${_n(h + edge * 2)}] '
      '/TrimBox [${_n(edge)} ${_n(edge)} ${_n(w + edge)} ${_n(h + edge)}] '
      '/BleedBox [${_n(edge - (marks ? bleed : 0))} '
      '${_n(edge - (marks ? bleed : 0))} '
      '${_n(w + edge + (marks ? bleed : 0))} '
      '${_n(h + edge + (marks ? bleed : 0))}] '
      '/Group << /S /Transparency /CS ${pdf.space} >> '
      '${links.isEmpty ? '' : '/Annots [${links.map((i) => '$i 0 R').join(' ')}] '}'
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

// ---------- EPS ----------

/// Does this shape need what lies under it to look right? EPS has no
/// see-through, so such a shape goes in as a finished picture.
bool _seeThrough(Shape s) {
  if (s.frosted || s.opacity < 0.999 || s.blend != 0) return true;
  final plain = s.copy(shadow: 0, blur: 0);
  if (s.type == 'text') return !textAsCurves(plain);
  if (_asPicture(plain)) return true;
  if (s.type == 'clip' &&
      s.kids
          .take(s.kids.length - 1)
          .any((k) => !k.hidden && (k.hasShadow || _seeThrough(k)))) {
    return true;
  }
  bool thin(Color c) => c.a > 0.001 && c.a < 0.999;
  if (!s.isLine && s.type != 'clip') {
    if ((s.color2 == null
            ? thin(s.color)
            : s.stopList.any((e) => e.$2.a < 0.999)) ||
        s.uppers.any((u) => u.stopList.any((e) => e.$2.a < 0.999))) {
      return true;
    }
  }
  return (s.isLine || s.width > 0) && thin(s.stroke);
}

/// Bytes as text (ASCII85), in short lines.
String _ascii85(List<int> bytes) {
  final out = StringBuffer();
  var column = 0;
  void put(int code) {
    out.writeCharCode(code);
    if (++column == 75) {
      out.write('\n');
      column = 0;
    }
  }

  final five = List.filled(5, 0);
  for (var i = 0; i < bytes.length; i += 4) {
    final n = math.min(4, bytes.length - i);
    var v = 0;
    for (var j = 0; j < 4; j++) {
      v = v * 256 + (j < n ? bytes[i + j] : 0);
    }
    if (v == 0 && n == 4) {
      put(122); // z
      continue;
    }
    for (var j = 4; j >= 0; j--) {
      five[j] = 33 + v % 85;
      v ~/= 85;
    }
    for (var j = 0; j <= n; j++) {
      put(five[j]);
    }
  }
  out.write('~>');
  return out.toString();
}

/// The place of shape [i], with everything under it, as one solid picture.
Future<void> _epsPatch(_Pdf pdf, Doc d, int i) async {
  final s = d.shapes[i];
  final area = s.visual
      .inflate(s.width * 2 +
          s.outline +
          s.fx.spread +
          s.shadow * 2 +
          s.blur * 2 +
          blurReach(s) +
          (s.type == 'text' ? s.size * 0.3 : 0) +
          (s.isLine ? math.max(s.width, 2) * 5 * s.headSize : 0) +
          (s.deco.warp == 0 ? 0 : s.visual.longestSide * 0.7))
      .intersect(Offset.zero & Size(d.w, d.h));
  if (area.width <= 0 || area.height <= 0) return;
  final k = math.min(1.5, math.sqrt(4000000 / (area.width * area.height)));
  final w = math.max(1, (area.width * k).ceil());
  final h = math.max(1, (area.height * k).ceil());
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..scale(k)
    ..translate(-area.left, -area.top);
  canvas.drawRect(area.inflate(2), Paint()..color = Colors.white);
  ArtPainter(d.shapes.sublist(0, i + 1), -1, background: false)
      .paint(canvas, Size(d.w, d.h));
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
  for (var p = 0; p < w * h; p++) {
    final o = p * 4;
    if (pdf.cmyk) {
      final v = separate(rgba[o] / 255, rgba[o + 1] / 255, rgba[o + 2] / 255);
      for (var c = 0; c < 4; c++) {
        colours[p * 4 + c] = (v[c] * 255).round().clamp(0, 255);
      }
    } else {
      colours.setRange(p * 3, p * 3 + 3, rgba, o);
    }
  }
  pdf.body
    ..write('%%BeginData\n')
    ..write('gsave\n')
    ..write('${_xy(area.topLeft)} translate ${_n(w / k)} ${_n(h / k)} scale\n')
    ..write('/Source currentfile /ASCII85Decode filter def\n')
    ..write('{ $w $h 8 [$w 0 0 $h 0 0] Source /FlateDecode filter '
        'false $n colorimage Source flushfile } exec\n')
    ..write('${_ascii85(zlib.encode(colours))}\n')
    ..write('grestore\n')
    ..write('%%EndData\n');
}

/// The short PDF words of [body] written as PostScript words.
String _postscript(String body) {
  const words = {
    'q': 'gsave',
    'Q': 'grestore',
    'm': 'moveto',
    'l': 'lineto',
    'c': 'curveto',
    'h': 'closepath',
    'f': 'fill',
    'f*': 'eofill',
    'S': 'stroke',
    'W': 'clip',
    'W*': 'eoclip',
    'n': 'newpath',
    'w': 'setlinewidth',
    'M': 'setmiterlimit',
    'J': 'setlinecap',
    'j': 'setlinejoin',
    'd': 'setdash',
    'k': 'setcmykcolor',
    'K': 'setcmykcolor',
    'rg': 'setrgbcolor',
    'RG': 'setrgbcolor',
  };
  var data = false; // picture data is left exactly as it is
  return body.split('\n').map((line) {
    if (line == '%%BeginData') data = true;
    if (line == '%%EndData') data = false;
    if (data) return line;
    final parts = line.split(' ');
    // "a b c d e f cm" is "[a b c d e f] concat"
    for (var i = 6; i < parts.length; i++) {
      if (parts[i] == 'cm') {
        parts[i - 6] = '[${parts[i - 6]}';
        parts[i - 1] = '${parts[i - 1]}]';
        parts[i] = 'concat';
      }
    }
    return parts.map((p) => words[p] ?? p).join(' ');
  }).join('\n');
}

/// An EPS file of one page. Curves stay curves; see-through things, photos
/// and soft effects go in as pictures. [background]: white paper.
Future<Uint8List> vectorEps(Doc d,
    {bool cmyk = false, bool background = true}) async {
  final pdf = _Pdf(cmyk, eps: true)..page = Size(d.w, d.h);
  const unit = 72 / 300;
  final w = d.w * unit, h = d.h * unit;
  if (background) {
    pdf.body.write(pdf.colour(Colors.white));
    pdf.body.write(_polygon([
      Offset.zero,
      Offset(d.w, 0),
      Offset(d.w, d.h),
      Offset(0, d.h)
    ]));
    pdf.body.write('f\n');
  }
  for (var i = 0; i < d.shapes.length; i++) {
    final s = d.shapes[i];
    if (s.hidden) continue;
    final soft = _seeThrough(s);
    if (soft || s.hasShadow) await _epsPatch(pdf, d, i);
    // a solid shape with a shadow is drawn again, so its edge stays sharp
    if (!soft) await _shape(pdf, s.copy(shadow: 0, blur: 0));
  }
  final out = '%!PS-Adobe-3.0 EPSF-3.0\n'
      '%%Creator: VectorPlus\n'
      '%%BoundingBox: 0 0 ${w.ceil()} ${h.ceil()}\n'
      '%%HiResBoundingBox: 0 0 ${_n(w)} ${_n(h)}\n'
      '%%LanguageLevel: 3\n'
      '%%Pages: 1\n'
      '%%EndComments\n'
      '%%Page: 1 1\n'
      'gsave\n'
      '[$unit 0 0 -$unit 0 ${_n(h)}] concat\n'
      '${_postscript(pdf.body.toString())}'
      'grestore\n'
      'showpage\n'
      '%%EOF\n';
  return Uint8List.fromList(out.codeUnits);
}
