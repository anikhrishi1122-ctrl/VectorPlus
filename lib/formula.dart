// FORMULA FILE V1: Excel-like formulas for table cells.
// =SUM(C2:C11)  =AVG(..)  =MIN  =MAX  =COUNT  =B2*C2-D2
import 'dart:math' as math;

const _bnDigits = '০১২৩৪৫৬৭৮৯';

String latinDigits(String s) => s.replaceAllMapped(
    RegExp('[০-৯]'), (m) => '${_bnDigits.indexOf(m[0]!)}');

/// "C2" for row 1, column 2 (both counted from 0).
String cellName(int r, int c) => '${String.fromCharCode(65 + c)}${r + 1}';

final _ref = RegExp(r'([A-J])(\d+)(?::([A-J])(\d+))?');

String _clean(String f) =>
    latinDigits(f).toUpperCase().replaceAll(RegExp(r'\s'), '');

/// The result of the formula in a cell, ready to show.
String evaluate(int row, int col, String Function(int, int) text,
    String? Function(int, int) formula, int rows, int cols,
    {bool bangla = false}) {
  var digits = bangla, read = 0, filled = 0;
  final busy = <(int, int)>{};

  double? value(int r, int c) {
    if (r < 0 || c < 0 || r >= rows || c >= cols) throw const FormatException();
    read++;
    final f = formula(r, c);
    if (f != null) {
      if (!busy.add((r, c))) throw const FormatException(); // a circle
      final v = _Parser(_clean(f).substring(1), value).run();
      busy.remove((r, c));
      filled++;
      return v;
    }
    final t = text(r, c).trim();
    if (RegExp('[০-৯]').hasMatch(t)) digits = true;
    final n = double.tryParse(latinDigits(t).replaceAll(',', ''));
    if (n != null) filled++;
    return n;
  }

  try {
    busy.add((row, col));
    final v = _Parser(_clean(formula(row, col)!).substring(1), value).run();
    if (read > 0 && filled == 0) return '–'; // nothing to count yet
    if (!v.isFinite) return '#?';
    return _show(v, digits);
  } on FormatException {
    return '#?';
  }
}

/// 100000 -> 1,00,000 in Bangla, 100,000 otherwise.
String _show(double v, bool bangla) {
  var s = v.abs().toStringAsFixed(2);
  s = s.replaceFirst(RegExp(r'\.?0+$'), '');
  final dot = s.indexOf('.');
  var whole = dot < 0 ? s : s.substring(0, dot);
  final rest = dot < 0 ? '' : s.substring(dot);
  if (whole.length > 3) {
    var head = whole.substring(0, whole.length - 3);
    final parts = [whole.substring(whole.length - 3)];
    final size = bangla ? 2 : 3;
    while (head.length > size) {
      parts.insert(0, head.substring(head.length - size));
      head = head.substring(0, head.length - size);
    }
    parts.insert(0, head);
    whole = parts.join(',');
  }
  final out = '${v < 0 && s != '0' ? '-' : ''}$whole$rest';
  return bangla
      ? out.replaceAllMapped(RegExp(r'\d'), (m) => _bnDigits[int.parse(m[0]!)])
      : out;
}

class _Parser {
  _Parser(this.s, this.value);
  final String s;
  final double? Function(int, int) value;
  int at = 0;

  double run() {
    final v = _sum();
    if (at != s.length) throw const FormatException();
    return v;
  }

  bool _eat(String c) {
    if (!s.startsWith(c, at)) return false;
    at += c.length;
    return true;
  }

  double _sum() {
    var v = _product();
    while (true) {
      if (_eat('+')) {
        v += _product();
      } else if (_eat('-')) {
        v -= _product();
      } else {
        return v;
      }
    }
  }

  double _product() {
    var v = _one();
    while (true) {
      if (_eat('*') || _eat('×')) {
        v *= _one();
      } else if (_eat('/') || _eat('÷')) {
        v /= _one();
      } else {
        return v;
      }
    }
  }

  Match? _take(Pattern p) {
    final m = p.matchAsPrefix(s, at);
    if (m != null) at = m.end;
    return m;
  }

  List<double> _range(Match m) {
    final c1 = m[1]!.codeUnitAt(0) - 65, r1 = int.parse(m[2]!) - 1;
    final c2 = m[3] == null ? c1 : m[3]!.codeUnitAt(0) - 65;
    final r2 = m[4] == null ? r1 : int.parse(m[4]!) - 1;
    final out = <double>[];
    for (var r = math.min(r1, r2); r <= math.max(r1, r2); r++) {
      for (var c = math.min(c1, c2); c <= math.max(c1, c2); c++) {
        final v = value(r, c);
        if (v != null) out.add(v);
      }
    }
    return out;
  }

  double _one() {
    if (_eat('-')) return -_one();
    if (_eat('(')) {
      final v = _sum();
      if (!_eat(')')) throw const FormatException();
      return v;
    }
    final call = _take(RegExp(r'(SUM|AVERAGE|AVG|MIN|MAX|COUNT)\('));
    if (call != null) {
      final all = <double>[];
      do {
        final m = _take(_ref);
        if (m != null && (m[3] != null || s.startsWith(RegExp('[,)]'), at))) {
          all.addAll(_range(m));
        } else {
          if (m != null) at = m.start;
          all.add(_sum());
        }
      } while (_eat(','));
      if (!_eat(')')) throw const FormatException();
      final total = all.fold(0.0, (a, b) => a + b);
      return switch (call[1]) {
        'SUM' => total,
        'COUNT' => all.length.toDouble(),
        'MIN' => all.isEmpty ? 0 : all.reduce(math.min),
        'MAX' => all.isEmpty ? 0 : all.reduce(math.max),
        _ => all.isEmpty ? 0 : total / all.length,
      };
    }
    final m = _take(_ref);
    if (m != null) {
      if (m[3] != null) throw const FormatException(); // range needs SUM(..)
      return _range(m).fold(0.0, (a, b) => a + b); // empty counts as 0
    }
    final n = _take(RegExp(r'\d+(\.\d+)?'));
    if (n == null) throw const FormatException();
    return double.parse(n[0]!);
  }
}

/// Rewrites the cell names of a formula after rows or columns have moved.
/// [row] and [col] give the new place of an old one, or null if it is gone.
/// A range shrinks around what is gone.
String moveRefs(
    String f, int? Function(int) row, int? Function(int) col) {
  return _clean(f).replaceAllMapped(_ref, (m) {
    final c1 = m[1]!.codeUnitAt(0) - 65, r1 = int.parse(m[2]!) - 1;
    if (m[3] == null) {
      final r = row(r1), c = col(c1);
      return r == null || c == null ? '#REF' : cellName(r, c);
    }
    final c2 = m[3]!.codeUnitAt(0) - 65, r2 = int.parse(m[4]!) - 1;
    List<int> kept(int a, int b, int? Function(int) to) => [
          for (var i = math.min(a, b); i <= math.max(a, b); i++)
            if (to(i) != null) to(i)!
        ]..sort();
    final rs = kept(r1, r2, row), cs = kept(c1, c2, col);
    if (rs.isEmpty || cs.isEmpty) return '#REF';
    return '${cellName(rs.first, cs.first)}:${cellName(rs.last, cs.last)}';
  });
}
