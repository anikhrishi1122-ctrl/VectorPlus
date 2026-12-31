// VERSION 40
// The app's look and the person's own settings.
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'store.dart';

/// (name, page colour, panel colour). All are dark, so white icons stay clear.
const appThemes = [
  ('Dark', 0xFF121214, 0xFF1C1C20),
  ('AMOLED black', 0xFF000000, 0xFF101012),
  ('Night blue', 0xFF0B1220, 0xFF141E33),
  ('Purple', 0xFF15101F, 0xFF211933),
  ('Forest', 0xFF0D1512, 0xFF17231E),
];

const accents = [
  0xFFFF7A3D, 0xFFFFC83D, 0xFF4ADE80, 0xFF22D3EE, //
  0xFF60A5FA, 0xFFC084FC, 0xFFF472B6, 0xFFF87171,
];

/// Fonts offered for new text. '' is the phone's own font.
const textFonts = [
  '', 'HindSiliguri', 'NotoSansBengali', 'Galada', 'TiroBangla', 'Mina', //
  'Poppins', 'Montserrat',
];

/// (name, pixels in one unit). Real sizes are counted at 300 pixels an inch.
const sizeUnits = [
  ('px', 1.0),
  ('mm', 300 / 25.4),
  ('cm', 300 / 2.54),
  ('in', 300.0),
  ('pt', 300 / 72),
];

String get unitName => sizeUnits[look.unit].$1;
double get unitSize => sizeUnits[look.unit].$2;

/// Pixels written in the chosen unit, without needless zeros.
String unitNumber(double px) {
  final text = (px / unitSize).toStringAsFixed(2);
  return text.replaceFirst(RegExp(r'\.?0+$'), '');
}

String sizeText(double px) => '${unitNumber(px)} $unitName';

/// Immersive mode hides the status bar and the navigation bar.
/// A swipe from the edge shows them for a moment.
bool _hidden = false;
void applyBars() {
  if (!look.immersive && !_hidden) return;
  _hidden = look.immersive;
  SystemChrome.setEnabledSystemUIMode(
      _hidden ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
}

/// 3 mm of bleed, in design pixels (300 to an inch).
const bleedPx = 3 * 300 / 25.4;

class Look {
  int theme = 0;
  int accentValue = accents.first;
  bool grid = false;
  bool ruler = false;
  String font = '';
  int versionMinutes = 10;
  int columns = 2; // cards in one row on the first screen
  bool bangla = false;
  int unit = 0; // index in sizeUnits
  bool immersive = false;
  bool outside = false; // show items beyond the artboard
  bool marks = false; // bleed and crop marks in PDF
  bool smart = true; // snapping guides while working
  bool proof = false; // the editor shows print (CMYK) colours
  bool lab = true; // tools being tried out
  bool oneHand = false; // editor buttons sit near the thumb
  bool greeting = true; // a hello and a design thought on Home
  List<String> quick = ['opacity', 'eye', 'lock']; // top bar buttons
  List<String> floats = []; // floating tools: "name|x|y", x and y from 0 to 1

  Color get accent => Color(accentValue);
  Color get page => Color(appThemes[theme].$2);
  Color get panel => Color(appThemes[theme].$3);

  String toJson() => jsonEncode({
        'theme': theme,
        'accent': accentValue,
        'grid': grid,
        'ruler': ruler,
        'font': font,
        'versionMinutes': versionMinutes,
        'columns': columns,
        'bangla': bangla,
        'unit': unit,
        'immersive': immersive,
        'marks': marks,
        'smart': smart,
        'proof': proof,
        'lab': lab,
        'oneHand': oneHand,
        'outside': outside,
        'greeting': greeting,
        'quick': quick,
        'floats': floats,
      });

  /// Damaged or old values fall back to the normal ones.
  void read(String? text) {
    if (text == null) return;
    try {
      final j = jsonDecode(text) as Map<String, dynamic>;
      final t = j['theme'], a = j['accent'], m = j['versionMinutes'];
      if (t is int && t >= 0 && t < appThemes.length) theme = t;
      if (a is int && accents.contains(a)) accentValue = a;
      grid = j['grid'] == true;
      ruler = j['ruler'] == true;
      if (textFonts.contains(j['font'])) font = j['font'] as String;
      if (const [5, 10, 30].contains(m)) versionMinutes = m as int;
      columns = j['columns'] == 3 ? 3 : 2;
      bangla = j['bangla'] == true;
      final u = j['unit'];
      unit = u is int && u >= 0 && u < sizeUnits.length ? u : 0;
      immersive = j['immersive'] == true;
      marks = j['marks'] == true;
      smart = j['smart'] != false;
      proof = j['proof'] == true;
      lab = j['lab'] != false;
      oneHand = j['oneHand'] == true;
      outside = j['outside'] == true;
      greeting = j['greeting'] != false;
      final q = j['quick'];
      if (q is List && q.length == 3) quick = [for (final v in q) '$v'];
      final f = j['floats'];
      if (f is List) floats = [for (final v in f.take(5)) '$v'];
    } catch (_) {
      // keep the normal settings
    }
  }
}

final look = Look();

/// Grows each time a setting is changed, so the app is drawn again.
final lookChanged = ValueNotifier<int>(0);

Future<void> loadLook() async {
  final prefs = await Store.getInstance();
  look.read(prefs.getString('look'));
}

Future<void> changeLook(VoidCallback change) async {
  change();
  lookChanged.value++;
  applyBars();
  final prefs = await Store.getInstance();
  await prefs.setString('look', look.toJson());
}

ThemeData appTheme() {
  final base = ThemeData(
      colorScheme: ColorScheme.fromSeed(
          seedColor: look.accent, brightness: Brightness.dark));
  return base.copyWith(
    scaffoldBackgroundColor: look.page,
    appBarTheme: AppBarTheme(backgroundColor: look.page),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: look.panel),
    cardTheme: base.cardTheme.copyWith(color: look.panel),
  );
}

/// The app's own mark, drawn like the launcher icon. It keeps its orange in
/// every theme, so it always looks like the icon on the phone.
class AppMark extends StatelessWidget {
  const AppMark({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _MarkPainter());
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const dark = Color(0xFF1C1C20);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Offset.zero & size, Radius.circular(size.width * 0.24)),
        Paint()..color = dark);
    // the icon's own numbers; its middle part is shown, so it reads when small
    final k = size.width / 68;
    canvas.scale(k);
    canvas.translate(-20, -20);
    Paint line(Color c, double w) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = w
      ..color = c;
    final white = Paint()..color = Colors.white;
    canvas.drawPath(
        Path()
          ..moveTo(34, 39)
          ..cubicTo(43, 44, 45, 70, 54, 70)
          ..cubicTo(63, 70, 65, 44, 74, 39),
        line(Color(accents.first), 10));
    canvas.drawLine(
        const Offset(37, 70), const Offset(71, 70), line(Colors.white, 2));
    canvas.drawCircle(const Offset(37, 70), 3.5, white);
    canvas.drawCircle(const Offset(71, 70), 3.5, white);
    const node = Rect.fromLTWH(49, 65, 10, 10);
    canvas.drawRect(node, Paint()..color = dark);
    canvas.drawRect(node, line(Colors.white, 2.5));
    canvas.drawRect(const Rect.fromLTWH(29, 34, 10, 10), white);
    canvas.drawRect(const Rect.fromLTWH(69, 34, 10, 10), white);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => false;
}
