// Design trace (test feature): a flat picture becomes shapes in a new project.
// To remove: delete this file, its import and the 'dtrace' lines in editor.dart.
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'editor.dart';
import 'lang.dart';
import 'store.dart';
import 'trace.dart';

/// Picks a picture, traces it and saves the result as a new project.
Future<void> designTrace(
    BuildContext context, void Function(String) message) async {
  final count = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
            title: Text(both('How many colours?', 'কয়টি রং?')),
            children: [
              for (final n in [3, 5, 8, 12])
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(c, n), child: Text('$n')),
            ],
          ));
  if (count == null) return;
  try {
    final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 92);
    if (file == null) return;
    message(both('Tracing… please wait', 'ট্রেস হচ্ছে… অপেক্ষা করুন'));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final bytes = await file.readAsBytes();
    var source = img.decodeImage(bytes);
    if (source == null) return message('This photo could not be opened');
    source = img.bakeOrientation(source);
    final full = Size(source.width.toDouble(), source.height.toDouble());
    final small = source.width >= source.height
        ? img.copyResize(source, width: math.min(500, source.width))
        : img.copyResize(source, height: math.min(500, source.height));
    final w = small.width, h = small.height;
    final pixels = <(int, int, int)>[
      for (var y = 0; y < h; y++)
        for (var x = 0; x < w; x++)
          () {
            final p = small.getPixel(x, y);
            return (p.r.toInt(), p.g.toInt(), p.b.toInt());
          }()
    ];

    int far((int, int, int) a, (int, int, int) b) =>
        (a.$1 - b.$1) * (a.$1 - b.$1) +
        (a.$2 - b.$2) * (a.$2 - b.$2) +
        (a.$3 - b.$3) * (a.$3 - b.$3);

    // the main colours: start far apart, then move to the middle of each group
    final sample = [for (var i = 0; i < pixels.length; i += 37) pixels[i]];
    final colours = [sample.first];
    while (colours.length < count) {
      var best = sample.first;
      var most = -1;
      for (final p in sample) {
        final d = colours.map((c) => far(p, c)).reduce(math.min);
        if (d > most) {
          most = d;
          best = p;
        }
      }
      if (most < 900) break; // no other clearly different colour
      colours.add(best);
    }
    int nearest((int, int, int) p) {
      var at = 0;
      for (var i = 1; i < colours.length; i++) {
        if (far(p, colours[i]) < far(p, colours[at])) at = i;
      }
      return at;
    }

    for (var round = 0; round < 6; round++) {
      final sum = List.generate(colours.length, (_) => [0, 0, 0, 0]);
      for (final p in sample) {
        final s = sum[nearest(p)];
        s[0] += p.$1;
        s[1] += p.$2;
        s[2] += p.$3;
        s[3]++;
      }
      for (var i = 0; i < colours.length; i++) {
        final s = sum[i];
        if (s[3] > 0) {
          colours[i] = (s[0] ~/ s[3], s[1] ~/ s[3], s[2] ~/ s[3]);
        }
      }
    }

    final owner = [for (final p in pixels) nearest(p)];
    final size = List.filled(colours.length, 0);
    for (final o in owner) {
      size[o]++;
    }
    final order = List.generate(colours.length, (i) => i)
      ..sort((a, b) => size[b].compareTo(size[a]));
    Color paint(int i) =>
        Color.fromARGB(255, colours[i].$1, colours[i].$2, colours[i].$3);
    final corners = [Offset.zero, Offset(full.width, full.height)];

    final made = <Shape>[
      // the commonest colour is the background
      Shape(
          'poly',
          [
            Offset.zero,
            Offset(full.width, 0),
            Offset(full.width, full.height),
            Offset(0, full.height)
          ],
          paint(order.first),
          width: 0),
    ];
    for (final c in order.skip(1)) {
      final mask = img.Image(width: w, height: h);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final v = owner[y * w + x] == c ? 0 : 255;
          mask.setPixelRgb(x, y, v, v, v);
        }
      }
      final picture = await Picture.load(base64Encode(img.encodePng(mask)));
      final layer =
          Shape('image', corners, Colors.white, width: 0, picture: picture);
      made.addAll(
          [for (final s in traceImage(layer, 0.5)) s.copy(color: paint(c))]);
    }

    // the original stays hidden underneath, to compare
    made.insert(
        0,
        Shape('image', corners, Colors.white,
                width: 0,
                picture: await Picture.load(base64Encode(bytes)))
            .copy(hidden: true));

    final prefs = await Store.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    await prefs.setString(
        'doc_$now',
        jsonEncode({
          'w': full.width,
          'h': full.height,
          'time': now,
          's': [for (final s in made) s.toJson()],
        }));
    message(both('New project made. Go back to the first screen',
        'নতুন প্রজেক্ট তৈরি হয়েছে। প্রথম পাতায় ফিরে দেখুন'));
  } catch (_) {
    message(both('Could not trace this picture', 'ছবিটি ট্রেস করা গেল না'));
  }
}
