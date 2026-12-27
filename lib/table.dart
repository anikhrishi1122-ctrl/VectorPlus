// TABLE FILE V2: a table made of ordinary boxes and texts.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'editor.dart';
import 'paint.dart';

/// What the editor has to do: [next] new shapes (or null), [picked] to select.
typedef TableResult = ({List<Shape>? next, Set<int> picked});

// every cell is found again by its layer name: tb<id> <row> <col> <b or t>
final _cell = RegExp(r'^tb(\d+) (\d+) (\d+) ([bt])$');

class _Cell {
  _Cell(this.text, this.fill, this.ink, this.align, [this.box, this.label]);
  String text;
  int fill, ink, align; // align: 0 left, 1 centre, 2 right
  final Shape? box, label; // the old shapes, so that their effects stay
  _Cell blank() => _Cell('', fill, ink, align, box, label);
}

Future<TableResult?> tableFlow(
    BuildContext context,
    List<Shape> shapes,
    Set<int> picked,
    double pageW,
    double pageH,
    int group,
    ValueChanged<List<Shape>> preview) async {
  String? id;
  var chosen = false;
  for (var i = 0; i < shapes.length; i++) {
    final m = _cell.firstMatch(shapes[i].name);
    if (m != null && (!chosen || picked.contains(i))) {
      id = m[1];
      chosen = chosen || picked.contains(i);
    }
  }
  if (id != null && !chosen) {
    final edit = await showDialog<bool>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('Table'), children: [
        SimpleDialogOption(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Edit table')),
        SimpleDialogOption(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('New table')),
      ]),
    );
    if (edit == null || !context.mounted) return null;
    if (!edit) id = null;
  }

  final found = <(int, int, String), int>{};
  for (var i = 0; i < shapes.length; i++) {
    final m = _cell.firstMatch(shapes[i].name);
    if (m != null && m[1] == id) {
      found[(int.parse(m[2]!), int.parse(m[3]!), m[4]!)] = i;
    }
  }
  final grid = <List<_Cell>>[];
  var widths = <double>[];
  late Rect area;
  late double rowH;
  final boxes = [
    for (final e in found.entries)
      if (e.key.$3 == 'b') shapes[e.value].box
  ];
  final editing = boxes.isNotEmpty;
  if (editing) {
    area = boxes.reduce((a, b) => a.expandToInclude(b));
    final rows = found.keys.map((k) => k.$1).reduce(math.max) + 1;
    final cols = found.keys.map((k) => k.$2).reduce(math.max) + 1;
    rowH = area.height / rows;
    for (var r = 0; r < rows; r++) {
      grid.add([
        for (var c = 0; c < cols; c++)
          () {
            final b = found[(r, c, 'b')], t = found[(r, c, 't')];
            final box = b == null ? null : shapes[b];
            final label = t == null ? null : shapes[t];
            var align = 1;
            if (box != null && label != null) {
              final lean = label.box.center.dx - box.box.center.dx;
              if (lean.abs() > (box.box.width - label.box.width) / 4) {
                align = lean < 0 ? 0 : 2;
              }
            }
            return _Cell(
                label?.text ?? '',
                box?.color.toARGB32() ?? 0xFFFFFFFF,
                label?.color.toARGB32() ?? 0xFF1E1E22,
                align,
                box,
                label);
          }()
      ]);
    }
    widths = [
      for (var c = 0; c < cols; c++)
        ((found[(0, c, 'b')] == null
                    ? area.width / cols
                    : shapes[found[(0, c, 'b')]!].box.width) /
                area.width *
                cols *
                10)
            .clamp(3.0, 40.0)
    ];
  } else {
    const start = [
      ['Item', 'Price', 'Qty'],
      ['Rice', '80', '5'],
      ['Lentils', '120', '2'],
    ];
    for (var r = 0; r < start.length; r++) {
      grid.add([
        for (final t in start[r])
          _Cell(t, r == 0 ? 0xFF1F4E79 : 0xFFF5F5F5,
              r == 0 ? 0xFFFFFFFF : 0xFF1E1E22, 1)
      ]);
    }
    widths = [10, 10, 10];
    final w = pageW * 0.8;
    rowH = math.min(pageH * 0.8 / 3, w / 3 * 0.4);
    area = Rect.fromLTWH((pageW - w) / 2, (pageH - rowH * 3) / 2, w, rowH * 3);
  }

  final tag = id ?? '${DateTime.now().millisecondsSinceEpoch}';
  final g = editing ? shapes[found.values.first].group : group;
  final old = editing ? found.values.toSet() : <int>{};
  final first = old.isEmpty ? shapes.length : old.reduce(math.min);
  final places = <(int, int), List<int>>{}; // cell -> places in the new list

  List<Shape> build() {
    places.clear();
    final made = <Shape>[];
    final total = widths.reduce((a, b) => a + b);
    for (var r = 0; r < grid.length; r++) {
      var x = area.left;
      for (var c = 0; c < widths.length; c++) {
        final cell = grid[r][c];
        final w = area.width * widths[c] / total, y = area.top + r * rowH;
        final corners = [Offset(x, y), Offset(x + w, y + rowH)];
        final box = cell.box?.copy(points: corners, color: Color(cell.fill)) ??
            Shape('rect', corners, Color(cell.fill),
                stroke: const Color(0xFF8A8F98), width: 2);
        places[(r, c)] = [first + made.length];
        made.add(box.copy(name: 'tb$tag $r $c b', group: g));
        if (cell.text.isNotEmpty) {
          var s = cell.label?.copy(
                  text: cell.text,
                  points: [Offset(x, y)],
                  color: Color(cell.ink)) ??
              Shape('text', [Offset(x, y)], Color(cell.ink),
                      text: cell.text, size: rowH * 0.45, bold: r == 0)
                  .copy(font: 'HindSiliguri');
          final pad = rowH * 0.2;
          final k = math.min((w - pad * 2) / s.box.width, rowH / s.box.height);
          if (k > 0 && k < 1) s = s.copy(size: s.size * k);
          final to = [
            x + pad,
            x + (w - s.box.width) / 2,
            x + w - pad - s.box.width
          ][cell.align];
          s = s.shift(Offset(to, y + (rowH - s.box.height) / 2) - s.box.topLeft);
          places[(r, c)]!.add(first + made.length);
          made.add(s.copy(name: 'tb$tag $r $c t', group: g));
        }
        x += w;
      }
    }
    return [
      ...shapes.sublist(0, first),
      ...made,
      for (var i = first; i < shapes.length; i++)
        if (!old.contains(i)) shapes[i]
    ];
  }

  var row = 0, col = 0, scope = 0, tab = 0, turn = 0;
  const swatches = [
    0xFFFFFFFF, 0xFFF5F5F5, 0xFF1E1E22, 0xFF1F4E79, 0xFFD6E6F5, 0xFFD7263D,
    0xFFE5531A, 0xFFFFD166, 0xFF2E7D32, 0xFFDCEFD9, 0xFF6C3FD1, 0xFF00897B //
  ];
  preview(build());

  final result = await showModalBottomSheet<TableResult>(
    context: context,
    isScrollControlled: true,
    barrierColor: Colors.transparent, // the page stays bright behind
    builder: (c) => StatefulBuilder(builder: (c, set) {
      void update(VoidCallback f) {
        set(f);
        preview(build());
      }

      Iterable<_Cell> targets() sync* {
        for (var r = 0; r < grid.length; r++) {
          for (var k = 0; k < widths.length; k++) {
            if (scope == 3 ||
                (scope == 1 && r == row) ||
                (scope == 2 && k == col) ||
                (scope == 0 && r == row && k == col)) {
              yield grid[r][k];
            }
          }
        }
      }

      Widget colours(String label, void Function(_Cell, int) put, int now) =>
          SizedBox(
            height: 40,
            child: Row(children: [
              SizedBox(width: 36, child: Text(label)),
              Expanded(
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final v in swatches)
                    Padding(
                        padding: const EdgeInsets.all(3),
                        child: dot(
                            v,
                            (x) => update(() {
                                  for (final t in targets()) {
                                    put(t, v);
                                  }
                                }))),
                ]),
              ),
              IconButton(
                  icon: const Icon(Icons.palette_outlined),
                  onPressed: () => showDialog(
                      context: c,
                      barrierColor: Colors.transparent,
                      builder: (d) => Dialog(
                          alignment: Alignment.topCenter,
                          child: SingleChildScrollView(
                              padding: const EdgeInsets.all(14),
                              child: ColorPicker(
                                  Color(now),
                                  (x) => update(() {
                                        for (final t in targets()) {
                                          put(t, x.toARGB32());
                                        }
                                      })))))),
            ]),
          );

      Widget act(IconData icon, String label, VoidCallback? tap) =>
          TextButton.icon(
              onPressed: tap == null
                  ? null
                  : () => update(() {
                        tap();
                        turn++;
                      }),
              icon: Icon(icon, size: 18),
              label: Text(label));

      final cell = grid[row][col];
      final media = MediaQuery.of(c);
      final height = math.min(media.size.height * 0.4,
          media.size.height - media.viewInsets.bottom - 120);
      return Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: SizedBox(
          height: height,
          child: Column(children: [
            Row(children: [
              IconButton(
                  onPressed: () => Navigator.pop(c),
                  icon: const Icon(Icons.close)),
              Expanded(
                child: SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(value: 0, label: Text('Edit')),
                      ButtonSegment(value: 1, label: Text('Layout')),
                    ],
                    selected: {tab},
                    onSelectionChanged: (v) => set(() => tab = v.first)),
              ),
              IconButton(
                  onPressed: () => Navigator.pop(
                      c, (next: build(), picked: <int>{})),
                  icon: const Icon(Icons.check)),
            ]),
            Expanded(
              child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  children: [
                    // a small copy of the table: tap a cell to edit it
                    for (var r = 0; r < grid.length; r++)
                      Row(children: [
                        for (var k = 0; k < widths.length; k++)
                          Expanded(
                            flex: (widths[k] * 10).round(),
                            child: GestureDetector(
                              onTap: () => set(() {
                                row = r;
                                col = k;
                              }),
                              child: Container(
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                    color: Color(grid[r][k].fill),
                                    border: Border.all(
                                        width: r == row && k == col ? 3 : 0.5,
                                        color: r == row && k == col
                                            ? Colors.orange
                                            : Colors.grey)),
                                child: Text(grid[r][k].text,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: Color(grid[r][k].ink))),
                              ),
                            ),
                          ),
                      ]),
                    const SizedBox(height: 8),
                    if (tab == 0) ...[
                      TextFormField(
                          key: ValueKey('$row $col $turn'),
                          initialValue: cell.text,
                          onChanged: (v) => update(() => cell.text = v),
                          decoration: InputDecoration(
                              isDense: true,
                              filled: true,
                              labelText:
                                  'Text: row ${row + 1}, column ${col + 1}')),
                      const SizedBox(height: 8),
                      SegmentedButton<int>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 0, label: Text('Cell')),
                            ButtonSegment(value: 1, label: Text('Row')),
                            ButtonSegment(value: 2, label: Text('Column')),
                            ButtonSegment(value: 3, label: Text('All')),
                          ],
                          selected: {scope},
                          onSelectionChanged: (v) =>
                              set(() => scope = v.first)),
                      colours('Fill', (t, v) => t.fill = v, cell.fill),
                      colours('Text', (t, v) => t.ink = v, cell.ink),
                      Row(children: [
                        for (final (n, icon) in const [
                          Icons.format_align_left,
                          Icons.format_align_center,
                          Icons.format_align_right
                        ].indexed)
                          IconButton(
                              isSelected: cell.align == n,
                              onPressed: () => update(() {
                                    for (final t in targets()) {
                                      t.align = n;
                                    }
                                  }),
                              icon: Icon(icon)),
                        const Spacer(),
                        // for effects and fonts from the main toolbar
                        for (final (kind, name) in const ['boxes', 'text']
                            .indexed)
                          TextButton(
                              onPressed: () {
                                final next = build();
                                final want = targets().toSet();
                                Navigator.pop(c, (
                                  next: next,
                                  picked: {
                                    for (final e in places.entries)
                                      if (want.contains(
                                              grid[e.key.$1][e.key.$2]) &&
                                          e.value.length > kind)
                                        e.value[kind]
                                  }
                                ));
                              },
                              child: Text('Select $name')),
                      ]),
                    ] else ...[
                      Wrap(children: [
                        act(
                            Icons.add,
                            'Row',
                            grid.length >= 30
                                ? null
                                : () => grid.insert(++row,
                                    [for (final x in grid[row - 1]) x.blank()])),
                        act(Icons.remove, 'Row', grid.length <= 1 ? null : () {
                          grid.removeAt(row);
                          row = math.min(row, grid.length - 1);
                        }),
                        act(
                            Icons.add,
                            'Column',
                            widths.length >= 10
                                ? null
                                : () {
                                    for (final line in grid) {
                                      line.insert(col + 1, line[col].blank());
                                    }
                                    widths.insert(col + 1, widths[col]);
                                    col++;
                                  }),
                        act(Icons.remove, 'Column',
                            widths.length <= 1 ? null : () {
                          for (final line in grid) {
                            line.removeAt(col);
                          }
                          widths.removeAt(col);
                          col = math.min(col, widths.length - 1);
                        }),
                      ]),
                      Row(children: [
                        Text('Column ${col + 1} width'),
                        Expanded(
                            child: Slider(
                                min: 3,
                                max: 40,
                                value: widths[col],
                                onChanged: (v) =>
                                    update(() => widths[col] = v))),
                      ]),
                      Wrap(spacing: 8, children: [
                        for (final (n, name) in const [
                          'Header',
                          'Stripes',
                          'Plain'
                        ].indexed)
                          ActionChip(
                              label: Text(name),
                              onPressed: () => update(() {
                                    for (var r = 0; r < grid.length; r++) {
                                      for (final t in grid[r]) {
                                        final top = r == 0 && n != 2;
                                        t.fill = n == 2
                                            ? 0xFFFFFFFF
                                            : top
                                                ? 0xFF1F4E79
                                                : (n == 1 && r.isEven
                                                    ? 0xFFD6E6F5
                                                    : 0xFFF5F5F5);
                                        t.ink = top ? 0xFFFFFFFF : 0xFF1E1E22;
                                      }
                                    }
                                  })),
                      ]),
                    ],
                  ]),
            ),
          ]),
        ),
      );
    }),
  );
  return result;
}
