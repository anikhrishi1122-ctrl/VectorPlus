// LAB FILE V15: Low Poly, Edge Light, Multi Trace (main app); Fold, Auto Shade, Shape Fill, Wave Lines, Ink Line (test).
// To remove them: delete this file, the "part 'lab.dart';" line and the
// three lines in editor.dart that mention labDraw or labItems.
part of 'editor.dart';

extension LabTools on _CanvasScreenState {
  /// Added to the Draw menu.
  List<(IconData, String, VoidCallback, bool)> get labDraw => [
        (Icons.details, 'Low Poly', openLowPoly, false),
      ];

  /// Added to the menu of a selection.
  List<(IconData, String, VoidCallback, bool)> get labItems => [
        if (picked.length == 1) ...[
          if (look.lab) (Icons.flip_to_front, 'Fold', openFold, false),
          (Icons.flare, 'Edge Light', openEdgeLight, false),
          if (look.lab) (Icons.water, 'Wave Lines', waveLines, false),
        ],
        if (look.lab)
          (Icons.wb_sunny_outlined, 'Auto Shade', autoShade, false),
        if (look.lab && picked.any((i) => _inkable(shapes[i])))
          (Icons.brush, 'Ink Line', inkLine, false),
        if (look.lab && picked.length > 1)
          (Icons.bubble_chart, 'Shape Fill', shapeFill, false),
        if (picked.any((i) => shapes[i].type == 'image'))
          (Icons.auto_fix_high, 'Multi Trace', pngToShape, false),
      ];

  bool _inkable(Shape x) =>
      !const ['text', 'image', 'clip', 'combo'].contains(x.type);

  /// Give all the selected lines and borders the same look in one go.
  Future<void> inkLine() async {
    final old = shapes, chosen = picked;
    final ids = [
      for (final i in chosen.toList()..sort())
        if (_inkable(old[i]) && !old[i].locked) i
    ];
    if (ids.isEmpty) {
      message(both('Unlock first', 'আগে lock খুলুন'));
      return;
    }
    final first = old[ids.first];
    var width = first.width > 0 ? first.width.clamp(1.0, 40.0).toDouble() : 6.0;
    var smooth = 0.0, profile = 0, ink = 0;

    // smoothing is slow, so it is done again only when its slider moves
    var smoothed = [for (final i in ids) old[i]];
    void soften() {
      smoothed = [for (final i in ids) smoothShape(old[i], smooth)];
    }

    List<Shape> build() {
      final next = [...old];
      for (var k = 0; k < ids.length; k++) {
        final x = smoothed[k];
        final colour = [
          x.stroke,
          Colors.black,
          const Color(0xFF14508C),
          Colors.white
        ][ink];
        next[ids[k]] = x.copy(
            width: width,
            stroke: colour,
            cap: 0,
            // thin ends are for open lines; a closed border stays even
            profile: x.isLine ? profile : 0);
      }
      return next;
    }

    var result = build();
    setState(() {
      picked = {};
      shapes = result;
    });
    final keep = await showModalBottomSheet<bool>(
        context: context,
        barrierColor: Colors.transparent,
        builder: (c) => StatefulBuilder(builder: (c, redraw) {
              void apply(VoidCallback set) {
                set();
                result = build();
                redraw(() {});
                setState(() => shapes = result);
              }

              return SafeArea(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('${both('Lines', 'রেখা')}: ${ids.length}'),
                        _labSlider(both('Thickness', 'মোটা'), width, 1, 40,
                            (v) => apply(() => width = v)),
                        _labSlider(
                            both('Smooth', 'মসৃণ'),
                            smooth,
                            0,
                            10,
                            (v) => apply(() {
                                  smooth = v;
                                  soften();
                                })),
                        Wrap(spacing: 8, children: [
                          for (final (i, label) in [
                            both('Even', 'সমান'),
                            both('Both ends thin', 'দুই আগা সরু'),
                            both('Start thin', 'শুরু সরু'),
                            both('End thin', 'শেষ সরু'),
                          ].indexed)
                            ChoiceChip(
                                label: Text(label),
                                showCheckmark: false,
                                selected: profile == i,
                                onSelected: (_) => apply(() => profile = i)),
                        ]),
                        Wrap(spacing: 8, children: [
                          for (final (i, label) in [
                            both('Same colour', 'আগের রং'),
                            both('Black', 'কালো'),
                            both('Blue', 'নীল'),
                            both('White', 'সাদা'),
                          ].indexed)
                            ChoiceChip(
                                label: Text(label),
                                showCheckmark: false,
                                selected: ink == i,
                                onSelected: (_) => apply(() => ink = i)),
                        ]),
                        const SizedBox(height: 8),
                        FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: Text(both('Apply', 'রাখুন'))),
                      ])));
            }));
    if (!mounted) return;
    setState(() {
      if (keep == true) {
        commit(old);
      } else {
        shapes = old;
      }
      picked = chosen;
    });
  }

  /// Even wavy lines that stay inside the selected shape.
  Future<void> waveLines() async {
    final old = shapes, chosen = picked;
    final at = chosen.first;
    final target = old[at];
    if (target.locked) {
      message(both('Unlock first', 'আগে lock খুলুন'));
      return;
    }
    if (target.type == 'text' ||
        target.type == 'image' ||
        target.type == 'clip' ||
        target.isLine) {
      message(both('Select a closed shape (text: To Outline first)',
          'একটা বন্ধ আকার বাছুন (লেখা হলে আগে To Outline)'));
      return;
    }
    final box = target.worldPath.getBounds();
    var count = 7.0, thick = 0.5, height = 0.04, waves = 2.0;
    var upright = true, mirror = true, keepBase = true, ink = 0;
    var made = false;

    List<Shape> build() {
      final band = _waveBands(
          box, count.round(), thick, height, waves, upright, mirror);
      final r = combinePaths([band, target], 2).getBounds();
      made = !r.isEmpty;
      if (!made) return old;
      final colour =
          [Colors.white, Colors.black, target.color][ink];
      final lines = Shape('combo', [r.topLeft, r.bottomRight], colour,
          width: 0,
          name: 'Wave Lines',
          kids: [band, target.copy(group: 0)],
          op: 2,
          source: r);
      return [
        for (var i = 0; i < old.length; i++) ...[
          if (i != at || keepBase) old[i],
          if (i == at) lines,
        ]
      ];
    }

    var result = build();
    setState(() {
      picked = {};
      shapes = result;
    });
    final keep = await showModalBottomSheet<bool>(
        context: context,
        barrierColor: Colors.transparent,
        builder: (c) => StatefulBuilder(builder: (c, redraw) {
              void apply(VoidCallback set) {
                set();
                result = build();
                redraw(() {});
                setState(() => shapes = result);
              }

              return SafeArea(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        _labSlider(
                            '${both('Lines', 'রেখা')} ${count.round()}',
                            count,
                            2,
                            20,
                            (v) => apply(() => count = v)),
                        _labSlider(both('Thickness', 'মোটা'), thick, 0.1, 0.9,
                            (v) => apply(() => thick = v)),
                        _labSlider(both('Height', 'ঢেউয়ের উচ্চতা'), height, 0,
                            0.12, (v) => apply(() => height = v)),
                        _labSlider(both('Waves', 'ঢেউয়ের ঘনত্ব'), waves, 0.5, 5,
                            (v) => apply(() => waves = v)),
                        SwitchListTile(
                            title: Text(both('Upright lines', 'খাড়া রেখা')),
                            value: upright,
                            onChanged: (v) => apply(() => upright = v)),
                        SwitchListTile(
                            title: Text(
                                both('Mirror both sides', 'দুই পাশে আয়না')),
                            value: mirror,
                            onChanged: (v) => apply(() => mirror = v)),
                        SwitchListTile(
                            title: Text(
                                both('Keep the shape below', 'নিচের আকার রাখুন')),
                            value: keepBase,
                            onChanged: (v) => apply(() {
                                  keepBase = v;
                                  ink = v ? 0 : 2;
                                })),
                        Wrap(spacing: 8, children: [
                          for (final (i, label) in [
                            both('White', 'সাদা'),
                            both('Black', 'কালো'),
                            both('Shape colour', 'আকারের রং'),
                          ].indexed)
                            ChoiceChip(
                                label: Text(label),
                                showCheckmark: false,
                                selected: ink == i,
                                onSelected: (_) => apply(() => ink = i)),
                        ]),
                        const SizedBox(height: 8),
                        FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: Text(both('Apply', 'রাখুন'))),
                      ])));
            }));
    if (!mounted) return;
    setState(() {
      if (keep == true && made) {
        commit(old);
      } else {
        shapes = old;
        picked = chosen;
      }
    });
  }

  /// All the wavy bands as one pen shape. [height] is a part of the width
  /// that the bands are spread over.
  Shape _waveBands(Rect box, int count, double thick, double height,
      double waves, bool upright, bool mirror) {
    // "along" runs down a line, "across" goes from one line to the next
    final acrossFrom = upright ? box.left : box.top;
    final acrossSize = upright ? box.width : box.height;
    final alongSize = upright ? box.height : box.width;
    final alongFrom =
        (upright ? box.top : box.left) - alongSize * 0.05;
    final length = alongSize * 1.1;
    final middle =
        upright ? box.center.dx : box.center.dy;
    // upright + mirror: draw the left half, then copy it to the right
    final halves = upright && mirror;
    // lying + mirror: the wave turns back at the middle of each line
    final folded = !upright && mirror;

    final step = (halves ? acrossSize / 2 : acrossSize) / count;
    final half = step * thick / 2;
    final amp = acrossSize * height;
    final extra = (amp / step).ceil();
    final pieces = math.max(4, (waves * 4).ceil()) * (folded ? 2 : 1);
    // an even number, so that one point falls exactly in the middle
    final n = pieces.isOdd ? pieces + 1 : pieces;

    final points = <Offset>[];
    final breaks = <int>[];
    Offset place(double across, double along) =>
        upright ? Offset(across, along) : Offset(along, across);

    void ring(double centre, bool flipped) {
      if (points.isNotEmpty) breaks.add(points.length ~/ 3);
      double fix(double a) {
        if (!halves) return a;
        final left = math.min(a, middle);
        return flipped ? 2 * middle - left : left;
      }

      // where the line is at [u] (0..1) and which way it leans
      (double, double) wave(double u, int side) {
        var v = u, turn = 1.0;
        if (folded) {
          v = (u - 0.5).abs();
          turn = u > 0.5 || (u == 0.5 && side > 0) ? 1 : -1;
        }
        final a = 2 * math.pi * waves * v;
        return (
          amp * math.sin(a),
          amp * 2 * math.pi * waves * math.cos(a) * turn
        );
      }

      // one long edge of the band, and back along the other
      for (final (edge, way) in [(-half, 1), (half, -1)]) {
        for (var k = 0; k <= n; k++) {
          final j = way > 0 ? k : n - k;
          final u = j / n;
          Offset at(double du, double slope) => place(
              fix(centre + edge + wave(u, 0).$1 + slope * du),
              alongFrom + (u + du) * length);
          final here = at(0, 0);
          final third = way / n / 3;
          points.add(here);
          // handle coming in, handle going out; straight at both ends
          points.add(k == 0 ? here : at(-third, wave(u, -way).$2));
          points.add(k == n ? here : at(third, wave(u, way).$2));
        }
      }
    }

    for (var k = -extra; k < count + (halves ? 0 : extra); k++) {
      final centre = acrossFrom + (k + 0.5) * step;
      ring(centre, false);
      if (halves) ring(centre, true);
    }
    return Shape('pen', points, Colors.black,
        width: 0, closed: true, breaks: breaks);
  }

  /// Fill the biggest selected shape with copies of the other ones.
  Future<void> shapeFill() async {
    final old = shapes, chosen = picked;
    final ids = chosen.toList()..sort();
    if (ids.any((i) => old[i].locked)) {
      message(both('Unlock first', 'আগে lock খুলুন'));
      return;
    }
    // a group counts as one icon
    final units = <Object, List<Shape>>{};
    for (final i in ids) {
      units
          .putIfAbsent(old[i].group != 0 ? 'g${old[i].group}' : i, () => [])
          .add(old[i]);
    }
    Rect boxOf(List<Shape> u) => u
        .map((s) => s.worldPath.getBounds())
        .reduce((a, b) => a.expandToInclude(b));
    double area(List<Shape> u) => boxOf(u).width * boxOf(u).height;
    final list = units.values.toList()
      ..sort((a, b) => area(b).compareTo(area(a)));
    if (list.length < 2 || list.first.length != 1 || list.first[0].type == 'text') {
      message(both('Select one big shape and some icons (text: To Outline first)',
          'একটা বড় শেপ আর কয়েকটা আইকন বাছুন (লেখা হলে আগে To Outline)'));
      return;
    }
    final target = list.first[0];
    final icons = list.sublist(1);
    final area0 = target.worldPath, box = area0.getBounds();
    var big = 0.2, small = 0.05, gap = 0.01, tries = 0.5, spin = 45.0;
    var seed = 1, keepGuide = true, count = 0;

    List<Shape> build() {
      final random = math.Random(seed);
      final side = box.shortestSide;
      final placed = <(Offset, double)>[];
      final made = <Shape>[];
      var group = _newGroup;
      var r = math.max(big, small) * side / 2;
      final least = small * side / 2;
      while (r >= least * 0.99 && placed.length < 250) {
        for (var n = 0; n < 150 + tries * 850 && placed.length < 250; n++) {
          final c = Offset(box.left + random.nextDouble() * box.width,
              box.top + random.nextDouble() * box.height);
          if (!area0.contains(c) ||
              placed.any((p) => (p.$1 - c).distance < p.$2 + r + gap * side)) {
            continue;
          }
          var inside = true;
          for (var a = 0; a < 16 && inside; a++) {
            inside = area0.contains(c + Offset.fromDirection(a * math.pi / 8, r));
          }
          if (!inside) continue;
          final unit = icons[placed.length % icons.length];
          final from = boxOf(unit);
          final k = 2 * r / (Offset(from.width, from.height).distance * 0.85);
          final turned =
              (random.nextDouble() * 2 - 1) * spin * math.pi / 180;
          final g = unit.length > 1 ? group++ : 0;
          for (final s in unit) {
            made.add(scaled(s, k, from.center, c)
                .spin(c, turned)
                .copy(group: g));
          }
          placed.add((c, r));
        }
        r *= 0.82;
      }
      count = placed.length;
      return [
        for (var i = 0; i < old.length; i++)
          if (!chosen.contains(i) || (keepGuide && identical(old[i], target)))
            old[i],
        ...made,
      ];
    }

    var result = build();
    setState(() {
      picked = {};
      shapes = result;
    });
    final keep = await showModalBottomSheet<bool>(
        context: context,
        barrierColor: Colors.transparent,
        builder: (c) => StatefulBuilder(builder: (c, redraw) {
              void apply(VoidCallback set) {
                set();
                result = build();
                redraw(() {});
                setState(() => shapes = result);
              }

              return SafeArea(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('${both('Icons', 'আইকন')}: $count'),
                        _labSlider(both('Largest', 'সবচেয়ে বড়'), big, 0.05, 0.4,
                            (v) => apply(() => big = v)),
                        _labSlider(both('Smallest', 'সবচেয়ে ছোট'), small, 0.02,
                            0.2, (v) => apply(() => small = v)),
                        _labSlider(both('Gap', 'ফাঁক'), gap, 0, 0.05,
                            (v) => apply(() => gap = v)),
                        _labSlider(both('Density', 'ঘনত্ব'), tries, 0, 1,
                            (v) => apply(() => tries = v)),
                        _labSlider(both('Rotation', 'ঘোরানো'), spin, 0, 180,
                            (v) => apply(() => spin = v)),
                        SwitchListTile(
                            title: Text(both('Keep big shape', 'বড় শেপ রাখুন')),
                            value: keepGuide,
                            onChanged: (v) => apply(() => keepGuide = v)),
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          OutlinedButton(
                              onPressed: () => apply(() => seed++),
                              child: Text(both('Shuffle', 'আবার সাজাও'))),
                          const SizedBox(width: 12),
                          FilledButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: Text(both('Apply', 'রাখুন'))),
                        ]),
                      ])));
            }));
    if (!mounted) return;
    setState(() {
      if (keep == true && count > 0) {
        commit(old);
      } else {
        shapes = old;
        picked = chosen;
      }
    });
  }

  /// The main colour of the parts of a photo that become the shape.
  Future<Color> _inkOf(Shape photo, double level) async {
    final image = photo.picture?.image;
    final data = await image?.toByteData();
    if (image == null || data == null) return Colors.black;
    var r = 0, g = 0, b = 0, n = 0;
    final crop = photo.crop;
    final step = math.max(1, image.width ~/ 150);
    for (var y = (crop.top * image.height).floor();
        y < (crop.bottom * image.height).floor();
        y += step) {
      for (var x = (crop.left * image.width).floor();
          x < (crop.right * image.width).floor();
          x += step) {
        final at = (y * image.width + x) * 4;
        final red = data.getUint8(at),
            green = data.getUint8(at + 1),
            blue = data.getUint8(at + 2);
        if (data.getUint8(at + 3) < 200 ||
            0.299 * red + 0.587 * green + 0.114 * blue >= level * 255) {
          continue;
        }
        r += red;
        g += green;
        b += blue;
        n++;
      }
    }
    return n == 0 ? Colors.black : Color.fromARGB(255, r ~/ n, g ~/ n, b ~/ n);
  }

  /// Join all the pieces of one traced icon into one smooth shape.
  Shape _oneShape(List<Shape> pieces, double smooth) {
    final points = <Offset>[];
    final breaks = <int>[];
    for (final piece in pieces) {
      final pen = piece.type == 'pen';
      final marks = pen
          ? [0, ...piece.breaks, piece.points.length ~/ 3]
          : [0, piece.points.length];
      for (var m = 0; m + 1 < marks.length; m++) {
        final ring = [
          for (var k = marks[m]; k < marks[m + 1]; k++)
            piece.points[k * (pen ? 3 : 1)]
        ];
        if (ring.length < 3) continue;
        if (points.isNotEmpty) breaks.add(points.length ~/ 3);
        points.addAll(traceCurve(ring, smooth));
      }
    }
    return Shape('pen', points, Colors.black,
        width: 0, closed: true, breaks: breaks);
  }

  /// Turn every selected picture into one vector shape.
  Future<void> pngToShape() async {
    final old = shapes, chosen = picked;
    final ids = [
      for (final i in chosen.toList()..sort())
        if (old[i].type == 'image' && !old[i].locked) i
    ];
    if (ids.isEmpty) return;
    var level = 0.9, smooth = 1.2;
    var colour = true, run = 0, done = 0;

    // copies of one picture are traced once and then only moved into place
    final traced = <String, List<Shape>>{};

    final rounded = <String, Shape>{};

    Future<void> build() async {
      final mine = ++run;
      final made = <int, Shape>{};
      // copies of the same picture share one colour
      final inks = <String, Color>{};
      for (final i in ids) {
        final photo = old[i];
        final key = '${photo.picture!.data.hashCode} ${photo.crop} $level';
        var flat = traced[key];
        if (flat == null) {
          // let the screen breathe before the slow part
          await Future<void>.delayed(const Duration(milliseconds: 30));
          if (!mounted || mine != run) return;
          flat = traced[key] = traceImage(
              photo.copy(
                  points: const [Offset.zero, Offset(1000, 1000)], angle: 0),
              level);
        }
        final box = photo.box;
        final one = rounded['$key $smooth'] ??= _oneShape(flat, smooth);
        final placed = one.copy(points: [
          for (final p in one.points)
            turn(
                Offset(box.left + p.dx / 1000 * box.width,
                    box.top + p.dy / 1000 * box.height),
                box.center,
                photo.angle)
        ]);
        if (flat.isNotEmpty) {
          var ink = Colors.black as Color;
          if (colour) {
            ink = inks[photo.picture!.data] ??= await _inkOf(photo, level);
          }
          made[i] = placed.copy(color: ink, group: photo.group, opacity: photo.opacity);
        }
        if (!mounted || mine != run) return;
      }
      done = made.length;
      setState(() => shapes = [
            for (var i = 0; i < old.length; i++) made[i] ?? old[i]
          ]);
    }

    await build();
    if (!mounted) return;
    final keep = await showModalBottomSheet<bool>(
        context: context,
        barrierColor: Colors.transparent,
        builder: (c) => StatefulBuilder(builder: (c, redraw) {
              Future<void> again() async {
                await build();
                if (c.mounted) redraw(() {});
              }

              return SafeArea(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('${both('Shapes', 'শেপ')}: $done / ${ids.length}'),
                        Text(both('Sensitivity', 'সংবেদনশীলতা')),
                        Slider(
                            min: 0.2,
                            max: 1,
                            value: level,
                            onChanged: (v) => redraw(() => level = v),
                            onChangeEnd: (_) => again()),
                        Text(both('Smoothness', 'মসৃণতা')),
                        Slider(
                            max: 3,
                            value: smooth,
                            onChanged: (v) => redraw(() => smooth = v),
                            onChangeEnd: (_) => again()),
                        SwitchListTile(
                            title: Text(both('Keep main colour', 'আসল রং রাখুন')),
                            value: colour,
                            onChanged: (v) {
                              redraw(() => colour = v);
                              again();
                            }),
                        FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: Text(both('Apply', 'রাখুন'))),
                      ])));
            }));
    run++; // stop any work still going
    if (!mounted) return;
    setState(() {
      picked = chosen;
      if (keep == true && done > 0) {
        commit(old);
      } else {
        shapes = old;
      }
    });
  }

  int get _newGroup =>
      shapes.fold(0, (m, s) => math.max(m, s.group)) + 1;

  Future<void> openLowPoly() async {
    final old = shapes;
    final made = await Navigator.push<List<Shape>>(
        context,
        MaterialPageRoute(
            builder: (_) => LowPolyScreen(
                old, Size(widget.width, widget.height), clear)));
    if (made == null || made.isEmpty || !mounted) return;
    final group = _newGroup;
    change([...shapes, for (final s in made) s.copy(group: group)]);
    setState(() => picked = {
          for (var i = shapes.length - made.length; i < shapes.length; i++) i
        });
  }

  Future<void> openFold() async {
    final old = shapes;
    final i = picked.first;
    final s = withPoints(old[i]);
    if (s.locked) return message('This shape is locked');
    final corners = _straightCorners(s);
    if (corners == null) {
      return message(both('Fold works on shapes with straight sides',
          'ভাঁজ শুধু সোজা ধারওয়ালা শেপে কাজ করে'));
    }
    final centre = s.box.center;
    final next = await Navigator.push<List<Shape>>(
        context,
        MaterialPageRoute(
            builder: (_) => FoldScreen(
                old,
                i,
                s,
                [for (final p in corners) turn(p, centre, s.angle)],
                s.group != 0 ? s.group : _newGroup,
                Size(widget.width, widget.height),
                clear)));
    if (next == null || !mounted || !identical(old, shapes)) return;
    final extra = next.length - old.length;
    change(next);
    setState(() => picked = {for (var k = i; k <= i + extra; k++) k});
  }

  Future<void> openEdgeLight() async {
    final old = shapes;
    final i = picked.first;
    final s = withPoints(old[i]);
    if (s.locked) return message('This shape is locked');
    final corners = _straightCorners(s);
    if (corners == null) {
      return message(both('Edge Light works on shapes with straight sides',
          'Edge Light শুধু সোজা ধারওয়ালা শেপে কাজ করে'));
    }
    final centre = s.box.center;
    final e = _EdgeLight(old, i, s,
        [for (final p in corners) turn(p, centre, s.angle)],
        s.group != 0 ? s.group : _newGroup);
    setState(() => shapes = e.lit);
    final keep = await showModalBottomSheet<bool>(
        context: context,
        barrierColor: Colors.transparent,
        builder: (c) => StatefulBuilder(builder: (c, redraw) {
              void apply(VoidCallback set) {
                redraw(set);
                setState(() => shapes = e.lit);
              }

              Widget chip(String label, Set<int> which) => FilterChip(
                  showCheckmark: false,
                  label: Text(label),
                  selected:
                      which.isNotEmpty && e.sides.containsAll(which),
                  onSelected: (on) => apply(() => on
                      ? e.sides.addAll(which)
                      : e.sides.removeAll(which)));

              return SafeArea(
                  child: SingleChildScrollView(
                      padding: const EdgeInsets.all(12),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Wrap(spacing: 6, children: [
                          chip(both('Top', 'উপরে'), e.facing(const Offset(0, -1))),
                          chip(both('Bottom', 'নিচে'), e.facing(const Offset(0, 1))),
                          chip(both('Left', 'বামে'), e.facing(const Offset(-1, 0))),
                          chip(both('Right', 'ডানে'), e.facing(const Offset(1, 0))),
                          chip(both('All sides', 'চারদিক'),
                              {for (var k = 0; k < corners.length; k++) k}),
                          for (var k = 0; k < corners.length; k++)
                            chip(both('Side ${k + 1}', 'ধার ${k + 1}'), {k}),
                        ]),
                        _labSlider(both('Width', 'চওড়া'), e.wide, 0.03, 0.6,
                            (v) => apply(() => e.wide = v)),
                        _labSlider(both('Brightness', 'উজ্জ্বলতা'), e.bright,
                            0.1, 1, (v) => apply(() => e.bright = v)),
                        _labSlider(both('Softness', 'নরম ভাব'), e.soft, 0.05, 1,
                            (v) => apply(() => e.soft = v)),
                        _labSlider(both('Whiteness', 'সাদা ভাব'), e.white, 0, 1,
                            (v) => apply(() => e.white = v)),
                        FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: Text(both('Apply', 'রাখুন'))),
                      ])));
            }));
    if (!mounted) return;
    final added = e.lit.length - old.length;
    setState(() {
      if (keep == true && added > 0) {
        commit(old);
        picked = {for (var k = i; k <= i + added; k++) k};
      } else {
        shapes = old;
      }
    });
  }

  /// Light and dark shades for the picked shapes, from one side.
  Future<void> autoShade() async {
    final old = shapes;
    final ids = [
      for (final i in picked)
        if (!old[i].locked &&
            !old[i].isLine &&
            !const ['text', 'image', 'clip'].contains(old[i].type))
          i
    ];
    if (ids.isEmpty) {
      return message(both('Pick closed shapes first', 'আগে বন্ধ শেপ বাছুন'));
    }
    final centres = {
      for (final i in ids) i: old[i].worldPath.getBounds().center
    };
    final middle =
        centres.values.reduce((a, b) => a + b) / ids.length.toDouble();
    final reach = centres.values
        .fold(1.0, (double m, c) => math.max(m, (c - middle).distance));
    final colours = <Color>{
      for (final i in ids) old[i].color,
      const Color(0xFF0EA5E9),
      const Color(0xFF7C3AED),
      const Color(0xFFF97316),
      const Color(0xFFDC2626),
      const Color(0xFF65A30D),
    }.take(8).toList();
    Color? base; // null: every shape keeps its own colour
    var light = 315.0, strength = 0.2;

    List<Shape> shaded() {
      final a = light * math.pi / 180;
      final from = Offset(math.cos(a), math.sin(a));
      final out = [...old];
      for (final i in ids) {
        final s = old[i];
        final d = (centres[i]! - middle) / reach;
        var tilt = 0.0; // the longest side gives each piece its own slope
        if (s.type == 'poly') {
          var long = Offset.zero;
          for (var k = 0; k < s.points.length; k++) {
            final e = s.points[(k + 1) % s.points.length] - s.points[k];
            if (e.distance > long.distance) long = e;
          }
          tilt = math.cos(2 * (long.direction + s.angle - a));
        }
        final t = (0.65 * (d.dx * from.dx + d.dy * from.dy) + 0.35 * tilt)
            .clamp(-1.0, 1.0);
        final hsl = HSLColor.fromColor(base ?? s.color);
        final colour = hsl
            .withLightness((hsl.lightness + strength * t).clamp(0.05, 0.95))
            .toColor();
        out[i] = s.copy(
            color: colour,
            stroke: s.stroke == s.color ? colour : null,
            noGradient: true);
      }
      return out;
    }

    setState(() => shapes = shaded());
    final keep = await showModalBottomSheet<bool>(
        context: context,
        barrierColor: Colors.transparent,
        builder: (c) => StatefulBuilder(builder: (c, redraw) {
              void apply(VoidCallback set) {
                redraw(set);
                setState(() => shapes = shaded());
              }

              Widget dot(Color? colour) => GestureDetector(
                  onTap: () => apply(() => base = colour),
                  child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                          color: colour,
                          shape: BoxShape.circle,
                          border: Border.all(
                              color:
                                  base == colour ? look.accent : Colors.grey,
                              width: base == colour ? 3 : 1)),
                      child: colour == null
                          ? const Icon(Icons.palette_outlined, size: 18)
                          : null));

              return SafeArea(
                  child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          dot(null),
                          for (final x in colours) dot(x)
                        ]),
                        _labSlider(both('Light', 'আলোর দিক'), light, 0, 360,
                            (v) => apply(() => light = v)),
                        _labSlider(both('Strength', 'গভীরতা'), strength, 0,
                            0.45, (v) => apply(() => strength = v)),
                        FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: Text(both('Apply', 'রাখুন'))),
                      ])));
            }));
    if (!mounted) return;
    setState(() {
      if (keep == true) {
        commit(old);
      } else {
        shapes = old;
      }
    });
  }
}

/// The corners of a closed shape with straight sides, else null.
List<Offset>? _straightCorners(Shape s) {
  var corners = s.points;
  if (s.type == 'pen') {
    if (!s.closed || s.breaks.isNotEmpty) return null;
    final p = s.points;
    for (var k = 0; k < p.length; k += 3) {
      if ((p[k + 1] - p[k]).distance >= 0.5 ||
          (p[k + 2] - p[k]).distance >= 0.5) {
        return null;
      }
    }
    corners = [for (var k = 0; k < p.length; k += 3) p[k]];
  } else if (s.type != 'poly') {
    return null;
  }
  return corners.length < 3 ? null : corners;
}

Widget _labSlider(String label, double value, double min, double max,
        ValueChanged<double> onChanged) =>
    Row(children: [
      SizedBox(
          width: 80,
          child: Text(label, style: const TextStyle(fontSize: 12))),
      Expanded(
          child: Slider(
              value: value, min: min, max: max, onChanged: onChanged)),
    ]);

/// The page as it is, with extra drawing on top.
class _LabPainter extends CustomPainter {
  _LabPainter(this.shapes, this.clear, this.over);
  final List<Shape> shapes;
  final bool clear;
  final void Function(Canvas) over;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    if (!clear) {
      canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    }
    ArtPainter(shapes, -1).paint(canvas, size);
    over(canvas);
  }

  @override
  bool shouldRepaint(_LabPainter old) => true;
}

/// Tap three points for one piece; the colour is taken from the picture.
class LowPolyScreen extends StatefulWidget {
  const LowPolyScreen(this.shapes, this.page, this.clear, {super.key});
  final List<Shape> shapes;
  final Size page;
  final bool clear;

  @override
  State<LowPolyScreen> createState() => _LowPolyScreenState();
}

class _LowPolyScreenState extends State<LowPolyScreen> {
  final view = TransformationController();
  var points = <Offset>[];
  var pieces = <(List<int>, Color)>[];
  int sides = 3; // points for one piece
  Color? chosen; // null: the colour comes from the picture
  var waiting = <int>[]; // corners of the piece being made
  final past = <(List<Offset>, List<(List<int>, Color)>, List<int>)>[];
  bool seeThrough = false;
  ByteData? pixels;
  int wide = 0, high = 0;
  double scale = 1, fit = 1;

  @override
  void initState() {
    super.initState();
    read();
  }

  /// A copy of the page to take colours from. With photos on the page only
  /// they are read, at full strength, so a faded reference gives true colours.
  Future<void> read() async {
    final photos = [
      for (final s in widget.shapes)
        if (s.type == 'image' && !s.hidden) s.copy(opacity: 1)
    ];
    scale = math.min(1.0, 1200 / widget.page.longestSide);
    wide = math.max(1, (widget.page.width * scale).round());
    high = math.max(1, (widget.page.height * scale).round());
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    ArtPainter(photos.isEmpty ? widget.shapes : photos, -1)
        .paint(canvas, widget.page);
    final image = await recorder.endRecording().toImage(wide, high);
    final data = await image.toByteData();
    image.dispose();
    if (mounted) setState(() => pixels = data);
  }

  Color colourOf(List<Offset> v) {
    final mid = v.reduce((a, b) => a + b) / v.length.toDouble();
    final found = <Color>[];
    for (final p in [
      mid,
      for (final p in v) ...[
        Offset.lerp(mid, p, 0.33)!,
        Offset.lerp(mid, p, 0.66)!
      ]
    ]) {
      final x = (p.dx * scale).floor(), y = (p.dy * scale).floor();
      if (x < 0 || y < 0 || x >= wide || y >= high) continue;
      final at = (y * wide + x) * 4;
      if (pixels!.getUint8(at + 3) < 128) continue;
      found.add(Color.fromARGB(255, pixels!.getUint8(at),
          pixels!.getUint8(at + 1), pixels!.getUint8(at + 2)));
    }
    if (found.isEmpty) return const Color(0xFF9CA3AF);
    // the middle one by brightness, so edges do not muddy the colour
    found.sort(
        (p, q) => p.computeLuminance().compareTo(q.computeLuminance()));
    return found[found.length ~/ 2];
  }

  double get near => 20 / (fit * view.value.getMaxScaleOnAxis());

  void tap(Offset at) {
    if (pixels == null) return;
    var hit = -1;
    var best = near;
    for (var i = 0; i < points.length; i++) {
      final far = (points[i] - at).distance;
      if (far < best) {
        best = far;
        hit = i;
      }
    }
    if (hit >= 0 && waiting.contains(hit)) return;
    setState(() {
      past.add(([...points], [...pieces], [...waiting]));
      if (hit < 0) {
        points.add(at);
        hit = points.length - 1;
      }
      waiting.add(hit);
      if (waiting.length == sides) {
        final v = [for (final i in waiting) points[i]];
        var sum = 0.0;
        for (var i = 0; i < v.length; i++) {
          final q = v[(i + 1) % v.length];
          sum += v[i].dx * q.dy - q.dx * v[i].dy;
        }
        if (sum.abs() > 2) {
          pieces.add(([...waiting], chosen ?? colourOf(v)));
        }
        waiting = [];
      }
    });
  }

  void setSides(int n) => setState(() {
        sides = n.clamp(3, 8);
        if (waiting.length >= sides) waiting = [];
      });

  Future<void> pickColour() => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: ColorPicker(chosen ?? const Color(0xFF0EA5E9),
                  (x) => setState(() => chosen = x)))));

  Widget get controls => Padding(
      padding: const EdgeInsets.all(8),
      child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(both('Points', 'পয়েন্ট')),
            IconButton(
                onPressed: sides > 3 ? () => setSides(sides - 1) : null,
                icon: const Icon(Icons.remove_circle_outline)),
            Text('$sides'),
            IconButton(
                onPressed: sides < 8 ? () => setSides(sides + 1) : null,
                icon: const Icon(Icons.add_circle_outline)),
            ChoiceChip(
                label: Text(both('Picture colour', 'ছবির রং')),
                selected: chosen == null,
                onSelected: (_) => setState(() => chosen = null)),
            ChoiceChip(
                avatar: CircleAvatar(backgroundColor: chosen ?? Colors.grey),
                label: Text(both('My colour', 'নিজের রং')),
                selected: chosen != null,
                onSelected: (_) {
                  setState(() => chosen ??= const Color(0xFF0EA5E9));
                  pickColour();
                }),
          ]));

  void undo() {
    if (past.isEmpty) return;
    setState(() {
      final (p, t, w) = past.removeLast();
      points = p;
      pieces = t;
      waiting = w;
    });
  }

  List<Shape> get made => [
        for (final (ids, colour) in pieces)
          // a hair of border in the same colour hides the seams
          Shape('poly', [for (final i in ids) points[i]], colour,
              stroke: colour, width: 1, closed: true)
      ];

  Future<void> leave() async {
    final yes = pieces.isEmpty ||
        await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                        title: Text(both('Discard the pieces?',
                            'টুকরোগুলো বাদ দেবেন?')),
                        actions: [
                          TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: Text(both('No', 'না'))),
                          TextButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: Text(both('Yes', 'হ্যাঁ'))),
                        ])) ==
            true;
    if (yes && mounted) Navigator.pop(context);
  }

  void draw(Canvas canvas) {
    for (final (ids, colour) in pieces) {
      final path = Path()..addPolygon([for (final i in ids) points[i]], true);
      canvas.drawPath(path,
          Paint()..color = colour.withValues(alpha: seeThrough ? 0.4 : 1));
    }
    final r = near / 4;
    for (var i = 0; i < points.length; i++) {
      canvas.drawCircle(points[i], r * 1.4, Paint()..color = Colors.black);
      canvas.drawCircle(points[i], r,
          Paint()..color = waiting.contains(i) ? look.accent : Colors.white);
    }
    for (var i = 1; i < waiting.length; i++) {
      canvas.drawLine(
          points[waiting[i - 1]],
          points[waiting[i]],
          Paint()
            ..color = look.accent
            ..strokeWidth = r / 2);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: false,
      onPopInvokedWithResult: (done, _) {
        if (!done) leave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Low Poly'), actions: [
          IconButton(
              tooltip: both('See the picture', 'নিচের ছবি দেখুন'),
              onPressed: () => setState(() => seeThrough = !seeThrough),
              icon: Icon(seeThrough ? Icons.opacity : Icons.water_drop)),
          IconButton(onPressed: undo, icon: const Icon(Icons.undo)),
          IconButton(
              onPressed: () => Navigator.pop(context, made),
              icon: const Icon(Icons.check)),
        ]),
        body: Column(children: [
          Padding(
              padding: const EdgeInsets.all(8),
              child: Text(both(
                  'Tap $sides points in order (${pieces.length})',
                  'ঘুরিয়ে পরপর $sides টি পয়েন্টে চাপুন (${pieces.length})'))),
          Expanded(
              child: LayoutBuilder(builder: (context, box) {
            fit = math.min(box.maxWidth / widget.page.width,
                box.maxHeight / widget.page.height);
            return InteractiveViewer(
                transformationController: view,
                maxScale: 12,
                onInteractionEnd: (_) => setState(() {}),
                child: Center(
                    child: FittedBox(
                        child: GestureDetector(
                            onTapUp: (d) => tap(d.localPosition),
                            child: CustomPaint(
                                size: widget.page,
                                painter: _LabPainter(
                                    widget.shapes, widget.clear, draw))))));
          })),
          SafeArea(top: false, child: controls),
        ]),
      ));
}

/// Tap corners, or draw a line across the shape; that part folds.
class FoldScreen extends StatefulWidget {
  const FoldScreen(this.shapes, this.index, this.shape, this.corners,
      this.group, this.page, this.clear,
      {super.key});
  final List<Shape> shapes;
  final int index, group;
  final Shape shape;
  final List<Offset> corners; // as seen on the page
  final Size page;
  final bool clear;

  @override
  State<FoldScreen> createState() => _FoldScreenState();
}

class _FoldScreenState extends State<FoldScreen> {
  Offset? a, b;
  bool other = false; // fold the bigger part instead
  bool byLine = false, inward = false;
  final chosen = <int>{}; // corners to fold
  double amount = 0.3;
  double depth = 0.45, shadow = 0.5;
  double fit = 1;

  /// The part of the shape on one side of the line.
  List<Offset> part(double sign) {
    final d = b! - a!;
    double side(Offset p) =>
        sign * (d.dx * (p.dy - a!.dy) - d.dy * (p.dx - a!.dx));
    final out = <Offset>[];
    final c = widget.corners;
    for (var i = 0; i < c.length; i++) {
      final p = c[i], q = c[(i + 1) % c.length];
      final sp = side(p), sq = side(q);
      if (sp >= 0) out.add(p);
      if (sp * sq < 0) out.add(Offset.lerp(p, q, sp / (sp - sq))!);
    }
    return out;
  }

  double area(List<Offset> p) {
    var sum = 0.0;
    for (var i = 0; i < p.length; i++) {
      final q = p[(i + 1) % p.length];
      sum += p[i].dx * q.dy - q.dx * p[i].dy;
    }
    return sum.abs() / 2;
  }

  Shape polygon(List<Offset> points) {
    final j = widget.shape.toJson();
    j['t'] = 'poly';
    j['z'] = true;
    j['p'] = [for (final p in points) ...[p.dx, p.dy]];
    final picture = widget.shape.picture;
    return Shape.fromJson(
            j, {if (picture != null) picture.data: picture})
        .copy(angle: 0, radius: 0, group: widget.group);
  }

  /// A folded part: on top with a shadow, or tucked in (darker inside).
  Shape flapShape(List<Offset> turned, Offset on, Offset d) {
    final mid = turned.reduce((x, y) => x + y) / turned.length.toDouble();
    final away = mid - (on + d * ((mid - on).dx * d.dx + (mid - on).dy * d.dy));
    final n = away / math.max(away.distance, 0.001);
    final base = widget.shape.color;
    final dark =
        Color.lerp(base, Colors.black, inward ? math.min(depth + 0.2, 1.0) : depth)!;
    final end = inward ? base : Color.lerp(base, Colors.black, depth * 0.15)!;
    final piece = polygon(turned);
    final r = piece.box;
    final w = math.max(r.width, 1.0);
    final along = [
      for (final p in turned)
        (p - r.center).dx * n.dx + (p - r.center).dy * n.dy
    ];
    final from = (0.5 + along.reduce(math.min) / w).clamp(0.0, 1.0);
    final to = (0.5 + along.reduce(math.max) / w).clamp(from, 1.0);
    return piece.copy(
        color: dark,
        color2: end,
        stops: [
          from,
          dark.toARGB32().toDouble(),
          to,
          end.toARGB32().toDouble()
        ],
        turnColor: n.direction * 180 / math.pi,
        radial: false,
        shadow: inward ? 0 : widget.page.width * 0.008 * shadow,
        blur: inward ? 0 : widget.page.width * 0.035 * shadow);
  }

  List<Shape> put(List<Offset> body, List<Shape> flaps) => [...widget.shapes]
    ..[widget.index] = polygon(body)
    ..insertAll(widget.index + 1, flaps);

  /// Every chosen corner folded by [amount].
  List<Shape>? get cornersFolded {
    if (chosen.isEmpty) return null;
    final c = widget.corners, body = <Offset>[], flaps = <Shape>[];
    for (var i = 0; i < c.length; i++) {
      final v = c[i];
      if (!chosen.contains(i)) {
        body.add(v);
        continue;
      }
      final p = c[(i + c.length - 1) % c.length] - v;
      final q = c[(i + 1) % c.length] - v;
      final far = amount * math.min(p.distance, q.distance);
      final one = v + p / math.max(p.distance, 0.001) * far;
      final two = v + q / math.max(q.distance, 0.001) * far;
      body.addAll([one, two]);
      final d = (two - one) / math.max((two - one).distance, 0.001);
      final foot = one + d * ((v - one).dx * d.dx + (v - one).dy * d.dy);
      flaps.add(flapShape([one, two, foot * 2 - v], one, d));
    }
    return put(body, flaps);
  }

  /// The new list of shapes, or null while nothing is folded.
  List<Shape>? get folded {
    if (!byLine) return cornersFolded;
    if (a == null || b == null || (b! - a!).distance < 10 / fit) return null;
    var keep = part(1), flap = part(-1);
    if (keep.length < 3 || flap.length < 3) return null;
    if (area(keep) < 1 || area(flap) < 1) return null;
    if ((area(flap) > area(keep)) != other) (keep, flap) = (flap, keep);
    final d = (b! - a!) / (b! - a!).distance;
    Offset foot(Offset p) =>
        a! + d * ((p - a!).dx * d.dx + (p - a!).dy * d.dy);
    return put(
        keep, [flapShape([for (final p in flap) foot(p) * 2 - p], a!, d)]);
  }

  void tap(Offset at) {
    if (byLine) return;
    final c = widget.corners;
    var found = -1;
    var best = 40 / fit;
    for (var i = 0; i < c.length; i++) {
      if ((c[i] - at).distance < best) {
        best = (c[i] - at).distance;
        found = i;
      }
    }
    if (found < 0) return;
    setState(() {
      if (!chosen.remove(found)) chosen.add(found);
    });
  }

  Widget choice(String label, bool on, VoidCallback set) => ChoiceChip(
      label: Text(label), selected: on, onSelected: (_) => setState(set));

  @override
  Widget build(BuildContext context) {
    final next = folded;
    return Scaffold(
      appBar: AppBar(title: Text(both('Fold', 'ভাঁজ')), actions: [
        IconButton(
            tooltip: both('Other part', 'অন্য অংশ'),
            onPressed: () => setState(() => other = !other),
            icon: const Icon(Icons.swap_horiz)),
        IconButton(
            onPressed:
                next == null ? null : () => Navigator.pop(context, next),
            icon: const Icon(Icons.check)),
      ]),
      body: SafeArea(
          child: Column(children: [
        Padding(
            padding: const EdgeInsets.all(8),
            child: Text(byLine
                ? both('Drag a line across the shape',
                    'শেপের উপর দিয়ে আঙুল টেনে ভাঁজের দাগ দিন')
                : both('Tap one or more corners',
                    'এক বা একাধিক কোণার পয়েন্টে চাপ দিন'))),
        Expanded(
            child: LayoutBuilder(builder: (context, box) {
          fit = math.min(box.maxWidth / widget.page.width,
              box.maxHeight / widget.page.height);
          return Center(
              child: FittedBox(
                  child: GestureDetector(
                      onTapUp: (d) => tap(d.localPosition),
                      onPanStart: !byLine ? null : (d) => setState(() {
                            a = d.localPosition;
                            b = null;
                          }),
                      onPanUpdate: !byLine
                          ? null
                          : (d) =>
                          setState(() => b = d.localPosition),
                      child: CustomPaint(
                          size: widget.page,
                          painter: _LabPainter(
                              next ?? widget.shapes, widget.clear, (canvas) {
                            if (!byLine) {
                              for (var i = 0; i < widget.corners.length; i++) {
                                canvas.drawCircle(
                                    widget.corners[i],
                                    7 / fit,
                                    Paint()
                                      ..color = chosen.contains(i)
                                          ? look.accent
                                          : Colors.grey);
                              }
                            } else if (a != null && b != null) {
                              canvas.drawLine(
                                  a!,
                                  b!,
                                  Paint()
                                    ..color = look.accent
                                    ..strokeWidth = 2 / fit);
                            }
                          })))));
        })),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(children: [
              Wrap(spacing: 8, children: [
                choice(both('Points', 'পয়েন্ট'), !byLine, () => byLine = false),
                choice(both('Line', 'দাগ টেনে'), byLine, () => byLine = true),
                choice(both('On top', 'উপরে'), !inward, () => inward = false),
                choice(both('Tuck in', 'ভেতরে'), inward, () => inward = true),
              ]),
              if (!byLine)
                _labSlider(both('Fold', 'ভাঁজ'), amount, 0.05, 0.48,
                    (v) => setState(() => amount = v)),
              _labSlider(both('Darkness', 'গাঢ়ভাব'), depth, 0, 0.8,
                  (v) => setState(() => depth = v)),
              _labSlider(both('Shadow', 'ছায়া'), shadow, 0, 1,
                  (v) => setState(() => shadow = v)),
            ])),
      ])),
    );
  }
}

/// Tap a side of the shape; a soft light is laid along it.
class _EdgeLight {
  _EdgeLight(
      this.shapes, this.index, this.shape, this.corners, this.group);
  final List<Shape> shapes;
  final int index, group;
  final Shape shape;
  final List<Offset> corners; // as seen on the page
  late final Set<int> sides = {top};
  double wide = 0.15, bright = 0.85;
  double soft = 1, white = 0.5; // how gradual the fade, how white the light

  Offset end(int k) => corners[(k + 1) % corners.length];

  /// The side that lies highest on the page.
  int get top {
    var best = 0;
    for (var k = 1; k < corners.length; k++) {
      if (corners[k].dy + end(k).dy <
          corners[best].dy + end(best).dy) {
        best = k;
      }
    }
    return best;
  }

  /// Unit arrow from side [k] into the shape.
  Offset inward(int k) {
    var turning = 0.0;
    for (var i = 0; i < corners.length; i++) {
      final p = corners[i], q = end(i);
      turning += p.dx * q.dy - q.dx * p.dy;
    }
    final e = end(k) - corners[k];
    final n = Offset(-e.dy, e.dx) / math.max(e.distance, 0.001);
    return turning >= 0 ? n : -n;
  }

  /// The strip of light along side [k].
  Shape? band(int k) {
    final from = corners[k], n = inward(k);
    double depth(Offset p) => (p - from).dx * n.dx + (p - from).dy * n.dy;
    final reach = corners.map(depth).reduce(math.max);
    final width = reach * wide;
    final out = <Offset>[];
    for (var i = 0; i < corners.length; i++) {
      final p = corners[i], q = end(i);
      final a = width - depth(p), b = width - depth(q);
      if (a >= 0) out.add(p);
      if (a * b < 0) out.add(Offset.lerp(p, q, a / (a - b))!);
    }
    if (out.length < 3 || width < 1) return null;

    final j = shape.toJson();
    j['t'] = 'poly';
    j['z'] = true;
    j['p'] = [for (final p in out) ...[p.dx, p.dy]];
    final picture = shape.picture;
    final strip = Shape.fromJson(
            j, {if (picture != null) picture.data: picture})
        .copy(angle: 0, radius: 0);

    final r = strip.box;
    final length = math.max(r.width, 1.0);
    final at = (from - r.center).dx * n.dx + (from - r.center).dy * n.dy;
    final first = (0.5 + at / length).clamp(0.0, 1.0);
    final last = (0.5 + (at + width) / length).clamp(first, 1.0);
    // less soft: the light stays full for longer before it fades
    final hold = first + (last - first) * (1 - soft);
    final light = Color.lerp(shape.color, Colors.white, white)!
        .withValues(alpha: 1);
    final gone = light.withValues(alpha: 0);
    return strip.copy(
        color: light,
        color2: gone,
        stops: [
          first,
          light.toARGB32().toDouble(),
          if (soft < 0.999) ...[hold, light.toARGB32().toDouble()],
          last,
          gone.toARGB32().toDouble()
        ],
        turnColor: n.direction * 180 / math.pi,
        radial: false,
        width: 0,
        shadow: 0,
        blur: 0,
        opacity: bright * shape.opacity,
        name: 'Edge light',
        group: group);
  }

  List<Shape> get lit => [...this.shapes]
    ..[index] = shape.copy(group: group)
    ..insertAll(index + 1, [
      for (final k in sides)
        if (band(k) case final strip?) strip
    ]);

  /// The sides that face [way].
  Set<int> facing(Offset way) => {
        for (var k = 0; k < corners.length; k++)
          if (-(inward(k).dx * way.dx + inward(k).dy * way.dy) > 0.38) k
      };
}
