// EDITOR FILE V6
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _orange = Color(0xFFFF7A3D);

Offset turn(Offset p, Offset c, double a) {
  final d = p - c;
  return c +
      Offset(d.dx * math.cos(a) - d.dy * math.sin(a),
          d.dx * math.sin(a) + d.dy * math.cos(a));
}

class Shape {
  Shape(this.type, this.points, this.color,
      {this.stroke = Colors.black,
      this.width = 3,
      this.text = '',
      this.angle = 0,
      this.size = 80,
      this.closed = false});
  final String type, text;
  final List<Offset> points;
  final Color color, stroke;
  final double width, angle, size;
  final bool closed;

  Shape copy(
          {List<Offset>? points,
          Color? color,
          Color? stroke,
          double? width,
          double? angle,
          double? size,
          bool? closed}) =>
      Shape(type, points ?? this.points, color ?? this.color,
          stroke: stroke ?? this.stroke,
          width: width ?? this.width,
          angle: angle ?? this.angle,
          size: size ?? this.size,
          closed: closed ?? this.closed,
          text: text);

  bool get isLine => type == 'pencil' || (type == 'pen' && !closed);

  TextPainter get textPainter => TextPainter(
        text: TextSpan(
            text: text, style: TextStyle(color: color, fontSize: size)),
        textDirection: TextDirection.ltr,
      )..layout();

  Path get path {
    final p = Path();
    if (type == 'text') return p..addRect(points[0] & textPainter.size);
    if (type == 'rect') return p..addRect(Rect.fromPoints(points[0], points[1]));
    if (type == 'oval') return p..addOval(Rect.fromPoints(points[0], points[1]));
    p.moveTo(points[0].dx, points[0].dy);
    if (type == 'pen') {
      void curve(Offset a, Offset b, Offset end) =>
          p.cubicTo(a.dx, a.dy, b.dx, b.dy, end.dx, end.dy);
      for (var i = 3; i < points.length; i += 3) {
        curve(points[i - 1], points[i + 1], points[i]);
      }
      if (closed) {
        curve(points.last, points[1], points[0]);
        p.close();
      }
      return p;
    }
    for (final q in points) {
      p.lineTo(q.dx, q.dy);
    }
    return p;
  }

  Rect get box => path.getBounds();

  Rect get visual {
    final r = box;
    final c = [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]
        .map((p) => turn(p, r.center, angle))
        .toList();
    final xs = c.map((p) => p.dx);
    final ys = c.map((p) => p.dy);
    return Rect.fromLTRB(xs.reduce(math.min), ys.reduce(math.min),
        xs.reduce(math.max), ys.reduce(math.max));
  }

  bool hit(Offset p) =>
      box.inflate(30).contains(turn(p, box.center, -angle));

  Shape shift(Offset d) =>
      copy(points: points.map((p) => p + d).toList());

  Shape scale(double sx, double sy) {
    final c = box.center;
    if (type == 'text') {
      if (sx != sy) return this;
      final next = copy(size: math.max(10, size * sx));
      final s = next.textPainter.size;
      return next.copy(points: [c - Offset(s.width / 2, s.height / 2)]);
    }
    return copy(points: [
      for (final p in points)
        c + Offset((p.dx - c.dx) * sx, (p.dy - c.dy) * sy)
    ]);
  }

  int nodeAt(Offset world) {
    if (type == 'text' || type == 'pencil') return -1;
    final p = turn(world, box.center, -angle);
    for (var i = 0; i < points.length; i++) {
      if (type == 'pen' && i % 3 != 0) continue;
      if ((points[i] - p).distance < 45) return i;
    }
    for (var i = 0; i < points.length; i++) {
      if ((points[i] - p).distance < 45) return i;
    }
    return -1;
  }

  Shape moveNode(int i, Offset world) {
    final local = turn(world, box.center, -angle);
    final list = [...points];
    if (type != 'pen') {
      list[i] = local;
    } else if (i % 3 == 0) {
      final d = local - list[i];
      for (var j = i; j < i + 3; j++) {
        list[j] += d;
      }
    } else {
      final anchor = list[i - i % 3];
      list[i] = local;
      list[i % 3 == 1 ? i + 1 : i - 1] = anchor * 2 - local;
    }
    final next = copy(points: list);
    final k = box.center - next.box.center;
    return next.shift(k - turn(k, Offset.zero, angle));
  }

  Map<String, dynamic> toJson() => {
        't': type,
        'c': color.toARGB32(),
        'k': stroke.toARGB32(),
        'w': width,
        'x': text,
        'a': angle,
        'f': size,
        'z': closed,
        'p': [for (final q in points) ...[q.dx, q.dy]],
      };

  static Shape fromJson(dynamic j) {
    final n = (j['p'] as List).map((v) => (v as num).toDouble()).toList();
    final pencil = j['t'] == 'pencil';
    return Shape(
      j['t'],
      [for (var i = 0; i < n.length; i += 2) Offset(n[i], n[i + 1])],
      Color(j['c']),
      stroke: Color(j['k'] ?? (pencil ? j['c'] : 0xFF000000)),
      width: (j['w'] as num?)?.toDouble() ?? (pencil ? 8 : 3),
      text: j['x'] ?? '',
      angle: (j['a'] as num?)?.toDouble() ?? 0,
      size: (j['f'] as num?)?.toDouble() ?? 80,
      closed: j['z'] ?? false,
    );
  }
}

class Doc {
  Doc(this.id, this.w, this.h, this.time, this.shapes);
  final String id;
  final double w, h;
  final int time;
  final List<Shape> shapes;
}

Future<List<Doc>> loadDocs() async {
  final prefs = await SharedPreferences.getInstance();
  final docs = <Doc>[];
  for (final key in prefs.getKeys().where((k) => k.startsWith('doc_'))) {
    final j = jsonDecode(prefs.getString(key)!);
    docs.add(Doc(
      key.substring(4),
      (j['w'] as num).toDouble(),
      (j['h'] as num).toDouble(),
      j['time'],
      (j['s'] as List).map(Shape.fromJson).toList(),
    ));
  }
  docs.sort((a, b) => b.time.compareTo(a.time));
  return docs;
}

Future<void> deleteDoc(String id) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove('doc_$id');
}

class CanvasScreen extends StatefulWidget {
  const CanvasScreen(this.width, this.height, {this.doc, super.key});
  final double width;
  final double height;
  final Doc? doc;

  @override
  State<CanvasScreen> createState() => _CanvasScreenState();
}

class _CanvasScreenState extends State<CanvasScreen> {
  late final String id =
      widget.doc?.id ?? '${DateTime.now().millisecondsSinceEpoch}';
  late List<Shape> shapes = widget.doc?.shapes ?? [];
  List<Shape> before = [];
  final undoList = <List<Shape>>[];
  final redoList = <List<Shape>>[];
  String tool = 'rect';
  Color fill = Colors.blue;
  Color stroke = Colors.black;
  double lineWidth = 6;
  bool editStroke = false;
  bool closing = false;
  int selected = -1;
  int penIndex = -1;
  int node = -1;
  int? pointer;
  Offset start = Offset.zero;

  Future<void> save() async {
    final data = jsonEncode({
      'w': widget.width,
      'h': widget.height,
      'time': DateTime.now().millisecondsSinceEpoch,
      's': [for (final s in shapes) s.toJson()],
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('doc_$id', data);
  }

  Shape make(List<Offset> points) =>
      Shape(tool, points, fill, stroke: stroke, width: lineWidth);

  void down(PointerDownEvent e) {
    if (pointer != null || tool == 'hand') return;
    pointer = e.pointer;
    before = shapes;
    start = e.localPosition;
    if (tool == 'text') return;
    setState(() {
      if (tool == 'select') {
        selected = shapes.lastIndexWhere((s) => s.hit(start));
      } else if (tool == 'node') {
        node = selected == -1 ? -1 : shapes[selected].nodeAt(start);
        if (node == -1) {
          selected = shapes.lastIndexWhere((s) => s.hit(start));
        }
      } else if (tool == 'pen') {
        penDown();
      } else {
        selected = -1;
        shapes = [...shapes, make([start, start])];
      }
    });
  }

  void penDown() {
    closing = false;
    final point = [start, start, start];
    if (penIndex == -1) {
      shapes = [...shapes, make(point)];
      penIndex = shapes.length - 1;
    } else {
      final s = shapes[penIndex];
      if (s.points.length >= 9 && (s.points[0] - start).distance < 45) {
        closing = true;
        return;
      }
      shapes = [...shapes];
      shapes[penIndex] = s.copy(points: [...s.points, ...point]);
    }
    selected = penIndex;
  }

  void move(PointerMoveEvent e) {
    if (e.pointer != pointer || tool == 'text') return;
    final p = e.localPosition;
    setState(() {
      if (tool == 'select') {
        if (selected == -1 || p == start) return;
        shapes = [...before];
        shapes[selected] = before[selected].shift(p - start);
      } else if (tool == 'node') {
        if (node == -1) return;
        shapes = [...before];
        shapes[selected] = before[selected].moveNode(node, p);
      } else if (tool == 'pen') {
        if (closing || (p - start).distance < 15) return;
        final s = shapes[penIndex];
        final list = [...s.points];
        list[list.length - 2] = start * 2 - p;
        list[list.length - 1] = p;
        shapes = [...shapes];
        shapes[penIndex] = s.copy(points: list);
      } else {
        final points =
            tool == 'pencil' ? [...shapes.last.points, p] : [start, p];
        shapes = [...before, make(points)];
      }
    });
  }

  void up(PointerEvent e) {
    if (e.pointer != pointer) return;
    pointer = null;
    if (tool == 'text') {
      addText(start);
      return;
    }
    setState(() {
      if (tool == 'pen' && closing) {
        shapes = [...shapes];
        shapes[penIndex] = shapes[penIndex].copy(closed: true);
        penIndex = -1;
      } else if (['rect', 'oval', 'pencil'].contains(tool) &&
          shapes.last.box.longestSide < 5) {
        shapes = before;
      }
      if (!identical(shapes, before)) {
        undoList.add(before);
        redoList.clear();
        save();
      }
    });
  }

  Future<void> addText(Offset at) async {
    var value = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Write text'),
        content: TextField(autofocus: true, onChanged: (v) => value = v),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Add')),
        ],
      ),
    );
    if (ok == true && value.trim().isNotEmpty && mounted) {
      change([...shapes, Shape('text', [at], fill, text: value)]);
    }
  }

  void change(List<Shape> next) {
    setState(() {
      undoList.add(shapes);
      redoList.clear();
      shapes = next;
      penIndex = -1;
    });
    save();
  }

  void history(List<List<Shape>> from, List<List<Shape>> to) {
    if (from.isEmpty || pointer != null) return;
    setState(() {
      to.add(shapes);
      shapes = from.removeLast();
      selected = -1;
      penIndex = -1;
    });
    save();
  }

  void edit(Shape Function(Shape) action) {
    if (selected == -1) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Select a shape first')));
      return;
    }
    final next = [...shapes];
    next[selected] = action(next[selected]);
    change(next);
  }

  void duplicate() {
    if (selected == -1) return;
    final next = [...shapes, shapes[selected].shift(const Offset(40, 40))];
    setState(() {
      tool = 'select';
      selected = next.length - 1;
    });
    change(next);
  }

  void align(String side) {
    edit((s) {
      final r = s.visual;
      final w = widget.width, h = widget.height;
      return s.shift(switch (side) {
        'Left' => Offset(-r.left, 0),
        'Center' => Offset(w / 2 - r.center.dx, 0),
        'Right' => Offset(w - r.right, 0),
        'Top' => Offset(0, -r.top),
        'Middle' => Offset(0, h / 2 - r.center.dy),
        _ => Offset(0, h - r.bottom),
      });
    });
  }

  void pickColor(Color c) {
    setState(() => editStroke ? stroke = c : fill = c);
    if (selected == -1) return;
    final drawing = penIndex;
    edit((s) => editStroke ? s.copy(stroke: c) : s.copy(color: c));
    penIndex = drawing;
  }

  void deleteSelected() {
    if (selected == -1) return;
    final next = [...shapes]..removeAt(selected);
    selected = -1;
    change(next);
  }

  void reorder(int i, int step) {
    final j = i + step;
    if (j < 0 || j >= shapes.length) return;
    final next = [...shapes];
    next[i] = shapes[j];
    next[j] = shapes[i];
    selected = j;
    change(next);
  }

  void showLayers() {
    showModalBottomSheet(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              if (shapes.isEmpty) const ListTile(title: Text('No layers yet')),
              for (var i = shapes.length - 1; i >= 0; i--)
                ListTile(
                  selected: i == selected,
                  title: Text('${shapes[i].type} ${i + 1}'),
                  onTap: () {
                    setState(() {
                      tool = 'select';
                      selected = i;
                      penIndex = -1;
                    });
                    setSheet(() {});
                  },
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final step in [1, -1])
                        IconButton(
                          icon: Icon(step == 1
                              ? Icons.arrow_upward
                              : Icons.arrow_downward),
                          onPressed: () {
                            reorder(i, step);
                            setSheet(() {});
                          },
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget arrangeBar() {
    const step = math.pi / 12;
    final actions = <String, VoidCallback>{
      'Copy': duplicate,
      'Bigger': () => edit((s) => s.scale(1.1, 1.1)),
      'Smaller': () => edit((s) => s.scale(0.9, 0.9)),
      'Wider': () => edit((s) => s.scale(1.1, 1)),
      'Narrower': () => edit((s) => s.scale(0.9, 1)),
      'Taller': () => edit((s) => s.scale(1, 1.1)),
      'Shorter': () => edit((s) => s.scale(1, 0.9)),
      'Rotate ⟲': () => edit((s) => s.copy(angle: s.angle - step)),
      'Rotate ⟳': () => edit((s) => s.copy(angle: s.angle + step)),
      for (final side in [
        'Left',
        'Center',
        'Right',
        'Top',
        'Middle',
        'Bottom'
      ])
        side: () => align(side),
    };
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final a in actions.entries)
            TextButton(onPressed: a.value, child: Text(a.key)),
        ],
      ),
    );
  }

  Widget toolButton(String name, IconData icon) {
    return Expanded(
      child: IconButton(
        icon: Icon(icon, color: tool == name ? _orange : Colors.white),
        onPressed: () => setState(() {
          tool = name;
          penIndex = -1;
          if (name != 'select' && name != 'node') selected = -1;
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: Text('${widget.width.toInt()} × ${widget.height.toInt()}'),
        actions: [
          IconButton(
              icon: const Icon(Icons.undo),
              onPressed: () => history(undoList, redoList)),
          IconButton(
              icon: const Icon(Icons.redo),
              onPressed: () => history(redoList, undoList)),
          IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: deleteSelected),
        ],
      ),
      body: InteractiveViewer(
        panEnabled: tool == 'hand',
        scaleEnabled: tool == 'hand',
        minScale: 0.2,
        maxScale: 10,
        boundaryMargin: const EdgeInsets.all(500),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: FittedBox(
              child: SizedBox(
                width: widget.width,
                height: widget.height,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: down,
                  onPointerMove: move,
                  onPointerUp: up,
                  onPointerCancel: up,
                  child: CustomPaint(
                    painter: ArtPainter(shapes, selected,
                        nodes: tool == 'node' || tool == 'pen'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            arrangeBar(),
            Row(
              children: [
                for (final isStroke in [false, true])
                  TextButton(
                    onPressed: () => setState(() => editStroke = isStroke),
                    child: Text(isStroke ? 'Stroke' : 'Fill',
                        style: TextStyle(
                            color: editStroke == isStroke
                                ? _orange
                                : Colors.grey)),
                  ),
                Expanded(
                  child: Slider(
                    max: 40,
                    value: lineWidth,
                    onChangeStart: (_) => before = shapes,
                    onChanged: (v) => setState(() {
                      lineWidth = v;
                      if (selected == -1) return;
                      shapes = [...shapes];
                      shapes[selected] = shapes[selected].copy(width: v);
                    }),
                    onChangeEnd: (_) {
                      if (identical(shapes, before)) return;
                      undoList.add(before);
                      redoList.clear();
                      save();
                    },
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final c in [
                  Colors.blue,
                  Colors.red,
                  Colors.green,
                  Colors.yellow,
                  Colors.black,
                  Colors.white,
                ])
                  GestureDetector(
                    onTap: () => pickColor(c),
                    child: CircleAvatar(
                      radius: 18,
                      backgroundColor: (editStroke ? stroke : fill) == c
                          ? _orange
                          : Colors.grey,
                      child: CircleAvatar(radius: 14, backgroundColor: c),
                    ),
                  ),
              ],
            ),
            Row(
              children: [
                toolButton('hand', Icons.pan_tool_outlined),
                toolButton('select', Icons.near_me),
                toolButton('node', Icons.control_point),
                toolButton('rect', Icons.crop_square),
                toolButton('oval', Icons.circle_outlined),
                toolButton('pencil', Icons.edit),
                toolButton('pen', Icons.gesture),
                toolButton('text', Icons.title),
                Expanded(
                  child: IconButton(
                      icon: const Icon(Icons.layers_outlined),
                      onPressed: showLayers),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class ArtPainter extends CustomPainter {
  ArtPainter(this.shapes, this.selected, {this.nodes = false});
  final List<Shape> shapes;
  final int selected;
  final bool nodes;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (var i = 0; i < shapes.length; i++) {
      final s = shapes[i];
      final c = s.box.center;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(s.angle);
      canvas.translate(-c.dx, -c.dy);
      if (s.type == 'text') {
        s.textPainter.paint(canvas, s.points[0]);
      } else {
        if (!s.isLine) canvas.drawPath(s.path, Paint()..color = s.color);
        if (s.isLine || s.width > 0) {
          canvas.drawPath(
              s.path,
              line
                ..color = s.stroke
                ..strokeWidth = s.isLine ? math.max(s.width, 2) : s.width);
        }
      }
      if (i == selected) {
        if (nodes && s.type != 'text' && s.type != 'pencil') {
          drawNodes(canvas, s);
        } else {
          canvas.drawRect(s.box.inflate(10),
              line..color = _orange..strokeWidth = 6);
        }
      }
      canvas.restore();
    }
  }

  void drawNodes(Canvas canvas, Shape s) {
    final dot = Paint()..color = _orange;
    final thin = Paint()
      ..color = _orange
      ..strokeWidth = 3;
    for (var i = 0; i < s.points.length; i++) {
      final p = s.points[i];
      if (s.type == 'pen' && i % 3 != 0) {
        final anchor = s.points[i - i % 3];
        if (p == anchor) continue;
        canvas.drawLine(anchor, p, thin);
        canvas.drawCircle(p, 12, dot);
      } else {
        canvas.drawRect(
            Rect.fromCenter(center: p, width: 30, height: 30), dot);
      }
    }
  }

  @override
  bool shouldRepaint(ArtPainter old) => true;
}
