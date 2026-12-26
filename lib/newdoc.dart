// NEW DOCUMENT FILE V1
// The screen where the size and the background of a new design are chosen.
import 'package:flutter/material.dart';
import 'lang.dart';
import 'look.dart';
import 'paint.dart';
import 'templates.dart';

/// What was chosen. No fill and not clear means a plain white page.
typedef NewDoc = ({double w, double h, String name, Color? fill, bool clear});

class NewDocScreen extends StatefulWidget {
  const NewDocScreen(this.width, this.height, {super.key});
  final double width, height;

  @override
  State<NewDocScreen> createState() => _NewDocScreenState();
}

class _NewDocScreenState extends State<NewDocScreen> {
  late double w = widget.width, h = widget.height; // always in pixels
  int unit = look.unit; // only for this screen; Settings keeps its own
  int back = 0; // 0 white, 1 transparent, 2 own colour
  Color own = const Color(0xFFE5531A);
  final name = TextEditingController();
  late final wBox = TextEditingController(text: show(w));
  late final hBox = TextEditingController(text: show(h));

  static const smallest = 16.0, largest = 4096.0;

  double get per => sizeUnits[unit].$2;
  String get suffix => sizeUnits[unit].$1;

  String show(double px) => (px / per)
      .toStringAsFixed(2)
      .replaceFirst(RegExp(r'\.?0+$'), '');

  @override
  void dispose() {
    name.dispose();
    wBox.dispose();
    hBox.dispose();
    super.dispose();
  }

  void use(double width, double height) => setState(() {
        w = width;
        h = height;
        wBox.text = show(w);
        hBox.text = show(h);
      });

  void typed(String text, bool wide) {
    final v = double.tryParse(text.trim().replaceAll(',', '.'));
    if (v == null) return;
    final px = (v * per).round().clamp(smallest, largest).toDouble();
    setState(() => wide ? w = px : h = px);
  }

  Widget heading(String text) => Padding(
        padding: const EdgeInsets.only(left: 2, top: 20, bottom: 8),
        child: Text(text,
            style: const TextStyle(
                color: Colors.white54,
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2)),
      );

  Widget card(Widget child) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: look.panel,
            border: Border.all(color: Colors.white12),
            borderRadius: BorderRadius.circular(16)),
        child: child,
      );

  /// The page in its real shape, filled as it will be.
  Widget page(double width, double height) => SizedBox(
        width: width,
        height: height,
        child: back == 1
            ? CustomPaint(painter: _Squares())
            : ColoredBox(color: back == 2 ? own : Colors.white),
      );

  Widget preview() {
    final k = (260 / w) < (150 / h) ? 260 / w : 150 / h;
    return card(Column(children: [
      SizedBox(height: 160, child: Center(child: page(w * k, h * k))),
      const SizedBox(height: 8),
      Text('${show(w)} × ${show(h)} $suffix',
          style: const TextStyle(
              color: Colors.white70, fontWeight: FontWeight.bold)),
    ]));
  }

  Widget preset(String label, double width, double height) {
    final chosen = w == width && h == height;
    final k = 32 / (width > height ? width : height);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => use(width, height),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
              color: look.panel,
              border: Border.all(
                  color: chosen ? look.accent : Colors.white12,
                  width: chosen ? 2 : 1),
              borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            SizedBox(
              width: 34,
              height: 34,
              child: Center(
                  child: Container(
                      width: width * k,
                      height: height * k,
                      color: Colors.white)),
            ),
            const SizedBox(width: 10),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text('${show(width)} × ${show(height)} $suffix',
                  style:
                      const TextStyle(fontSize: 11, color: Colors.white54)),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget box(String label, TextEditingController by, bool wide) => Expanded(
        child: TextField(
          controller: by,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
              labelText: label,
              suffixText: suffix,
              filled: true,
              border: const OutlineInputBorder()),
          onChanged: (v) => typed(v, wide),
          // a number that was too small or too big shows its real value
          onTapOutside: (_) {
            FocusManager.instance.primaryFocus?.unfocus();
            use(w, h);
          },
          onSubmitted: (_) => use(w, h),
        ),
      );

  Future<void> pickColour() async {
    setState(() => back = 2);
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        content: SizedBox(
          width: 300,
          child: StatefulBuilder(
              builder: (c, setBox) => ColorPicker(own, (v) {
                    setState(() => own = v.withValues(alpha: 1));
                    setBox(() {});
                  })),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('OK')),
        ],
      ),
    );
  }

  Widget choice(int value, String label, Widget inside, VoidCallback onTap) =>
      Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Column(children: [
            Container(
              width: 58,
              height: 58,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                  border: Border.all(
                      color: back == value ? look.accent : Colors.white24,
                      width: back == value ? 3 : 1),
                  borderRadius: BorderRadius.circular(12)),
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(8), child: inside),
            ),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 12)),
          ]),
        ),
      );

  void create() => Navigator.pop<NewDoc>(context, (
        w: w,
        h: h,
        name: name.text.trim(),
        fill: back == 2 ? own : null,
        clear: back == 1,
      ));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('New document'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: [
          preview(),
          heading(both('DOCUMENT NAME', 'ডিজাইনের নাম')),
          TextField(
            controller: name,
            decoration: const InputDecoration(
                hintText: 'Untitled', border: OutlineInputBorder()),
          ),
          heading(both('PRESETS', 'তৈরি মাপ')),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final s in const [
                ('Square', 1080.0, 1080.0),
                ('Landscape', 1920.0, 1080.0),
                ...readySizes,
              ])
                preset(tr(inEnglish(s.$1)), s.$2, s.$3),
            ]),
          ),
          heading(both('SIZE', 'মাপ')),
          card(Column(children: [
            const SizedBox(height: 4),
            Row(children: [
              box(both('Width', 'প্রস্থ'), wBox, true),
              IconButton(
                  icon: const Icon(Icons.swap_horiz),
                  onPressed: () => use(h, w)),
              box(both('Height', 'উচ্চতা'), hBox, false),
            ]),
            const SizedBox(height: 14),
            InputDecorator(
              decoration: InputDecoration(
                  labelText: both('Units', 'একক'),
                  border: const OutlineInputBorder()),
              child: DropdownButton<int>(
                value: unit,
                isExpanded: true,
                isDense: true,
                underline: const SizedBox(),
                items: [
                  for (final (i, long) in const [
                    'Pixels (px)',
                    'Millimetres (mm)',
                    'Centimetres (cm)',
                    'Inches (in)',
                    'Points (pt)'
                  ].indexed)
                    DropdownMenuItem(value: i, child: Text(long)),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  unit = v;
                  use(w, h);
                },
              ),
            ),
          ])),
          heading(both('BACKGROUND', 'পেছনের রং')),
          card(Row(children: [
            choice(0, both('White', 'সাদা'), const ColoredBox(color: Colors.white),
                () => setState(() => back = 0)),
            choice(
                1,
                both('Transparent', 'স্বচ্ছ'),
                CustomPaint(painter: _Squares()),
                () => setState(() => back = 1)),
            choice(
                2,
                both('Custom', 'নিজের রং'),
                ColoredBox(
                    color: own,
                    child: const Icon(Icons.edit, color: Colors.white)),
                pickColour),
          ])),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: look.accent,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 16)),
            onPressed: create,
            child: Text(both('Create document', 'ডিজাইন তৈরি করুন')),
          ),
        ),
      ),
    );
  }
}

/// Grey and white squares, for a see-through page.
class _Squares extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const cell = 8.0;
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final grey = Paint()..color = const Color(0xFFD0D0D4);
    for (var x = 0; x * cell < size.width; x++) {
      for (var y = x % 2; y * cell < size.height; y += 2) {
        canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), grey);
      }
    }
  }

  @override
  bool shouldRepaint(_Squares old) => false;
}
