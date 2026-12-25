// EXPORT FILE V3
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/painting.dart';
import 'package:share_plus/share_plus.dart';
import 'editor.dart';

Future<void> _share(Uint8List bytes, String name, String mime) async {
  await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(bytes, mimeType: mime)],
    fileNameOverrides: [name],
  ));
}

Future<void> exportPng(Doc d) async {
  final recorder = ui.PictureRecorder();
  ArtPainter(d.shapes, -1).paint(ui.Canvas(recorder), ui.Size(d.w, d.h));
  final image =
      await recorder.endRecording().toImage(d.w.toInt(), d.h.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  await _share(
      data!.buffer.asUint8List(), 'VectorPlus_${d.id}.png', 'image/png');
}

String _hex(ui.Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

Future<void> exportSvg(Doc d) async {
  final out = StringBuffer()
    ..write('<svg xmlns="http://www.w3.org/2000/svg" '
        'width="${d.w}" height="${d.h}" viewBox="0 0 ${d.w} ${d.h}">')
    ..write('<rect width="${d.w}" height="${d.h}" fill="#ffffff"/>');
  for (final s in d.shapes) {
    final r = s.box;
    final border = s.width > 0
        ? 'stroke="${_hex(s.stroke)}" stroke-width="${s.width}" '
            'stroke-linejoin="round"'
        : '';
    out.write('<g transform="rotate(${s.angle * 180 / math.pi} '
        '${r.center.dx} ${r.center.dy})">');
    if (s.type == 'text') {
      final base = s.textPainter
          .computeDistanceToActualBaseline(TextBaseline.alphabetic);
      final safe = const HtmlEscape(HtmlEscapeMode.element).convert(s.text);
      out.write('<text x="${r.left}" y="${r.top + base}" '
          'font-size="${s.size}" fill="${_hex(s.color)}">$safe</text>');
    } else if (s.type == 'rect') {
      out.write('<rect x="${r.left}" y="${r.top}" width="${r.width}" '
          'height="${r.height}" fill="${_hex(s.color)}" $border/>');
    } else if (s.type == 'oval') {
      out.write('<ellipse cx="${r.center.dx}" cy="${r.center.dy}" '
          'rx="${r.width / 2}" ry="${r.height / 2}" '
          'fill="${_hex(s.color)}" $border/>');
    } else {
      final points = s.points.map((p) => '${p.dx},${p.dy}').join(' ');
      out.write('<polyline points="$points" fill="none" '
          'stroke="${_hex(s.stroke)}" stroke-width="${math.max(s.width, 2)}" '
          'stroke-linecap="round" stroke-linejoin="round"/>');
    }
    out.write('</g>');
  }
  out.write('</svg>');
  await _share(utf8.encode(out.toString()), 'VectorPlus_${d.id}.svg',
      'image/svg+xml');
}
