// COMPOSER FILE V2: a sheet from the bottom for typing, with lists and case.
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

/// The typed text, or null when cancelled. The page stays in sight behind.
Future<String?> composeText(BuildContext context, String old) =>
    showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        // a stray tap or pull must not lose what was typed
        isDismissible: false,
        enableDrag: false,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        barrierColor: Colors.black38,
        builder: (_) => _Composer(old));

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

  bool full = false; // pulled up to 80% of the screen

  String titled(String t) => t.toLowerCase().replaceAllMapped(
      RegExp(r'(^|\s)([a-z])'), (m) => '${m[1]}${m[2]!.toUpperCase()}');

  Widget menu(String face, Map<String, VoidCallback> items) =>
      PopupMenuButton<VoidCallback>(
        onSelected: (run) => run(),
        itemBuilder: (_) => [
          for (final e in items.entries)
            PopupMenuItem(value: e.value, child: Text(e.key))
        ],
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
              color: Colors.white10, borderRadius: BorderRadius.circular(14)),
          child: Text('$face ▾',
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final room = media.size.height - media.viewInsets.bottom - media.padding.top;
    final most = full
        ? (media.size.height * 0.8).clamp(0.0, room)
        : room * 0.9;
    final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14));
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Container(
        height: full ? most : null,
        constraints: BoxConstraints(maxHeight: most),
        decoration: BoxDecoration(
            color: look.accent, // shows as the line along the top
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(26))),
        padding: const EdgeInsets.only(top: 3),
        child: Material(
          color: look.panel,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragEnd: (d) =>
                    setState(() => full = (d.primaryVelocity ?? 0) < 0),
                child: SizedBox(
                    height: 24,
                    width: double.infinity,
                    child: Center(
                        child: Container(
                            width: 36, height: 4, color: Colors.white24))),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Row(children: [
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: look.accent,
                        borderRadius: BorderRadius.circular(11)),
                    child: const Text('V',
                        style: TextStyle(
                            color: Colors.black,
                            fontSize: 19,
                            fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(both('Write text', 'লেখা লিখুন'),
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  menu('☰ ${both('List', 'লিস্ট')}', {
                    '•  ${both('Bullets', 'বুলেট')}': () => list('• '),
                    '➤  ${both('Arrows', 'তীর')}': () => list('➤ '),
                    '✓  ${both('Ticks', 'টিক')}': () => list('✓ '),
                    '${look.bangla ? '১.' : '1.'}  ${both('Numbers', 'নাম্বার')}':
                        numbers,
                    '☐  ${both('Checkbox', 'চেকবক্স')}': () => list('☐ '),
                    '☑  ${both('Check / uncheck', 'টিক দিন / তুলুন')}': tick,
                  }),
                  const SizedBox(width: 8),
                  menu('Aa', {
                    'UPPERCASE': () => recase((t) => t.toUpperCase()),
                    'lowercase': () => recase((t) => t.toLowerCase()),
                    'Title Case': () => recase(titled),
                  }),
                ]),
              ),
              Flexible(
                fit: full ? FlexFit.tight : FlexFit.loose,
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                      color: look.page,
                      borderRadius: BorderRadius.circular(16)),
                  child: TextField(
                      controller: box,
                      autofocus: true,
                      expands: full,
                      minLines: full ? null : 3,
                      maxLines: full ? null : 7,
                      textAlignVertical: TextAlignVertical.top,
                      keyboardType: TextInputType.multiline,
                      inputFormatters: [_ListEnter()],
                      cursorColor: look.accent,
                      style: const TextStyle(fontSize: 18, height: 1.6),
                      decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: both('Type here…', 'এখানে লিখুন…'),
                          contentPadding: const EdgeInsets.all(14))),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  Expanded(
                    child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: Colors.white10,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 48),
                            shape: shape),
                        onPressed: () => Navigator.pop(context),
                        child: Text(tr('Cancel'))),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: look.accent,
                            foregroundColor: Colors.black,
                            minimumSize: const Size(0, 48),
                            shape: shape),
                        onPressed: () => Navigator.pop(context, box.text),
                        child: Text('${tr('OK')} ✓')),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
