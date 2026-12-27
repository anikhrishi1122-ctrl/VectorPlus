// QR FILE V1: a QR code made of real vector shapes.
import 'package:flutter/material.dart';
import 'package:qr/qr.dart';
import 'editor.dart';
import 'lang.dart';

Future<String?> askQrText(BuildContext context) {
  var text = '';
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(both('QR code', 'QR কোড')),
      content: TextField(
        autofocus: true,
        maxLength: 300,
        onChanged: (v) => text = v,
        decoration: InputDecoration(
            hintText: both('Link or phone number', 'লিংক বা ফোন নম্বর')),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(both('Cancel', 'বাতিল'))),
        FilledButton(
            onPressed: () => Navigator.pop(c, text.trim()),
            child: Text(both('Make', 'বানাও'))),
      ],
    ),
  );
}

/// A white box and one combined black shape, in the middle of the page.
List<Shape> qrShapes(String text, double width, double height, int group) {
  final code = QrImage(QrCode.fromData(
      data: text, errorCorrectLevel: QrErrorCorrectLevel.M));
  final n = code.moduleCount;
  final side = (width < height ? width : height) * 0.4;
  final step = side / (n + 8); // 4 empty squares on every side
  final corner = Offset((width - side) / 2, (height - side) / 2);
  final start = corner + Offset(step * 4, step * 4);
  const black = Color(0xFF000000);
  final parts = <Shape>[];
  for (var row = 0; row < n; row++) {
    var col = 0;
    while (col < n) {
      if (!code.isDark(row, col)) {
        col++;
        continue;
      }
      final from = col;
      while (col < n && code.isDark(row, col)) {
        col++;
      }
      final a = start + Offset(from * step, row * step);
      final b = start + Offset(col * step, (row + 1) * step);
      parts.add(Shape(
          'poly', [a, Offset(b.dx, a.dy), b, Offset(a.dx, b.dy)], black,
          width: 0));
    }
  }
  final box = Rect.fromPoints(start, start + Offset(n * step, n * step));
  return [
    Shape('rect', [corner, corner + Offset(side, side)], const Color(0xFFFFFFFF),
        width: 0, group: group),
    Shape('combo', [box.topLeft, box.bottomRight], black,
        width: 0, kids: parts, op: 3, source: box, group: group),
  ];
}
