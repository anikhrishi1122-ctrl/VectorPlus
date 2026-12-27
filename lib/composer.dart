// COMPOSER FILE V1: a full screen for typing, with lists, symbols and case.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'lang.dart';
import 'look.dart';

const _bn = '০১২৩৪৫৬৭৮৯';
final _mark = RegExp(r'^(• |➤ |✓ |☐ |☑ |[0-9০-৯]+[.)] )');

String _number(int n) => look.bangla
    ? '$n'.split('').map((d) => _bn[int.parse(d)]).join()
    : '$n';

/// Enter in a list starts the next item; Enter on an empty item ends it.
class _ListEnter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue was, TextEditingValue now) {
    final at = now.selection.baseOffset;
    if (now.text.length != was.text.length + 1 ||
        at < 1 ||
        now.text[at - 1] != '\n') {
      return now;
    }
    final start = at < 2 ? 0 : now.text.lastIndexOf('\n', at - 2) + 1;
    final line = now.text.substring(start, at - 1);
    final mark = _mark.firstMatch(line)?[0];
    if (mark == null) return now;
    if (line == mark) {
      return TextEditingValue(
          text: now.text.replaceRange(start, at, ''),
          selection: TextSelection.collapsed(offset: start));
    }
    var next = mark == '☑ ' ? '☐ ' : mark;
    final digits = RegExp('^[0-9০-৯]+').firstMatch(mark)?[0];
    if (digits != null) {
      final n = int.parse(digits.replaceAllMapped(
          RegExp('[০-৯]'), (m) => '${_bn.indexOf(m[0]!)}'));
      next = '${_number(n + 1)}${mark.substring(digits.length)}';
    }
    return TextEditingValue(
        text: now.text.replaceRange(at, at, next),
        selection: TextSelection.collapsed(offset: at + next.length));
  }
}

/// The typed text, or null when cancelled.
Future<String?> composeText(BuildContext context, String old) =>
    Navigator.push<String>(context,
        MaterialPageRoute(builder: (_) => _Composer(old), fullscreenDialog: true));

class _Composer extends StatefulWidget {
  const _Composer(this.old);
  final String old;
  @override
  State<_Composer> createState() => _ComposerState();
}

class _ComposerState extends State<_Composer> {
  late final box = TextEditingController(text: widget.old);

  @override
  void dispose() {
    box.dispose();
    super.dispose();
  }

  /// Changes every line that the cursor or the selection touches.
  void lines(List<String> Function(List<String>) change) {
    final t = box.text, s = box.selection;
    final a = s.isValid ? s.start : t.length, b = s.isValid ? s.end : t.length;
    final from = a == 0 ? 0 : t.lastIndexOf('\n', a - 1) + 1;
    var to = t.indexOf('\n', b);
    if (to < 0) to = t.length;
    final made = change(t.substring(from, to).split('\n')).join('\n');
    box.value = TextEditingValue(
        text: t.replaceRange(from, to, made),
        selection: TextSelection.collapsed(offset: from + made.length));
  }

  /// Puts [mark] before the lines, or takes it away if all have it.
  void list(String mark) => lines((all) {
        final off = all.every((l) => l.startsWith(mark));
        return [
          for (final l in all) '${off ? '' : mark}${l.replaceFirst(_mark, '')}'
        ];
      });

  void numbers() => lines((all) {
        final digit = RegExp(r'^[0-9০-৯]+[.)] ');
        final off = all.every((l) => digit.hasMatch(l));
        return [
          for (final (i, l) in all.indexed)
            '${off ? '' : '${_number(i + 1)}. '}${l.replaceFirst(_mark, '')}'
        ];
      });

  void tick() => lines((all) => [
        for (final l in all)
          l.startsWith('☑ ')
              ? '☐ ${l.substring(2)}'
              : '☑ ${l.replaceFirst(_mark, '')}'
      ]);

  /// The selection, or everything, goes through [change].
  void recase(String Function(String) change) {
    final s = box.selection;
    final some = s.isValid && !s.isCollapsed;
    final a = some ? s.start : 0, b = some ? s.end : box.text.length;
    final made = change(box.text.substring(a, b));
    box.value = TextEditingValue(
        text: box.text.replaceRange(a, b, made),
        selection: TextSelection.collapsed(offset: a + made.length));
  }

  void insert(String sign) {
    final s = box.selection;
    final a = s.isValid ? s.start : box.text.length;
    final b = s.isValid ? s.end : box.text.length;
    box.value = TextEditingValue(
        text: box.text.replaceRange(a, b, sign),
        selection: TextSelection.collapsed(offset: a + sign.length));
  }

  @override
  Widget build(BuildContext context) {
    Widget key(String face, String tip, VoidCallback tap) => Tooltip(
        message: tip,
        child: TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
            onPressed: tap,
            child: Text(face, style: const TextStyle(fontSize: 18))));
    Widget strip(List<Widget> keys) => SingleChildScrollView(
        scrollDirection: Axis.horizontal, child: Row(children: keys));
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context)),
        title: Text(both('Write text', 'লেখা লিখুন')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, box.text),
              child: Text(tr('OK'))),
        ],
      ),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: TextField(
                controller: box,
                autofocus: true,
                expands: true,
                maxLines: null,
                textAlignVertical: TextAlignVertical.top,
                keyboardType: TextInputType.multiline,
                inputFormatters: [_ListEnter()],
                style: const TextStyle(fontSize: 18),
                decoration: const InputDecoration(
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.all(16))),
          ),
          strip([
            key('•', 'Bullet', () => list('• ')),
            key('➤', 'Arrow list', () => list('➤ ')),
            key('✓', 'Tick list', () => list('✓ ')),
            key(look.bangla ? '১.' : '1.', 'Numbers', numbers),
            key('☐', 'Checkbox', () => list('☐ ')),
            key('☑', 'Check / uncheck', tick),
            key('AB', 'UPPERCASE', () => recase((t) => t.toUpperCase())),
            key('ab', 'lowercase', () => recase((t) => t.toLowerCase())),
            key(
                'Ab',
                'Title Case',
                () => recase((t) => t.toLowerCase().replaceAllMapped(
                    RegExp(r'(^|\s)([a-z])'),
                    (m) => '${m[1]}${m[2]!.toUpperCase()}'))),
          ]),
          strip([
            for (final s in const [
              '৳', '৷', '©', '®', '™', '★', '☆', '●', '■', '◆', '→', '←', //
              '☎', '✉', '✔', '✘', '❤', '°', '×', '÷', '–', '“', '”'
            ])
              key(s, s, () => insert(s)),
          ]),
        ]),
      ),
    );
  }
}
