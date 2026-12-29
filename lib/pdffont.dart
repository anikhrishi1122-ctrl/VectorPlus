// PDFFONT FILE V1: the letter outlines of the fonts inside a PDF or AI file.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;
import 'fontfile.dart';

/// Where a matrix puts a point.
Offset _put(List<double> m, Offset p) => Offset(
    m[0] * p.dx + m[2] * p.dy + m[4], m[1] * p.dx + m[3] * p.dy + m[5]);

List<Ring> _moved(List<Ring> rings, List<double> m) => [
      for (final ring in rings)
        [
          for (final c in ring) [for (final p in c) _put(m, p)]
        ]
    ];

/// One letter as it is used on a page.
class PdfGlyph {
  PdfGlyph(this.rings, this.advance, this.space);
  final List<Ring> rings; // 1 unit = the size of the font, y upwards
  final double advance; // the same unit
  final bool space; // word spacing is added here
}

/// Turns the bytes of a PDF string into letters.
class PdfFont {
  PdfFont({
    required this.wide,
    required this.outline,
    required this.widths,
    this.other = 0,
  });
  final bool wide; // two bytes for every letter
  final List<Ring>? Function(int code) outline;
  final Map<int, double> widths; // thousandths of the size
  final double other;
  final _known = <int, PdfGlyph>{};

  /// False when a letter could not be drawn.
  bool complete = true;

  List<PdfGlyph> read(List<int> text) => [
        for (var i = 0; i + (wide ? 1 : 0) < text.length; i += wide ? 2 : 1)
          _glyph(wide ? text[i] << 8 | text[i + 1] : text[i])
      ];

  PdfGlyph _glyph(int code) => _known[code] ??= () {
        List<Ring>? rings;
        try {
          rings = outline(code);
        } catch (_) {}
        if (rings == null) complete = false;
        return PdfGlyph(rings ?? const [], (widths[code] ?? other) / 1000,
            !wide && code == 32);
      }();
}

// ---------- TrueType ----------

/// Character number to glyph number, from one table of the font.
int _cmap(ByteData d, int at, int code) {
  final format = d.getUint16(at);
  if (format == 0) return code < 256 ? d.getUint8(at + 6 + code) : 0;
  if (format == 6) {
    final first = d.getUint16(at + 6), count = d.getUint16(at + 8);
    return code >= first && code < first + count
        ? d.getUint16(at + 10 + (code - first) * 2)
        : 0;
  }
  if (format == 4) {
    final n = d.getUint16(at + 6) ~/ 2;
    for (var s = 0; s < n; s++) {
      if (code > d.getUint16(at + 14 + s * 2)) continue;
      final start = d.getUint16(at + 16 + n * 2 + s * 2);
      if (code < start) return 0;
      final delta = d.getInt16(at + 16 + n * 4 + s * 2);
      final where = at + 16 + n * 6 + s * 2;
      final range = d.getUint16(where);
      if (range == 0) return (code + delta) & 0xFFFF;
      final g = d.getUint16(where + range + (code - start) * 2);
      return g == 0 ? 0 : (g + delta) & 0xFFFF;
    }
  }
  return 0;
}

/// A simple (one byte) TrueType font. [names]: glyph name of every code.
List<Ring>? Function(int) trueTypeByCode(
    Uint8List bytes, List<String>? names) {
  final font = FontFile.read(bytes);
  final d = ByteData.sublistView(bytes);
  final tables = <int, int>{}; // platform * 100 + coding -> place
  for (var i = 0; i < d.getUint16(4); i++) {
    final at = 12 + i * 16;
    if (String.fromCharCodes(bytes, at, at + 4) != 'cmap') continue;
    final base = d.getUint32(at + 8);
    for (var k = 0; k < d.getUint16(base + 2); k++) {
      final e = base + 4 + k * 8;
      tables[d.getUint16(e) * 100 + d.getUint16(e + 2)] =
          base + d.getUint32(e + 4);
    }
  }
  return (code) {
    if (font == null) return null;
    var id = 0;
    final name = (names ?? _winNames)[code];
    final uni = _unicodes[name] ??
        (name.startsWith('uni') && name.length == 7
            ? int.tryParse(name.substring(3), radix: 16)
            : null);
    if (tables[301] != null && uni != null) {
      id = _cmap(d, tables[301]!, uni);
    }
    if (id == 0 && tables[300] != null) {
      id = _cmap(d, tables[300]!, 0xF000 + code);
      if (id == 0) id = _cmap(d, tables[300]!, code);
    }
    if (id == 0 && tables[100] != null) id = _cmap(d, tables[100]!, code);
    if (id == 0 && tables.isEmpty) id = code;
    if (id == 0) return name == 'space' || code == 32 ? [] : null;
    final k = 1 / font.unitsPerEm;
    return _moved(font.glyph(id), [k, 0, 0, k, 0, 0]);
  };
}

/// A two byte TrueType font. [map] turns character ids into glyph numbers.
List<Ring>? Function(int) trueTypeById(Uint8List bytes, Uint8List? map) {
  final font = FontFile.read(bytes);
  return (cid) {
    if (font == null) return null;
    var id = cid;
    if (map != null) {
      if (cid * 2 + 1 >= map.length) return null;
      id = map[cid * 2] << 8 | map[cid * 2 + 1];
    }
    final k = 1 / font.unitsPerEm;
    return _moved(font.glyph(id), [k, 0, 0, k, 0, 0]);
  };
}

// ---------- CFF (also inside OpenType files) ----------

class CffFont {
  CffFont._(this._b);
  final Uint8List _b;
  late final List<(int, int)> _chars, _global, _strings;
  final _locals = <List<(int, int)>>[];
  final _matrices = <List<double>>[];
  final _sids = <int>[]; // glyph -> name number, or character id
  final _codes = <int, int>{}; // the font's own code -> glyph
  Uint8List? _select; // glyph -> part of a CID font
  bool cid = false;

  static CffFont? read(Uint8List bytes) {
    try {
      var b = bytes;
      if (b.length > 12 && String.fromCharCodes(b, 0, 4) == 'OTTO') {
        final d = ByteData.sublistView(b);
        for (var i = 0; i < d.getUint16(4); i++) {
          final at = 12 + i * 16;
          if (String.fromCharCodes(b, at, at + 4) != 'CFF ') continue;
          final from = d.getUint32(at + 8);
          b = Uint8List.sublistView(b, from, from + d.getUint32(at + 12));
          break;
        }
      }
      if (b[0] != 1) return null;
      return CffFont._(b).._load();
    } catch (_) {
      return null;
    }
  }

  int _int(int at, int size) {
    var v = 0;
    for (var i = 0; i < size; i++) {
      v = v << 8 | _b[at + i];
    }
    return v;
  }

  /// The places of the items of one list, and where the list ends.
  (List<(int, int)>, int) _index(int at) {
    final n = _int(at, 2);
    if (n == 0) return (<(int, int)>[], at + 2);
    final size = _b[at + 2];
    final base = at + 3 + (n + 1) * size - 1;
    int where(int i) => base + _int(at + 3 + i * size, size);
    return ([for (var i = 0; i < n; i++) (where(i), where(i + 1))], where(n));
  }

  Map<int, List<double>> _dict(int from, int to) {
    final out = <int, List<double>>{};
    var args = <double>[];
    var i = from;
    while (i < to) {
      final c = _b[i++];
      if (c <= 21) {
        out[c == 12 ? 1200 + _b[i++] : c] = args;
        args = [];
      } else if (c == 28) {
        args.add(_int(i, 2).toSigned(16).toDouble());
        i += 2;
      } else if (c == 29) {
        args.add(_int(i, 4).toSigned(32).toDouble());
        i += 4;
      } else if (c == 30) {
        const digits = [
          '0', '1', '2', '3', '4', '5', '6', '7', '8', '9', //
          '.', 'E', 'E-', '', '-'
        ];
        final s = StringBuffer();
        for (var done = false; !done;) {
          final byte = _b[i++];
          for (final half in [byte >> 4, byte & 15]) {
            if (half == 15) {
              done = true;
              break;
            }
            s.write(digits[half]);
          }
        }
        args.add(double.tryParse(s.toString()) ?? 0);
      } else if (c >= 32 && c <= 246) {
        args.add(c - 139.0);
      } else if (c <= 250) {
        args.add((c - 247) * 256.0 + _b[i++] + 108);
      } else {
        args.add(-(c - 251) * 256.0 - _b[i++] - 108);
      }
    }
    return out;
  }

  List<(int, int)> _private(Map<int, List<double>> d) {
    final p = d[18];
    if (p == null || p.length < 2) return [];
    final at = p[1].toInt();
    final inside = _dict(at, at + p[0].toInt());
    return inside[19] == null ? [] : _index(at + inside[19]![0].toInt()).$1;
  }

  void _load() {
    final names = _index(_b[2]);
    final tops = _index(names.$2);
    final strings = _index(tops.$2);
    _strings = strings.$1;
    _global = _index(strings.$2).$1;
    final top = _dict(tops.$1[0].$1, tops.$1[0].$2);
    _chars = _index(top[17]![0].toInt()).$1;
    final own = top[1207];
    cid = top[1230] != null;
    if (cid) {
      for (final (from, to) in _index(top[1236]![0].toInt()).$1) {
        final part = _dict(from, to);
        _locals.add(_private(part));
        final m = part[1207];
        _matrices.add(m == null
            ? own ?? [0.001, 0, 0, 0.001, 0, 0]
            : own == null
                ? m
                : [
                    m[0] * own[0] + m[1] * own[2],
                    m[0] * own[1] + m[1] * own[3],
                    m[2] * own[0] + m[3] * own[2],
                    m[2] * own[1] + m[3] * own[3],
                    m[4] * own[0] + m[5] * own[2] + own[4],
                    m[4] * own[1] + m[5] * own[3] + own[5],
                  ]);
      }
      var at = top[1237]![0].toInt();
      final select = _select = Uint8List(_chars.length);
      if (_b[at] == 0) {
        select.setRange(0, select.length, _b, at + 1);
      } else {
        final ranges = _int(at + 1, 2);
        at += 3;
        for (var r = 0; r < ranges; r++, at += 3) {
          final to = math.min(_int(at + 3, 2), select.length);
          for (var g = _int(at, 2); g < to; g++) {
            select[g] = _b[at + 2];
          }
        }
      }
    } else {
      _locals.add(_private(top));
      _matrices.add(own ?? [0.001, 0, 0, 0.001, 0, 0]);
    }
    // names of the glyphs
    var at = top[15]?[0].toInt() ?? 0;
    _sids.add(0);
    if (at <= 2) {
      while (_sids.length < _chars.length) {
        _sids.add(_sids.length);
      }
    } else {
      final kind = _b[at++];
      while (_sids.length < _chars.length) {
        final first = _int(at, 2);
        at += 2;
        var more = 0;
        if (kind > 0) {
          more = _int(at, kind);
          at += kind;
        }
        for (var i = 0; i <= more && _sids.length < _chars.length; i++) {
          _sids.add(first + i);
        }
      }
    }
    // the font's own code table
    var e = top[16]?[0].toInt() ?? 0;
    if (e > 1 && !cid) {
      final kind = _b[e++] & 127;
      var glyph = 1;
      for (var r = _b[e++]; r > 0; r--) {
        if (kind == 0) {
          _codes[_b[e++]] = glyph++;
        } else {
          final first = _b[e++];
          for (var i = 0, n = _b[e++]; i <= n; i++) {
            _codes[first + i] = glyph++;
          }
        }
      }
    }
  }

  String _name(int sid) {
    if (sid < _standard.length) return _standard[sid];
    final i = sid - _standard.length;
    if (i >= _strings.length) return '.notdef';
    return String.fromCharCodes(_b, _strings[i].$1, _strings[i].$2);
  }

  late final _byName = <String, int>{
    for (var g = 0; g < _sids.length; g++) _name(_sids[g]): g
  };
  late final _byCid = <int, int>{
    for (var g = 0; g < _sids.length; g++) _sids[g]: g
  };

  /// A letter of a one byte font. [names]: from the PDF, when it has them.
  List<Ring>? byCode(int code, List<String>? names) {
    var glyph = names == null ? _codes[code] : _byName[names[code]];
    glyph ??= _byName[_winNames[code]];
    return glyph == null ? null : draw(glyph);
  }

  /// A letter of a two byte font.
  List<Ring>? byId(int id) {
    final glyph = cid ? _byCid[id] : id;
    return glyph == null || glyph >= _chars.length ? null : draw(glyph);
  }

  /// Runs the small drawing program of one glyph.
  List<Ring> draw(int glyph) {
    final part = _select == null ? 0 : _select![glyph];
    final local = _locals[part];
    final rings = <Ring>[];
    Ring ring = [];
    var x = 0.0, y = 0.0, stems = 0, steps = 0;
    var start = Offset.zero;
    var done = false;
    final s = <double>[];
    void shut() {
      if (ring.isNotEmpty) {
        final end = Offset(x, y);
        if ((end - start).distance > 0.001) ring.add([end, end, start, start]);
        rings.add(ring);
      }
      ring = [];
    }

    void move(double dx, double dy) {
      shut();
      x += dx;
      y += dy;
      start = Offset(x, y);
    }

    void line(double dx, double dy) {
      final a = Offset(x, y);
      x += dx;
      y += dy;
      final b = Offset(x, y);
      ring.add([a, a, b, b]);
    }

    void curve(
        double a, double b, double c, double d, double e, double f) {
      final from = Offset(x, y);
      final one = from + Offset(a, b);
      final two = one + Offset(c, d);
      final end = two + Offset(e, f);
      ring.add([from, one, two, end]);
      x = end.dx;
      y = end.dy;
    }

    int bias(List<(int, int)> l) =>
        l.length < 1240 ? 107 : (l.length < 33900 ? 1131 : 32768);

    void run((int, int) code, int depth) {
      var i = code.$1;
      while (i < code.$2 && !done) {
        if (++steps > 100000) {
          done = true;
          return;
        }
        final c = _b[i++];
        if (c >= 32 || c == 28) {
          if (c == 28) {
            s.add(_int(i, 2).toSigned(16).toDouble());
            i += 2;
          } else if (c <= 246) {
            s.add(c - 139.0);
          } else if (c <= 250) {
            s.add((c - 247) * 256.0 + _b[i++] + 108);
          } else if (c <= 254) {
            s.add(-(c - 251) * 256.0 - _b[i++] - 108);
          } else {
            s.add(_int(i, 4).toSigned(32) / 65536);
            i += 4;
          }
          continue;
        }
        var k = 0;
        switch (c) {
          case 1 || 3 || 18 || 23:
            stems += s.length ~/ 2;
          case 19 || 20:
            stems += s.length ~/ 2;
            i += (stems + 7) ~/ 8;
          case 21:
            if (s.length >= 2) move(s[s.length - 2], s.last);
          case 22:
            if (s.isNotEmpty) move(s.last, 0);
          case 4:
            if (s.isNotEmpty) move(0, s.last);
          case 5:
            for (; k + 1 < s.length; k += 2) {
              line(s[k], s[k + 1]);
            }
          case 6 || 7:
            var across = c == 6;
            for (; k < s.length; k++, across = !across) {
              line(across ? s[k] : 0, across ? 0 : s[k]);
            }
          case 8 || 24:
            for (; k + 5 < s.length; k += 6) {
              curve(s[k], s[k + 1], s[k + 2], s[k + 3], s[k + 4], s[k + 5]);
            }
            if (c == 24 && k + 1 < s.length) line(s[k], s[k + 1]);
          case 25:
            for (; s.length - k > 6; k += 2) {
              line(s[k], s[k + 1]);
            }
            if (k + 5 < s.length) {
              curve(s[k], s[k + 1], s[k + 2], s[k + 3], s[k + 4], s[k + 5]);
            }
          case 26:
            var first = s.length.isOdd ? s[k++] : 0.0;
            for (; k + 3 < s.length; k += 4, first = 0) {
              curve(first, s[k], s[k + 1], s[k + 2], 0, s[k + 3]);
            }
          case 27:
            var first = s.length.isOdd ? s[k++] : 0.0;
            for (; k + 3 < s.length; k += 4, first = 0) {
              curve(s[k], first, s[k + 1], s[k + 2], s[k + 3], 0);
            }
          case 30 || 31:
            var across = c == 31;
            for (; k + 3 < s.length; k += 4, across = !across) {
              final last = s.length - k == 5 ? s[k + 4] : 0.0;
              across
                  ? curve(s[k], 0, s[k + 1], s[k + 2], last, s[k + 3])
                  : curve(0, s[k], s[k + 1], s[k + 2], s[k + 3], last);
            }
          case 10 || 29:
            final list = c == 10 ? local : _global;
            if (s.isEmpty || depth > 10) break;
            final n = s.removeLast().toInt() + bias(list);
            if (n >= 0 && n < list.length) run(list[n], depth + 1);
            continue; // the numbers stay for the next step
          case 11:
            return;
          case 14:
            shut();
            done = true;
          case 12:
            final e = _b[i++];
            if (e == 35 && s.length >= 12) {
              curve(s[0], s[1], s[2], s[3], s[4], s[5]);
              curve(s[6], s[7], s[8], s[9], s[10], s[11]);
            } else if (e == 34 && s.length >= 7) {
              curve(s[0], 0, s[1], s[2], s[3], 0);
              curve(s[4], 0, s[5], -s[2], s[6], 0);
            } else if (e == 36 && s.length >= 9) {
              curve(s[0], s[1], s[2], s[3], s[4], 0);
              curve(s[5], 0, s[6], s[7], s[8], -(s[1] + s[3] + s[7]));
            } else if (e == 37 && s.length >= 11) {
              final dx = s[0] + s[2] + s[4] + s[6] + s[8];
              final dy = s[1] + s[3] + s[5] + s[7] + s[9];
              final wide = dx.abs() > dy.abs();
              curve(s[0], s[1], s[2], s[3], s[4], s[5]);
              curve(s[6], s[7], s[8], s[9], wide ? s[10] : -dx,
                  wide ? -dy : s[10]);
            }
        }
        s.clear();
      }
    }

    run(_chars[glyph], 0);
    shut();
    return _moved(rings, _matrices[part]);
  }
}

/// Glyph names of the two usual code tables.
List<String> baseNames(bool mac) => [...(mac ? _macNames : _winNames)];

/// The 391 standard glyph names of CFF fonts, by number.
final _standard = (
    '.notdef space exclam quotedbl numbersign dollar percent ampersand '
    'quoteright parenleft parenright asterisk plus comma hyphen period '
    'slash zero one two three four five six seven eight nine colon '
    'semicolon less equal greater question at A B C D E F G H I J K L M '
    'N O P Q R S T U V W X Y Z bracketleft backslash bracketright '
    'asciicircum underscore quoteleft a b c d e f g h i j k l m n o p q '
    'r s t u v w x y z braceleft bar braceright asciitilde exclamdown '
    'cent sterling fraction yen florin section currency quotesingle '
    'quotedblleft guillemotleft guilsinglleft guilsinglright fi fl '
    'endash dagger daggerdbl periodcentered paragraph bullet '
    'quotesinglbase quotedblbase quotedblright guillemotright ellipsis '
    'perthousand questiondown grave acute circumflex tilde macron breve '
    'dotaccent dieresis ring cedilla hungarumlaut ogonek caron emdash AE '
    'ordfeminine Lslash Oslash OE ordmasculine ae dotlessi lslash oslash '
    'oe germandbls onesuperior logicalnot mu trademark Eth onehalf '
    'plusminus Thorn onequarter divide brokenbar degree thorn '
    'threequarters twosuperior registered minus eth multiply '
    'threesuperior copyright Aacute Acircumflex Adieresis Agrave Aring '
    'Atilde Ccedilla Eacute Ecircumflex Edieresis Egrave Iacute '
    'Icircumflex Idieresis Igrave Ntilde Oacute Ocircumflex Odieresis '
    'Ograve Otilde Scaron Uacute Ucircumflex Udieresis Ugrave Yacute '
    'Ydieresis Zcaron aacute acircumflex adieresis agrave aring atilde '
    'ccedilla eacute ecircumflex edieresis egrave iacute icircumflex '
    'idieresis igrave ntilde oacute ocircumflex odieresis ograve otilde '
    'scaron uacute ucircumflex udieresis ugrave yacute ydieresis zcaron '
    'exclamsmall Hungarumlautsmall dollaroldstyle dollarsuperior '
    'ampersandsmall Acutesmall parenleftsuperior parenrightsuperior '
    'twodotenleader onedotenleader zerooldstyle oneoldstyle twooldstyle '
    'threeoldstyle fouroldstyle fiveoldstyle sixoldstyle sevenoldstyle '
    'eightoldstyle nineoldstyle commasuperior threequartersemdash '
    'periodsuperior questionsmall asuperior bsuperior centsuperior '
    'dsuperior esuperior isuperior lsuperior msuperior nsuperior '
    'osuperior rsuperior ssuperior tsuperior ff ffi ffl '
    'parenleftinferior parenrightinferior Circumflexsmall hyphensuperior '
    'Gravesmall Asmall Bsmall Csmall Dsmall Esmall Fsmall Gsmall Hsmall '
    'Ismall Jsmall Ksmall Lsmall Msmall Nsmall Osmall Psmall Qsmall '
    'Rsmall Ssmall Tsmall Usmall Vsmall Wsmall Xsmall Ysmall Zsmall '
    'colonmonetary onefitted rupiah Tildesmall exclamdownsmall '
    'centoldstyle Lslashsmall Scaronsmall Zcaronsmall Dieresissmall '
    'Brevesmall Caronsmall Dotaccentsmall Macronsmall figuredash '
    'hypheninferior Ogoneksmall Ringsmall Cedillasmall questiondownsmall '
    'oneeighth threeeighths fiveeighths seveneighths onethird twothirds '
    'zerosuperior foursuperior fivesuperior sixsuperior sevensuperior '
    'eightsuperior ninesuperior zeroinferior oneinferior twoinferior '
    'threeinferior fourinferior fiveinferior sixinferior seveninferior '
    'eightinferior nineinferior centinferior dollarinferior '
    'periodinferior commainferior Agravesmall Aacutesmall '
    'Acircumflexsmall Atildesmall Adieresissmall Aringsmall AEsmall '
    'Ccedillasmall Egravesmall Eacutesmall Ecircumflexsmall '
    'Edieresissmall Igravesmall Iacutesmall Icircumflexsmall '
    'Idieresissmall Ethsmall Ntildesmall Ogravesmall Oacutesmall '
    'Ocircumflexsmall Otildesmall Odieresissmall OEsmall Oslashsmall '
    'Ugravesmall Uacutesmall Ucircumflexsmall Udieresissmall Yacutesmall '
    'Thornsmall Ydieresissmall 001.000 001.001 001.002 001.003 Black '
    'Bold Book Light Medium Regular Roman Semibold')
    .split(' ');

final _winNames = (
    '.notdef .notdef .notdef .notdef .notdef .notdef .notdef .notdef '
    '.notdef .notdef .notdef .notdef .notdef .notdef .notdef .notdef '
    '.notdef .notdef .notdef .notdef .notdef .notdef .notdef .notdef '
    '.notdef .notdef .notdef .notdef .notdef .notdef .notdef .notdef '
    'space exclam quotedbl numbersign dollar percent ampersand '
    'quotesingle parenleft parenright asterisk plus comma hyphen period '
    'slash zero one two three four five six seven eight nine colon '
    'semicolon less equal greater question at A B C D E F G H I J K L M '
    'N O P Q R S T U V W X Y Z bracketleft backslash bracketright '
    'asciicircum underscore grave a b c d e f g h i j k l m n o p q r s '
    't u v w x y z braceleft bar braceright asciitilde .notdef Euro '
    '.notdef quotesinglbase florin quotedblbase ellipsis dagger '
    'daggerdbl circumflex perthousand Scaron guilsinglleft OE .notdef '
    'Zcaron .notdef .notdef quoteleft quoteright quotedblleft '
    'quotedblright bullet endash emdash tilde trademark scaron '
    'guilsinglright oe .notdef zcaron Ydieresis .notdef exclamdown cent '
    'sterling currency yen brokenbar section dieresis copyright '
    'ordfeminine guillemotleft logicalnot .notdef registered macron '
    'degree plusminus .notdef .notdef acute mu paragraph periodcentered '
    'cedilla .notdef ordmasculine guillemotright onequarter onehalf '
    'threequarters questiondown Agrave Aacute Acircumflex Atilde '
    'Adieresis Aring AE Ccedilla Egrave Eacute Ecircumflex Edieresis '
    'Igrave Iacute Icircumflex Idieresis Eth Ntilde Ograve Oacute '
    'Ocircumflex Otilde Odieresis multiply Oslash Ugrave Uacute '
    'Ucircumflex Udieresis Yacute Thorn germandbls agrave aacute '
    'acircumflex atilde adieresis aring ae ccedilla egrave eacute '
    'ecircumflex edieresis igrave iacute icircumflex idieresis eth '
    'ntilde ograve oacute ocircumflex otilde odieresis divide oslash '
    'ugrave uacute ucircumflex udieresis yacute thorn ydieresis')
    .split(' ');

final _macNames = (
    '.notdef .notdef .notdef .notdef .notdef .notdef .notdef .notdef '
    '.notdef .notdef .notdef .notdef .notdef .notdef .notdef .notdef '
    '.notdef .notdef .notdef .notdef .notdef .notdef .notdef .notdef '
    '.notdef .notdef .notdef .notdef .notdef .notdef .notdef .notdef '
    'space exclam quotedbl numbersign dollar percent ampersand '
    'quotesingle parenleft parenright asterisk plus comma hyphen period '
    'slash zero one two three four five six seven eight nine colon '
    'semicolon less equal greater question at A B C D E F G H I J K L M '
    'N O P Q R S T U V W X Y Z bracketleft backslash bracketright '
    'asciicircum underscore grave a b c d e f g h i j k l m n o p q r s '
    't u v w x y z braceleft bar braceright asciitilde .notdef Adieresis '
    'Aring Ccedilla Eacute Ntilde Odieresis Udieresis aacute agrave '
    'acircumflex adieresis atilde aring ccedilla eacute egrave '
    'ecircumflex edieresis iacute igrave icircumflex idieresis ntilde '
    'oacute ograve ocircumflex odieresis otilde uacute ugrave '
    'ucircumflex udieresis dagger degree cent sterling section bullet '
    'paragraph germandbls registered copyright trademark acute dieresis '
    'notequal AE Oslash infinity plusminus lessequal greaterequal yen mu '
    'partialdiff summation product pi integral ordfeminine ordmasculine '
    '.notdef ae oslash questiondown exclamdown logicalnot radical florin '
    'approxequal Delta guillemotleft guillemotright ellipsis .notdef '
    'Agrave Atilde Otilde OE oe endash emdash quotedblleft quotedblright '
    'quoteleft quoteright divide lozenge ydieresis Ydieresis fraction '
    'Euro guilsinglleft guilsinglright .notdef .notdef daggerdbl '
    'periodcentered quotesinglbase quotedblbase perthousand Acircumflex '
    'Ecircumflex Aacute Edieresis Egrave Iacute Icircumflex Idieresis '
    'Igrave Oacute Ocircumflex .notdef Ograve Uacute Ucircumflex Ugrave '
    'dotlessi circumflex tilde macron breve dotaccent ring cedilla '
    'hungarumlaut ogonek caron')
    .split(' ');

/// Glyph name and character number, in turn.
final _unicodes = () {
  final p = (
    'A 41 AE c6 Aacute c1 Acircumflex c2 Adieresis c4 Agrave c0 Aring c5 '
    'Atilde c3 B 42 C 43 Ccedilla c7 D 44 Delta 2206 E 45 Eacute c9 '
    'Ecircumflex ca Edieresis cb Egrave c8 Eth d0 Euro 20ac F 46 G 47 H '
    '48 I 49 Iacute cd Icircumflex ce Idieresis cf Igrave cc J 4a K 4b L '
    '4c Lslash 141 M 4d N 4e Ntilde d1 O 4f OE 152 Oacute d3 Ocircumflex '
    'd4 Odieresis d6 Ograve d2 Oslash d8 Otilde d5 P 50 Q 51 R 52 S 53 '
    'Scaron 160 T 54 Thorn de U 55 Uacute da Ucircumflex db Udieresis dc '
    'Ugrave d9 V 56 W 57 X 58 Y 59 Yacute dd Ydieresis 178 Z 5a Zcaron '
    '17d a 61 aacute e1 acircumflex e2 acute b4 adieresis e4 ae e6 '
    'agrave e0 ampersand 26 approxequal 2248 aring e5 asciicircum 5e '
    'asciitilde 7e asterisk 2a at 40 atilde e3 b 62 backslash 5c bar 7c '
    'braceleft 7b braceright 7d bracketleft 5b bracketright 5d breve 2d8 '
    'brokenbar a6 bullet 2022 c 63 caron 2c7 ccedilla e7 cedilla b8 cent '
    'a2 circumflex 2c6 colon 3a comma 2c copyright a9 currency a4 d 64 '
    'dagger 2020 daggerdbl 2021 degree b0 dieresis a8 divide f7 dollar '
    '24 dotaccent 2d9 dotlessi 131 e 65 eacute e9 ecircumflex ea '
    'edieresis eb egrave e8 eight 38 ellipsis 2026 emdash 2014 endash '
    '2013 equal 3d eth f0 exclam 21 exclamdown a1 f 66 fi fb01 five 35 '
    'fl fb02 florin 192 four 34 fraction 2044 g 67 germandbls df grave '
    '60 greater 3e greaterequal 2265 guillemotleft ab guillemotright bb '
    'guilsinglleft 2039 guilsinglright 203a h 68 hungarumlaut 2dd hyphen '
    '2d i 69 iacute ed icircumflex ee idieresis ef igrave ec infinity '
    '221e integral 222b j 6a k 6b l 6c less 3c lessequal 2264 logicalnot '
    'ac lozenge 25ca lslash 142 m 6d macron af minus 2212 mu b5 multiply '
    'd7 n 6e nine 39 notequal 2260 ntilde f1 numbersign 23 o 6f oacute '
    'f3 ocircumflex f4 odieresis f6 oe 153 ogonek 2db ograve f2 one 31 '
    'onehalf bd onequarter bc onesuperior b9 ordfeminine aa ordmasculine '
    'ba oslash f8 otilde f5 p 70 paragraph b6 parenleft 28 parenright 29 '
    'partialdiff 2202 percent 25 period 2e periodcentered b7 perthousand '
    '2030 pi 3c0 plus 2b plusminus b1 product 220f q 71 question 3f '
    'questiondown bf quotedbl 22 quotedblbase 201e quotedblleft 201c '
    'quotedblright 201d quoteleft 2018 quoteright 2019 quotesinglbase '
    '201a quotesingle 27 r 72 radical 221a registered ae ring 2da s 73 '
    'scaron 161 section a7 semicolon 3b seven 37 six 36 slash 2f space '
    '20 sterling a3 summation 2211 t 74 thorn fe three 33 threequarters '
    'be threesuperior b3 tilde 2dc trademark 2122 two 32 twosuperior b2 '
    'u 75 uacute fa ucircumflex fb udieresis fc ugrave f9 underscore 5f '
    'v 76 w 77 x 78 y 79 yacute fd ydieresis ff yen a5 z 7a zcaron 17e '
    'zero 30')
      .split(' ');
  return {
    for (var i = 0; i + 1 < p.length; i += 2) p[i]: int.parse(p[i + 1], radix: 16)
  };
}();
