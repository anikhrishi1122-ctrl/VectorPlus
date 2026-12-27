// TABLE FILE V3: a table made of ordinary boxes and texts.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'editor.dart';
import 'paint.dart';
import 'tabletemplates.dart';

/// What the editor has to do: [next] new shapes (or null), [picked] to select.
typedef TableResult = ({List<Shape>? next, Set<int> picked});

// every cell is found again by its layer name: tb<id> <row> <col> <b or t>
final _cell = RegExp(r'^tb(\d+) (\d+) (\d+) ([bt])$');

class _Cell {
  _Cell(this.text, this.fill, this.ink, this.align, [this.box, this.label]);
  String text;
  int fill, ink, align; // align: 0 left, 1 centre, 2 right
  final Shape? box, label; // the old shapes, so that their effects stay
  late bool bold = label?.bold ?? false;
  _Cell blank() => _Cell('', fill, ink, align, box, label)..bold = bold;
}

Future<TableResult?> tableFlow(
    BuildContext context,
    List<Shape> shapes,
    Set<int> picked,
    double pageW,
    double pageH,
    int group,
    ValueChanged<List<Shape>> preview,
    Future<TableStart?> Function() pick) async {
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
    final start = await pick();
    if (start == null || !context.mounted) return null;
    final lines = start.rows.length;
    for (var r = 0; r < lines; r++) {
      final head = r < start.head;
      final sum = start.total && r == lines - 1;
      grid.add([
        for (final (k, t) in start.rows[r].indexed)
          _Cell(
              t,
              head
                  ? 0xFF1F4E79
                  : sum
                      ? 0xFFFFD166
                      : (start.stripes && r.isEven ? 0xFFD6E6F5 : 0xFFF5F5F5),
              head
                  ? 0xFFFFFFFF
                  : (start.red.contains(k) ? 0xFFD7263D : 0xFF1E1E22),
              1)
            ..bold = head || sum
      ]);
    }
    widths = [
      for (var k = 0; k < start.rows.first.length; k++)
        start.equal
            ? 10.0
            : (start.rows.map((l) => l[k].length).reduce(math.max) + 3.0)
                .clamp(3.0, 40.0)
    ];
    final w = pageW * 0.9;
    rowH = math.min(pageH * 0.8 / lines, w / widths.length * 0.4);
    area = Rect.fromLTWH(
        (pageW - w) / 2, (pageH - rowH * lines) / 2, w, rowH * lines);
  }

  // one text size for the whole table; a long word alone is made smaller
  var zoom = 1.0;
  for (final line in grid) {
    for (final c in line) {
      final label = c.label;
      if (label != null) zoom = math.max(zoom, label.size / (rowH * 0.45));
    }
  }
  zoom = zoom.clamp(0.5, 1.8);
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
          var s = (cell.label ??
                  Shape('text', [Offset(x, y)], Color(cell.ink))
                      .copy(font: 'HindSiliguri'))
              .copy(
                  text: cell.text,
                  points: [Offset(x, y)],
                  color: Color(cell.ink),
                  bold: cell.bold,
                  size: rowH * 0.45 * zoom);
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
  bool wanted(int r, int k) =>
      scope == 3 ||
      (scope == 1 && r == row) ||
      (scope == 2 && k == col) ||
      (r == row && k == col);
  // the preview also frames what is selected; the frame is never saved
  void show() {
    final list = build();
    final total = widths.reduce((a, b) => a + b);
    double left(int k) =>
        area.left +
        area.width * widths.take(k).fold(0.0, (a, b) => a + b) / total;
    final r0 = scope == 2 || scope == 3 ? 0 : row;
    final r1 = scope == 2 || scope == 3 ? grid.length : row + 1;
    final c0 = scope == 1 || scope == 3 ? 0 : col;
    final c1 = scope == 1 || scope == 3 ? widths.length : col + 1;
    preview([
      ...list,
      Shape(
          'rect',
          [
            Offset(left(c0), area.top + r0 * rowH),
            Offset(left(c1), area.top + r1 * rowH)
          ],
          const Color(0x00000000),
          stroke: const Color(0xFFFF7A3D),
          width: math.max(4, rowH * 0.06))
    ]);
  }

  // Bangla digits count as numbers too
  double? number(String s) => double.tryParse(s
      .replaceAllMapped(RegExp('[০-৯]'),
          (m) => '${m[0]!.codeUnitAt(0) - '০'.codeUnitAt(0)}')
      .replaceAll(',', ''));

  /// Rows below the header change places; the colours of the rows stay put.
  void sort(bool up) {
    final body = [
      for (final line in grid.skip(1))
        [for (final c in line) (c.text, c.bold, c.align)]
    ];
    body.sort((a, b) {
      final x = a[col].$1, y = b[col].$1;
      final n = number(x), m = number(y);
      final order = n != null && m != null ? n.compareTo(m) : x.compareTo(y);
      return up ? order : -order;
    });
    for (var r = 1; r < grid.length; r++) {
      for (var k = 0; k < widths.length; k++) {
        final v = body[r - 1][k];
        grid[r][k]
          ..text = v.$1
          ..bold = v.$2
          ..align = v.$3;
      }
    }
  }

  show();

  return showModalBottomSheet<TableResult>(
    context: context,
    isScrollControlled: true,
    barrierColor: Colors.transparent, // the page stays bright behind
    builder: (c) => StatefulBuilder(builder: (c, set) {
      void update(VoidCallback f) {
        set(f);
        show();
      }

      void change(VoidCallback f) => update(() {
            f();
            turn++; // the text box reads its cell again
          });

      Iterable<_Cell> targets() sync* {
        for (var r = 0; r < grid.length; r++) {
          for (var k = 0; k < widths.length; k++) {
            if (wanted(r, k)) yield grid[r][k];
          }
        }
      }

      void step(int by) => change(() {
            final at = (row * widths.length + col + by) %
                (grid.length * widths.length);
            row = at ~/ widths.length;
            col = at % widths.length;
          });

      Widget colours(String label, void Function(_Cell, int) put, int now) {
        void paint(int v) => update(() {
              for (final t in targets()) {
                put(t, v);
              }
            });
        return SizedBox(
          height: 40,
          child: Row(children: [
            SizedBox(width: 36, child: Text(label)),
            Expanded(
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final v in swatches)
                  Padding(
                      padding: const EdgeInsets.all(3),
                      child: dot(v, (_) => paint(v))),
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
                            child: ColorPicker(Color(now),
                                (x) => paint(x.toARGB32())))))),
          ]),
        );
      }

      Widget tile(IconData icon, String label, VoidCallback? tap) => Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: tap == null ? null : () => change(tap),
              child: Opacity(
                opacity: tap == null ? 0.35 : 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(children: [
                    Icon(icon, size: 22),
                    const SizedBox(height: 4),
                    Text(label,
                        maxLines: 1, style: const TextStyle(fontSize: 11)),
                  ]),
                ),
              ),
            ),
          );

      Widget card(String title, List<Widget> children) => Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(14)),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(fontSize: 12, color: Colors.white60)),
              ...children,
            ]),
          );

      Widget slide(String label, double value, double min, double max,
              ValueChanged<double> to) =>
          Row(children: [
            SizedBox(width: 72, child: Text(label)),
            Expanded(
                child: Slider(
                    min: min,
                    max: max,
                    value: value,
                    onChanged: (v) => update(() => to(v)))),
          ]);

      void swapRows(int to) {
        final line = grid.removeAt(row);
        grid.insert(to, line);
        row = to;
      }

      void swapColumns(int to) {
        for (final line in grid) {
          line.insert(to, line.removeAt(col));
        }
        widths.insert(to, widths.removeAt(col));
        col = to;
      }

      Future<void> paste() async {
        var text = '';
        final ok = await showDialog<bool>(
          context: c,
          builder: (d) => AlertDialog(
            title: const Text('Paste data'),
            content: TextField(
                autofocus: true,
                minLines: 4,
                maxLines: 8,
                onChanged: (v) => text = v,
                decoration: const InputDecoration(
                    hintText: 'One row per line.\nCells: Tab, | or comma')),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(d, false),
                  child: const Text('Cancel')),
              FilledButton(
                  onPressed: () => Navigator.pop(d, true),
                  child: const Text('Fill')),
            ],
          ),
        );
        if (ok != true || text.trim().isEmpty || !c.mounted) return;
        final mark = text.contains('\t') ? '\t' : (text.contains('|') ? '|' : ',');
        final lines = [
          for (final l in text.split('\n'))
            if (l.trim().isNotEmpty) l.split(mark)
        ];
        // filled from the selected cell on; the table grows as needed
        change(() {
          final rows = math.min(30, row + lines.length);
          final cols = math.min(
              10, col + lines.map((l) => l.length).reduce(math.max));
          while (widths.length < cols) {
            for (final line in grid) {
              line.add(line.last.blank());
            }
            widths.add(widths.last);
          }
          while (grid.length < rows) {
            grid.add([for (final x in grid.last) x.blank()]);
          }
          for (var r = row; r < rows; r++) {
            for (var k = col; k < cols; k++) {
              final from = lines[r - row];
              if (k - col < from.length) grid[r][k].text = from[k - col].trim();
            }
          }
        });
      }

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
                      ButtonSegment(value: 0, label: Text('Cell')),
                      ButtonSegment(value: 1, label: Text('Layout')),
                      ButtonSegment(value: 2, label: Text('Data')),
                    ],
                    selected: {tab},
                    onSelectionChanged: (v) => set(() => tab = v.first)),
              ),
              IconButton(
                  onPressed: () =>
                      Navigator.pop(c, (next: build(), picked: <int>{})),
                  icon: const Icon(Icons.check)),
            ]),
            // which cell is being edited
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                  onPressed: () => step(-widths.length),
                  icon: const Icon(Icons.keyboard_arrow_up)),
              IconButton(
                  onPressed: () => step(-1),
                  icon: const Icon(Icons.chevron_left)),
              Text('Row ${row + 1} · Column ${col + 1}'),
              IconButton(
                  onPressed: () => step(1),
                  icon: const Icon(Icons.chevron_right)),
              IconButton(
                  onPressed: () => step(widths.length),
                  icon: const Icon(Icons.keyboard_arrow_down)),
            ]),
            Expanded(
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  children: [
                    if (tab == 0) ...[
                      TextFormField(
                          key: ValueKey('$row $col $turn'),
                          initialValue: cell.text,
                          textInputAction: TextInputAction.next,
                          onChanged: (v) => update(() => cell.text = v),
                          onFieldSubmitted: (_) => step(1),
                          decoration: const InputDecoration(
                              isDense: true,
                              filled: true,
                              hintText: 'Cell text')),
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
                              update(() => scope = v.first)),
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
                        IconButton(
                            isSelected: cell.bold,
                            onPressed: () {
                              final on = !cell.bold;
                              update(() {
                                for (final t in targets()) {
                                  t.bold = on;
                                }
                              });
                            },
                            icon: const Icon(Icons.format_bold)),
                        const Spacer(),
                        // for effects and fonts from the main toolbar
                        PopupMenuButton<int>(
                          icon: const Icon(Icons.auto_awesome_outlined),
                          onSelected: (kind) {
                            final next = build();
                            Navigator.pop(c, (
                              next: next,
                              picked: {
                                for (final e in places.entries)
                                  if (wanted(e.key.$1, e.key.$2) &&
                                      e.value.length > kind)
                                    e.value[kind]
                              }
                            ));
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                                value: 0, child: Text('Effects for boxes')),
                            PopupMenuItem(
                                value: 1, child: Text('Effects for text')),
                          ],
                        ),
                      ]),
                    ] else if (tab == 1) ...[
                      card('Row', [
                        Row(children: [
                          tile(
                              Icons.add,
                              'Insert',
                              grid.length >= 30
                                  ? null
                                  : () => grid.insert(++row, [
                                        for (final x in grid[row - 1])
                                          x.blank()
                                      ])),
                          tile(Icons.delete_outline, 'Delete',
                              grid.length <= 1 ? null : () {
                            grid.removeAt(row);
                            row = math.min(row, grid.length - 1);
                          }),
                          tile(Icons.arrow_upward, 'Move up',
                              row == 0 ? null : () => swapRows(row - 1)),
                          tile(
                              Icons.arrow_downward,
                              'Move down',
                              row >= grid.length - 1
                                  ? null
                                  : () => swapRows(row + 1)),
                        ]),
                      ]),
                      card('Column', [
                        Row(children: [
                          tile(
                              Icons.add,
                              'Insert',
                              widths.length >= 10
                                  ? null
                                  : () {
                                      for (final line in grid) {
                                        line.insert(
                                            col + 1, line[col].blank());
                                      }
                                      widths.insert(col + 1, widths[col]);
                                      col++;
                                    }),
                          tile(Icons.delete_outline, 'Delete',
                              widths.length <= 1 ? null : () {
                            for (final line in grid) {
                              line.removeAt(col);
                            }
                            widths.removeAt(col);
                            col = math.min(col, widths.length - 1);
                          }),
                          tile(Icons.arrow_back, 'Move left',
                              col == 0 ? null : () => swapColumns(col - 1)),
                          tile(
                              Icons.arrow_forward,
                              'Move right',
                              col >= widths.length - 1
                                  ? null
                                  : () => swapColumns(col + 1)),
                        ]),
                        slide('Width', widths[col], 3, 40,
                            (v) => widths[col] = v),
                      ]),
                      card('Table', [
                        slide('Text size', zoom, 0.5, 1.8, (v) => zoom = v),
                        Row(children: [
                          for (final (n, name) in const [
                            'Header',
                            'Stripes',
                            'Plain'
                          ].indexed)
                            tile(
                                const [
                                  Icons.table_rows,
                                  Icons.density_medium,
                                  Icons.grid_on
                                ][n],
                                name, () {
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
                            }),
                        ]),
                      ]),
                    ] else ...[
                      card('Sort by column ${col + 1} (header stays)', [
                        Row(children: [
                          tile(Icons.arrow_downward, 'A to Z',
                              () => sort(true)),
                          tile(Icons.arrow_upward, 'Z to A',
                              () => sort(false)),
                        ]),
                      ]),
                      card('Tools', [
                        Row(children: [
                          tile(Icons.format_list_numbered, 'Serial no.', () {
                            for (var r = 1; r < grid.length; r++) {
                              grid[r][col].text = '$r';
                            }
                          }),
                          tile(Icons.fit_screen, 'Auto fit', () {
                            for (var k = 0; k < widths.length; k++) {
                              final longest = grid
                                  .map((l) => l[k].text.length)
                                  .reduce(math.max);
                              widths[k] = (longest + 3.0).clamp(3.0, 40.0);
                            }
                          }),
                          tile(Icons.backspace_outlined, 'Clear', () {
                            for (final t in targets()) {
                              t.text = '';
                            }
                          }),
                          Expanded(
                              child: TextButton(
                                  onPressed: paste,
                                  child: const Text('Paste data'))),
                        ]),
                      ]),
                    ],
                  ]),
            ),
          ]),
        ),
      );
    }),
  );
}
