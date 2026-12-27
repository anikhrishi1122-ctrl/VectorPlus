// TABLE FILE V1: a table made of ordinary boxes and texts.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'editor.dart';
import 'lang.dart';

/// What the editor has to do: [next] new shapes (or null), [picked] to select.
typedef TableResult = ({List<Shape>? next, Set<int> picked});

// every cell is found again by its layer name: tb<id> <row> <col> <b or t>
final _cell = RegExp(r'^tb(\d+) (\d+) (\d+) ([bt])$');

Future<TableResult?> tableFlow(BuildContext context, List<Shape> shapes,
    Set<int> picked, double pageW, double pageH, int group) async {
  String? id;
  for (var i = 0; i < shapes.length; i++) {
    final m = _cell.firstMatch(shapes[i].name);
    if (m != null && (id == null || picked.contains(i))) id = m[1];
  }
  var action = 0;
  if (id != null) {
    final chosen = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(title: const Text('Table'), children: [
        for (final (n, label) in [
          both('New table', 'নতুন টেবিল'),
          both('Edit table', 'টেবিল সম্পাদনা'),
          both('Select row boxes', 'সারির ঘর select'),
          both('Select row text', 'সারির লেখা select'),
          both('Select column boxes', 'কলামের ঘর select'),
          both('Select column text', 'কলামের লেখা select'),
        ].indexed)
          SimpleDialogOption(
              onPressed: () => Navigator.pop(c, n), child: Text(label)),
      ]),
    );
    if (chosen == null || !context.mounted) return null;
    action = chosen;
  }

  // the cells of this table: (row, col, b or t) -> place in the list
  final found = <(int, int, String), int>{};
  for (var i = 0; i < shapes.length; i++) {
    final m = _cell.firstMatch(shapes[i].name);
    if (m != null && m[1] == id) {
      found[(int.parse(m[2]!), int.parse(m[3]!), m[4]!)] = i;
    }
  }

  if (action >= 2) {
    final row = action < 4;
    var typed = '1';
    final number = await showDialog<int>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(row
            ? both('Row number', 'কত নম্বর সারি')
            : both('Column number', 'কত নম্বর কলাম')),
        content: TextFormField(
            initialValue: typed,
            keyboardType: TextInputType.number,
            onChanged: (v) => typed = v),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(c, int.tryParse(typed)),
              child: const Text('OK')),
        ],
      ),
    );
    if (number == null) return null;
    final kind = action.isEven ? 'b' : 't';
    return (
      next: null,
      picked: {
        for (final e in found.entries)
          if (e.key.$3 == kind && (row ? e.key.$1 : e.key.$2) == number - 1)
            e.value
      }
    );
  }

  final editing = action == 1;
  var data = 'নাম | দাম | পরিমাণ\nচাল | ৮০ | ৫\nডাল | ১২০ | ২';
  var widths = '';
  var area = Rect.zero;
  var oldRows = 0;
  if (editing) {
    final rows = found.keys.map((k) => k.$1).reduce(math.max) + 1;
    final cols = found.keys.map((k) => k.$2).reduce(math.max) + 1;
    oldRows = rows;
    data = [
      for (var r = 0; r < rows; r++)
        [
          for (var c = 0; c < cols; c++)
            found[(r, c, 't')] == null ? '' : shapes[found[(r, c, 't')]!].text
        ].join(' | ')
    ].join('\n');
    final boxes = [
      for (final e in found.entries)
        if (e.key.$3 == 'b') shapes[e.value].box
    ];
    if (boxes.isEmpty) return null;
    area = boxes.reduce((a, b) => a.expandToInclude(b));
    widths = [
      for (var c = 0; c < cols; c++)
        found[(0, c, 'b')] == null
            ? 10
            : (shapes[found[(0, c, 'b')]!].box.width / area.width * cols * 10)
                .round()
    ].join(', ');
  }

  // -1 keeps what the cells already have
  var style = editing ? -1 : 0, align = editing ? -1 : 1;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      Widget chips(List<String> names, int now, ValueChanged<int> pick) =>
          Wrap(spacing: 6, children: [
            if (editing)
              ChoiceChip(
                  label: Text(both('Keep', 'আগের মতো')),
                  selected: now == -1,
                  onSelected: (_) => set(() => pick(-1))),
            for (var i = 0; i < names.length; i++)
              ChoiceChip(
                  label: Text(names[i]),
                  selected: now == i,
                  onSelected: (_) => set(() => pick(i))),
          ]);
      return AlertDialog(
        title: const Text('Table'),
        content: SizedBox(
          width: 400,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                  initialValue: data,
                  minLines: 4,
                  maxLines: 8,
                  onChanged: (v) => data = v,
                  decoration: InputDecoration(
                      labelText: both('One row per line, cells with |',
                          'এক লাইনে এক সারি, ঘর আলাদা করুন | দিয়ে'))),
              TextFormField(
                  initialValue: widths,
                  onChanged: (v) => widths = v,
                  decoration: InputDecoration(
                      labelText: both('Column widths, e.g. 20, 10, 10',
                          'কলামের চওড়া, যেমন 20, 10, 10'))),
              const SizedBox(height: 10),
              chips([
                both('Header', 'হেডার রঙিন'),
                both('Stripes', 'ডোরা'),
                both('Lines', 'শুধু দাগ')
              ], style, (i) => style = i),
              chips([
                both('Left', 'বামে'),
                both('Centre', 'মাঝে'),
                both('Right', 'ডানে')
              ], align, (i) => align = i),
            ]),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(both('Cancel', 'বাতিল'))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('OK')),
        ],
      );
    }),
  );
  if (ok != true) return null;

  final grid = [
    for (final line in data.split('\n'))
      if (line.trim().isNotEmpty)
        [for (final t in line.split('|')) t.trim()]
  ].take(30).toList();
  if (grid.isEmpty) return null;
  final cols = math.min(10, grid.map((r) => r.length).reduce(math.max));
  final typed = widths.split(',');
  final share = [
    for (var c = 0; c < cols; c++)
      math.max(1.0,
          c < typed.length ? double.tryParse(typed[c].trim()) ?? 10.0 : 10.0)
  ];
  final total = share.reduce((a, b) => a + b);

  if (!editing) {
    final w = pageW * 0.8;
    final h = math.min(pageH * 0.8 / grid.length, w / cols * 0.4);
    area = Rect.fromLTWH((pageW - w) / 2, (pageH - h * grid.length) / 2, w,
        h * grid.length);
  }
  final rowH = editing ? area.height / oldRows : area.height / grid.length;
  final tag = editing ? id! : '${DateTime.now().millisecondsSinceEpoch}';
  final g = editing ? shapes[found.values.first].group : group;

  final made = <Shape>[];
  final texts = <Shape>[];
  for (var r = 0; r < grid.length; r++) {
    var x = area.left;
    for (var c = 0; c < cols; c++) {
      final w = area.width * share[c] / total;
      final y = area.top + r * rowH;
      // a new row or column takes the look of the last one before it
      Shape? like(String kind) {
        final i = found[(r, c, kind)] ??
            found[(math.max(0, r - 1), c, kind)] ??
            found[(r, math.max(0, c - 1), kind)];
        return editing && i != null ? shapes[i] : null;
      }

      final fill = style == 2
          ? 0xFFFFFFFF
          : r == 0
              ? 0xFF1F4E79
              : (style == 1 && r.isEven ? 0xFFD6E6F5 : 0xFFF5F5F5);
      final ink = r == 0 && style != 2 ? 0xFFFFFFFF : 0xFF1E1E22;
      final oldBox = like('b'), oldText = like('t');
      final corners = [Offset(x, y), Offset(x + w, y + rowH)];
      var box = oldBox?.copy(points: corners) ??
          Shape('rect', corners, Color(fill),
              stroke: const Color(0xFF8A8F98), width: 2);
      if (oldBox != null && style >= 0) {
        box = box.copy(color: Color(fill));
      }
      made.add(box.copy(name: 'tb$tag $r $c b', group: g));

      final words = c < grid[r].length ? grid[r][c] : '';
      if (words.isNotEmpty) {
        var side = align;
        if (side < 0) {
          side = 1;
          final t = found[(r, c, 't')], b = found[(r, c, 'b')];
          if (t != null && b != null) {
            final lean = shapes[t].box.center.dx - shapes[b].box.center.dx;
            final slack = shapes[b].box.width - shapes[t].box.width;
            if (lean.abs() > slack / 4) side = lean < 0 ? 0 : 2;
          }
        }
        var s = oldText?.copy(text: words, points: [Offset(x, y)]) ??
            Shape('text', [Offset(x, y)], Color(ink),
                text: words, size: rowH * 0.45, bold: r == 0);
        if (oldText == null) s = s.copy(font: 'HindSiliguri');
        if (oldText != null && style >= 0) s = s.copy(color: Color(ink));
        final pad = rowH * 0.2;
        final k = math.min((w - pad * 2) / s.box.width, rowH / s.box.height);
        if (k < 1 && k > 0) s = s.copy(size: s.size * k);
        final to = [
          x + pad,
          x + (w - s.box.width) / 2,
          x + w - pad - s.box.width
        ][side];
        s = s.shift(Offset(to, y + (rowH - s.box.height) / 2) - s.box.topLeft);
        texts.add(s.copy(name: 'tb$tag $r $c t', group: g));
      }
      x += w;
    }
  }

  // the new table takes the old one's place among the layers
  final old = editing ? found.values.toSet() : <int>{};
  final first = old.isEmpty ? shapes.length : old.reduce(math.min);
  final next = [
    ...shapes.sublist(0, first),
    ...made,
    ...texts,
    for (var i = first; i < shapes.length; i++)
      if (!old.contains(i)) shapes[i]
  ];
  return (
    next: next,
    picked: {for (var i = 0; i < made.length + texts.length; i++) first + i}
  );
}
