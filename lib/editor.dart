// EDITOR FILE V90
import 'svg.dart';
import 'files.dart';
import 'trace.dart';
import 'cmyk.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show compute, listEquals;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'store.dart';
import 'backup.dart';
import 'bin.dart';
import 'export.dart';
import 'extras.dart';
import 'paint.dart';
import 'studio.dart';
import 'textfx.dart';
import 'designtrace.dart';
import 'logo.dart';
import 'versions.dart';
import 'deco.dart';
import 'brand.dart';
import 'lang.dart';
import 'suggest.dart';
import 'look.dart';
import 'templates.dart';
import 'blur.dart';
import 'outline.dart';
import 'pathtools.dart';
import 'pen.dart';
import 'table.dart';
import 'composer.dart';
import 'tabletemplates.dart';
import 'qrmake.dart';
import 'pdf.dart' show linkTarget;

part 'lab.dart';

Color get _orange => look.accent;
Color get _panel => look.panel;

Offset turn(Offset p, Offset c, double a) {
  final d = p - c;
  return c +
      Offset(d.dx * math.cos(a) - d.dy * math.sin(a),
          d.dx * math.sin(a) + d.dy * math.cos(a));
}

Rect _bounds(Iterable<Offset> points) {
  final xs = points.map((p) => p.dx);
  final ys = points.map((p) => p.dy);
  return Rect.fromLTRB(xs.reduce(math.min), ys.reduce(math.min),
      xs.reduce(math.max), ys.reduce(math.max));
}

Path _transform(Path p, double a, double b, double c, double d, double x,
        double y) =>
    p.transform(Float64List.fromList(
        [a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, x, y, 0, 1]));

/// Pathfinder: 0 = unite, 1 = minus front, 2 = intersect, 3 = exclude.
final _cuts = Expando<(int, Path)>();

Path combinePaths(List<Shape> kids, int op) {
  const ops = [
    PathOperation.union,
    PathOperation.difference,
    PathOperation.intersect,
    PathOperation.xor,
  ];
  return kids
      .map((k) => k.worldPath)
      .reduce((a, b) => Path.combine(ops[op], a, b));
}

List<Offset> _corners(Rect r) =>
    [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft];

/// A photo placed on the page.
class Picture {
  Picture._(this.data);
  final String data; // the photo file as text (base64), used for saving

  /// Null until [open] has finished, or when the photo is broken.
  ui.Image? get image => _image;
  ui.Image? _image;
  Future<void>? _opening;

  static final _cache = <String, Picture>{};

  /// Forgets every other photo. Nothing is disposed here: a shape that
  /// still has one keeps it, and the phone frees the rest.
  static void keepOnly(Set<String> used) =>
      _cache.removeWhere((data, _) => !used.contains(data));

  /// The photo without opening it: enough to keep and to save it.
  static Picture later(String data) => _cache[data] ??= Picture._(data);

  static Future<Picture> load(String data) async {
    final picture = later(data);
    await picture.open();
    return picture;
  }

  /// Turns the text into a picture that can be drawn, once.
  Future<void> open() => _opening ??= _decode();

  Future<void> _decode() async {
    try {
      final codec = await ui.instantiateImageCodec(base64Decode(data));
      _image = (await codec.getNextFrame()).image;
    } catch (_) {
      _image = null; // broken photo: show an empty box
    }
  }
}

/// Opens every photo in [shapes]. Do this before editing or exporting them.
Future<void> openPhotos(List<Shape> shapes) async {
  for (final s in shapes) {
    await s.picture?.open();
    await openPhotos(s.kids);
  }
}

/// family: (name shown, group). The files are added by build.yml.
/// name shown, name in SVG, how Flutter mixes it
const blendModes = [
  ('Normal', 'normal', BlendMode.srcOver),
  ('Multiply', 'multiply', BlendMode.multiply),
  ('Screen', 'screen', BlendMode.screen),
  ('Overlay', 'overlay', BlendMode.overlay),
  ('Darken', 'darken', BlendMode.darken),
  ('Lighten', 'lighten', BlendMode.lighten),
];

const builtInFonts = {
  '': ('Normal', 'Phone'),
  'serif': ('Serif', 'Phone'),
  'monospace': ('Typewriter', 'Phone'),
  'sans-serif-condensed': ('Narrow', 'Phone'),
  'cursive': ('Handwriting', 'Phone'),
  'casual': ('Casual', 'Phone'),
  'HindSiliguri': ('Hind Siliguri', 'Bangla'),
  'NotoSansBengali': ('Noto Sans Bengali', 'Bangla'),
  'Galada': ('Galada', 'Bangla'),
  'TiroBangla': ('Tiro Bangla', 'Bangla'),
  'Mina': ('Mina', 'Bangla'),
  'BalooDa2': ('Baloo Da 2', 'Bangla'),
  'Atma': ('Atma', 'Bangla'),
  'NotoSerifBengali': ('Noto Serif Bengali', 'Bangla'),
  'AnekBangla': ('Anek Bangla', 'Bangla'),
  'Alkatra': ('Alkatra', 'Bangla'),
  'Anton': ('Anton', 'English'),
  'BebasNeue': ('Bebas Neue', 'English'),
  'Montserrat': ('Montserrat', 'English'),
  'Oswald': ('Oswald', 'English'),
  'Poppins': ('Poppins', 'English'),
  'ArchivoBlack': ('Archivo Black', 'English'),
  'Bangers': ('Bangers', 'English'),
  'LuckiestGuy': ('Luckiest Guy', 'English'),
  'Pacifico': ('Pacifico', 'English'),
  'PlayfairDisplay': ('Playfair Display', 'English'),
  'Lobster': ('Lobster', 'English'),
  'DancingScript': ('Dancing Script', 'English'),
  'GreatVibes': ('Great Vibes', 'English'),
  'Cinzel': ('Cinzel', 'English'),
  'Raleway': ('Raleway', 'English'),
  'AbrilFatface': ('Abril Fatface', 'English'),
  'PermanentMarker': ('Permanent Marker', 'English'),
  'Nunito': ('Nunito', 'English'),
  'Rubik': ('Rubik', 'English'),
  'Quicksand': ('Quicksand', 'English'),
  'Comfortaa': ('Comfortaa', 'English'),
  'Fredoka': ('Fredoka', 'English'),
  'VarelaRound': ('Varela Round', 'English'),
};

/// The app's notes: a dark box with an accent border, only as wide as its one
/// or two lines of words.
SnackBar noteBar(BuildContext context, String words,
    {Duration duration = const Duration(seconds: 4),
    String? button,
    VoidCallback? onPressed}) {
  const side = 16.0;
  final scale = MediaQuery.textScalerOf(context);
  final theme = Theme.of(context).textTheme;
  final painter = TextPainter(
      textDirection: TextDirection.ltr, textAlign: TextAlign.center);
  // the room the button takes, with the gaps around it
  var action = 0.0;
  if (button != null) {
    painter.text = TextSpan(text: button, style: theme.labelLarge);
    painter.textScaler = scale;
    painter.layout();
    action = math.max(64.0, painter.width + 24) + 12;
  }
  final end = button == null ? side : 8.0;
  final room = MediaQuery.sizeOf(context).width - 24 - side - end - action;
  var style = theme.bodyMedium!
      .copyWith(color: Colors.white, height: 1.4, fontSize: 14);
  int lines(double width) {
    painter.text = TextSpan(text: words, style: style);
    painter.textScaler = scale;
    painter.layout(maxWidth: width);
    return painter.computeLineMetrics().length;
  }

  // a long note gets smaller letters rather than a third line
  while (lines(room) > 2 && style.fontSize! > 10) {
    style = style.copyWith(fontSize: style.fontSize! - .5);
  }
  // the narrowest box with the same number of lines keeps them even
  final count = lines(room);
  var low = 0.0, high = room;
  while (high - low > 1) {
    final middle = (low + high) / 2;
    lines(middle) > count ? low = middle : high = middle;
  }
  lines(high);
  var widest = 0.0;
  for (final line in painter.computeLineMetrics()) {
    if (line.width > widest) widest = line.width;
  }
  painter.dispose();

  return SnackBar(
    duration: duration,
    persist: false,
    behavior: SnackBarBehavior.floating,
    width: widest.ceilToDouble() + 2 + side + end + action,
    padding: EdgeInsets.fromLTRB(side, button == null ? 10 : 2, end,
        button == null ? 10 : 2),
    actionOverflowThreshold: 1,
    backgroundColor: const Color(0xFF2C2A2E),
    shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: _orange, width: 1.5)),
    content: Text(words,
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: style),
    action: button == null
        ? null
        : SnackBarAction(
            label: button, textColor: _orange, onPressed: onPressed!),
  );
}
/// Joined handwriting: the font changes letter shapes, so the drawing is
/// traced instead of taking single letters from the file.
const joinedFonts = {'Pacifico', 'Lobster', 'DancingScript', 'GreatVibes'};

/// Fonts the user added from phone storage: family -> file as base64.
final myFonts = <String, String>{};
bool _fontsLoaded = false;

Future<void> _register(String family, Uint8List bytes) async {
  final loader = FontLoader(family)
    ..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
}

Future<void> loadMyFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  final prefs = await Store.getInstance();
  for (final key in prefs.getKeys().where((k) => k.startsWith('font_'))) {
    try {
      final family = key.substring(5);
      final data = prefs.getString(key)!;
      await _register(family, base64Decode(data));
      myFonts[family] = data;
    } catch (_) {
      // a broken font file is skipped
    }
  }
}

/// Is this really a .ttf or .otf font file?
bool _isFont(Uint8List b) {
  if (b.length < 4) return false;
  final head = String.fromCharCodes(b.take(4));
  return head == 'OTTO' ||
      head == 'true' ||
      head == 'ttcf' ||
      (b[0] == 0 && b[1] == 1 && b[2] == 0 && b[3] == 0);
}

class Shape {
  Shape(this.type, this.points, this.color,
      {this.stroke = Colors.black,
      this.width = 3,
      this.text = '',
      this.name = '',
      this.groupName = '',
      this.sym = 0,
      this.angle = 0,
      this.size = 80,
      this.closed = false,
      this.breaks = const [],
      this.color2,
      this.opacity = 1,
      this.group = 0,
      this.hidden = false,
      this.locked = false,
      this.bold = false,
      this.kids = const [],
      this.op = 0,
      this.source = Rect.zero,
      this.picture,
      this.font = '',
      this.italic = false,
      this.shadow = 0,
      this.blur = 0,
      this.shadowAngle = 45,
      this.shadowDark = 0.45,
      this.shadowColor = const Color(0xFF000000),
      this.blurStyle = 0,
      this.blurAmount = 40,
      this.outline = 0,
      this.fx = const TextFx(),
      this.deco = const Deco(),
      this.spacing = 0,
      this.lineHeight = 0,
      this.textAlign = 0,
      this.underline = false,
      this.strike = false,
      this.wrap = 0,
      this.radius = 0,
      this.radii = const [],
      this.dash = 0,
      this.join = 0,
      this.stops = const [],
      this.cap = 0,
      this.side = 0,
      this.headA = 0,
      this.headB = 0,
      this.headSize = 1,
      this.profile = 0,
      this.curve = 0,
      this.guide = const [],
      this.slide = 0,
      this.filter = 0,
      this.bright = 0,
      this.contrast = 0,
      this.satur = 0,
      this.exposure = 0,
      this.warmth = 0,
      this.tint = 0,
      this.hue = 0,
      this.washed = 0,
      this.vignette = 0,
      this.blend = 0,
      this.turnColor = 0,
      this.radial = false,
      this.hub = const [],
      this.over = const [],
      this.fade = 0,
      this.fadeAngle = 90,
      this.fadeFrom = 0,
      this.fadeTo = 1,
      this.fadeFlip = false,
      this.crop = const Rect.fromLTRB(0, 0, 1, 1),
      this.link = ''});
  final String link; // opens when tapped in a PDF, '' = none
  final int blend; // index in blendModes
  final String name; // layer name the person gave, '' = none
  final String groupName; // name of the group it is in, '' = none
  /// Pen shapes with holes or several parts (outlined letters):
  /// the number of the point where each further part starts.
  final List<int> breaks;
  final int dash; // 0 solid, 1 dash, 2 long, 3 dots, 4 dash-dot
  final int join; // 0 round, 1 sharp, 2 bevel
  final double turnColor; // direction of the gradient, in degrees
  final bool radial;
  // round gradient: centre across, centre down, size; [] = middle, as before
  final List<double> hub;
  // second gradient on top: radial, turn, hub (3), then place, colour...
  final List<double> over; // [] = none
  List<double> get centre => hub.length == 3 ? hub : const [0.5, 0.5, 0.7];
  bool get hasOver => color2 != null && over.length >= 9;

  /// Marks where the next layer begins inside [over] (no real value is this).
  static const layerBreak = -1000.0;

  /// The numbers of each layer above the bottom one.
  late final List<List<double>> overs = _overs();

  List<List<double>> _overs() {
    if (!hasOver) return const [];
    final out = <List<double>>[[]];
    for (final v in over) {
      if (v == layerBreak) {
        out.add([]);
      } else {
        out.last.add(v);
      }
    }
    return out;
  }

  /// Each upper layer as a shape of its own, so one set of tools edits all.
  late final List<Shape> uppers = [for (final o in overs) _layer(o)];

  Shape _layer(List<double> o) {
    final list = [
      for (var i = 5; i + 1 < o.length; i += 2)
        (o[i], Color(o[i + 1].toInt()))
    ];
    return copy(
        color: list.first.$2,
        color2: list.last.$2,
        stops: [for (final e in list) ...[e.$1, e.$2.toARGB32().toDouble()]],
        radial: o[0] == 1,
        turnColor: o[1],
        hub: o.sublist(2, 5),
        over: const []);
  }

  Shape withLayers(List<List<double>> next) => copy(over: [
        for (final (i, o) in next.indexed) ...[if (i > 0) layerBreak, ...o]
      ]);

  /// Layer [n] (1 = the first above the bottom) is replaced by [u].
  Shape withLayer(int n, Shape u) => withLayers([...overs]..[n - 1] = [
        u.radial ? 1.0 : 0.0,
        u.turnColor,
        ...u.centre,
        for (final e in u.stopList) ...[e.$1, e.$2.toARGB32().toDouble()]
      ]);

  // gradual see-through: 0 none, 1 straight, 2 oval, 3 round circle
  final int fade;
  final double fadeAngle; // straight fade: the side that disappears, degrees
  final double fadeFrom, fadeTo; // where the fading starts and ends, 0..1
  final bool fadeFlip; // round fades: the middle disappears instead

  final List<double> stops; // gradient: place, colour, place, colour...
  final int cap; // 0 round, 1 butt, 2 square
  final int side; // border: 0 centre, 1 inside, 2 outside
  final int headA, headB; // line ends
  final double headSize;
  final int sym; // copies of one symbol share this number; 0 = none
  final int profile; // border shape: 0 even, 1-3 taper, 4 swell

  List<(double, Color)> get stopList => stops.isEmpty
      ? [(0.0, color), (1.0, color2 ?? color)]
      : [
          for (var i = 0; i < stops.length; i += 2)
            (stops[i], Color(stops[i + 1].toInt()))
        ];

  Shader gradientIn(Rect r) => radial
      ? RadialGradient(
              center: Alignment(centre[0] * 2 - 1, centre[1] * 2 - 1),
              radius: centre[2],
              colors: [for (final e in stopList) e.$2],
              stops: [for (final e in stopList) e.$1])
          .createShader(r)
      : LinearGradient(
              colors: [for (final e in stopList) e.$2],
              stops: [for (final e in stopList) e.$1],
              transform: GradientRotation(turnColor * math.pi / 180))
          .createShader(r);

  final double curve, slide, bright, contrast, satur;
  // more photo sliders; hue is in degrees, washed is the faded old look
  final double exposure, warmth, tint, hue, washed, vignette;
  final List<Offset> guide; // text on path, measured from points[0]
  final int filter;
  bool get bent => type == 'text' && (curve != 0 || guide.length > 1);
  // the two glass kinds: 8 frosted, 9 liquid
  bool get frosted => blurStyle >= 8 && blurAmount > 0;
  bool get needsBake =>
      bent ||
      fade != 0 ||
      vignette > 0 ||
      deco.active ||
      blurStyle != 0 ||
      (type != 'image' && picture != null) ||
      (type == 'text' && fx.active) ||
      (type == 'image' && (outline > 0 || photoFilter(this) != null));
  final Rect crop; // visible part of a photo, 0..1
  // text: edge thickness, letter gap, line gap (0 = normal), 0/1/2 = L/C/R
  final double outline, spacing, lineHeight;
  final int textAlign; // 3 = justify
  final bool underline, strike;
  final double wrap; // width of the text box, 0 = no box
  final TextFx fx; // more outlines, glow, 3D
  final Deco deco; // warp and pattern
  final double radius; // round corners of boxes and photos
  // one radius for each corner; empty = every corner uses [radius]
  final List<double> radii;

  int get cornerCount => type == 'poly' ? points.length : 4;

  /// Boxes: top left, top right, bottom right, bottom left. Polygons: by point.
  List<double> get cornerRadii => radii.length == cornerCount
      ? radii
      : List.filled(cornerCount, radius);

  bool get isRound => cornerRadii.any((v) => v > 0);

  /// The same shape with these corner radii.
  Shape withRadii(List<double> v) => v.every((x) => x == v.first)
      ? copy(radius: v.first)
      : copy(radii: v);

  /// The box [r] with this shape's corners; a mirrored canvas swaps them.
  RRect rounded(Rect r, {bool mirrorX = false, bool mirrorY = false}) {
    var v = radii.length == 4 ? radii : List.filled(4, radius);
    if (mirrorX) v = [v[1], v[0], v[3], v[2]];
    if (mirrorY) v = [v[3], v[2], v[1], v[0]];
    return RRect.fromRectAndCorners(r,
        topLeft: Radius.circular(v[0]),
        topRight: Radius.circular(v[1]),
        bottomRight: Radius.circular(v[2]),
        bottomLeft: Radius.circular(v[3]));
  }
  final String font;
  final bool italic;
  final double shadow, blur; // shadow distance and softness

  bool get hasShadow => shadow > 0 || blur > 0;
  final double shadowAngle, shadowDark; // degrees, and 0..1
  final Color shadowColor;
  Color get shadowInk => shadowColor.withValues(alpha: shadowDark);
  Offset get shadowOffset =>
      Offset.fromDirection(shadowAngle * math.pi / 180, shadow * math.sqrt2);
  final int blurStyle; // index in blurKinds, 0 = sharp
  final double blurAmount; // 1..100
  final Picture? picture; // only for type 'image'
  // only for type 'combo': the original shapes and how they are combined
  final List<Shape> kids;
  final int op;
  final Rect source;
  final String type, text;
  final List<Offset> points;
  final Color color, stroke;
  final Color? color2;
  final double width, angle, size, opacity;
  final int group;
  final bool closed, hidden, locked, bold;

  Shape copy(
          {List<Offset>? points,
          Color? color,
          Color? stroke,
          Color? color2,
          bool noGradient = false,
          String? text,
          String? name,
          String? groupName,
          int? sym,
          double? width,
          double? angle,
          double? size,
          double? opacity,
          int? group,
          bool? closed,
          List<int>? breaks,
          bool? hidden,
          bool? locked,
          bool? bold,
          String? font,
          bool? italic,
          double? shadow,
          double? blur,
          double? shadowAngle,
          double? shadowDark,
          Color? shadowColor,
          int? blurStyle,
          double? blurAmount,
          double? outline,
          TextFx? fx,
          Deco? deco,
          String? link,
          double? spacing,
          double? lineHeight,
          int? textAlign,
          bool? underline,
          bool? strike,
          double? wrap,
          double? radius,
          List<double>? radii,
          double? curve,
          List<Offset>? guide,
          double? slide,
          int? filter,
          double? bright,
          double? contrast,
          double? satur,
          double? exposure,
          double? warmth,
          double? tint,
          double? hue,
          double? washed,
          double? vignette,
          int? blend,
          double? turnColor,
          bool? radial,
          List<double>? hub,
          List<double>? over,
          int? fade,
          double? fadeAngle,
          double? fadeFrom,
          double? fadeTo,
          bool? fadeFlip,
          int? dash,
          int? join,
          List<double>? stops,
          int? cap,
          int? side,
          int? headA,
          int? headB,
          double? headSize,
          int? profile,
          Picture? picture,
          bool noPicture = false,
          Rect? crop}) =>
      Shape(type, points ?? this.points, color ?? this.color,
          stroke: stroke ?? this.stroke,
          color2: noGradient ? null : (color2 ?? this.color2),
          width: width ?? this.width,
          angle: angle ?? this.angle,
          size: size ?? this.size,
          opacity: opacity ?? this.opacity,
          group: group ?? this.group,
          closed: closed ?? this.closed,
          breaks: breaks ?? this.breaks,
          hidden: hidden ?? this.hidden,
          locked: locked ?? this.locked,
          bold: bold ?? this.bold,
          text: text ?? this.text,
          name: name ?? this.name,
          groupName: groupName ?? this.groupName,
          sym: sym ?? this.sym,
          kids: kids,
          op: op,
          source: source,
          picture: noPicture ? null : (picture ?? this.picture),
          curve: curve ?? this.curve,
          guide: guide ?? this.guide,
          slide: slide ?? this.slide,
          filter: filter ?? this.filter,
          bright: bright ?? this.bright,
          contrast: contrast ?? this.contrast,
          satur: satur ?? this.satur,
          exposure: exposure ?? this.exposure,
          warmth: warmth ?? this.warmth,
          tint: tint ?? this.tint,
          hue: hue ?? this.hue,
          washed: washed ?? this.washed,
          vignette: vignette ?? this.vignette,
          blend: blend ?? this.blend,
          turnColor: turnColor ?? this.turnColor,
          radial: radial ?? this.radial,
          hub: noGradient ? const [] : (hub ?? this.hub),
          over: noGradient ? const [] : (over ?? this.over),
          fade: fade ?? this.fade,
          fadeAngle: fadeAngle ?? this.fadeAngle,
          fadeFrom: fadeFrom ?? this.fadeFrom,
          fadeTo: fadeTo ?? this.fadeTo,
          fadeFlip: fadeFlip ?? this.fadeFlip,
          font: font ?? this.font,
          italic: italic ?? this.italic,
          shadow: shadow ?? this.shadow,
          blur: blur ?? this.blur,
          shadowAngle: shadowAngle ?? this.shadowAngle,
          shadowDark: shadowDark ?? this.shadowDark,
          shadowColor: shadowColor ?? this.shadowColor,
          blurStyle: blurStyle ?? this.blurStyle,
          blurAmount: blurAmount ?? this.blurAmount,
          outline: outline ?? this.outline,
          fx: fx ?? this.fx,
          deco: deco ?? this.deco,
          link: link ?? this.link,
          spacing: spacing ?? this.spacing,
          lineHeight: lineHeight ?? this.lineHeight,
          textAlign: textAlign ?? this.textAlign,
          underline: underline ?? this.underline,
          strike: strike ?? this.strike,
          wrap: wrap ?? this.wrap,
          radius: radius ?? this.radius,
          // a new radius for all corners replaces the separate ones
          radii: radii ?? (radius != null ? const [] : this.radii),
          dash: dash ?? this.dash,
          join: join ?? this.join,
          // a new plain colour replaces the old gradient stops
          stops: stops ??
              (color != null || color2 != null || noGradient
                  ? const []
                  : this.stops),
          cap: cap ?? this.cap,
          side: side ?? this.side,
          headA: headA ?? this.headA,
          headB: headB ?? this.headB,
          headSize: headSize ?? this.headSize,
          profile: profile ?? this.profile,
          crop: crop ?? this.crop);

  bool get isLine =>
      type == 'pencil' || type == 'line' || (type == 'pen' && !closed);

  Shader? get shader => color2 == null ? null : gradientIn(box);

  /// The text in pieces that differ in colour or letter room. It is only
  /// cut between whole letters, so joined Bangla letters stay joined.
  List<TextSpan> _spans(Paint? foreground, bool own) {
    final out = <TextSpan>[];
    var word = -1;
    var inWord = false;
    var buffer = '';
    (int?, double) look = (null, spacing);
    void flush() {
      if (buffer.isEmpty) return;
      final (colour, gap) = look;
      out.add(TextSpan(
          text: buffer,
          style: TextStyle(
              letterSpacing: gap,
              color: colour == null || foreground != null
                  ? null
                  : Color(colour),
              foreground: colour == null || foreground == null
                  ? null
                  : (Paint()..color = Color(colour)))));
      buffer = '';
    }

    var i = 0;
    for (final letter in lettersOf(text)) {
      final blank = letter.trim().isEmpty;
      if (!blank && !inWord) word++;
      inWord = !blank;
      final next = (
        own && !blank ? fx.words[word] : null,
        spacing + (fx.kern[i] ?? 0)
      );
      if (next != look) flush();
      look = next;
      buffer += letter;
      i++;
    }
    flush();
    return out;
  }

  /// [own]: words that have their own colour keep it.
  TextPainter _layout(Paint? foreground, {bool own = false}) {
    final pieces = fx.kern.isNotEmpty || (own && fx.words.isNotEmpty);
    return TextPainter(
        text: TextSpan(
            text: pieces ? null : text,
            children: pieces ? _spans(foreground, own) : null,
            style: TextStyle(
                color: foreground == null ? color : null,
                foreground: foreground,
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                fontStyle: italic ? FontStyle.italic : FontStyle.normal,
                fontFamily: font.isEmpty ? null : font,
                fontVariations: [FontVariation('wght', bold ? 700 : 400)],
                letterSpacing: spacing,
                height: lineHeight == 0 ? null : lineHeight,
                decoration: TextDecoration.combine([
                  if (underline) TextDecoration.underline,
                  if (strike) TextDecoration.lineThrough,
                ]),
                decorationColor: foreground?.color ?? color,
                fontSize: size)),
        textAlign: const [
          TextAlign.left,
          TextAlign.center,
          TextAlign.right,
          TextAlign.justify
        ][textAlign],
        textDirection: TextDirection.ltr,
      )..layout(
          minWidth: wrap, maxWidth: wrap > 0 ? wrap : double.infinity);
  }

  TextPainter get textPainter => _layout(null);

  /// The same letters, drawn with the given paint.
  TextPainter paintedWith(Paint paint) => _layout(paint);

  TextPainter get outlinePainter => _layout(Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = outline * 2
    ..color = stroke);

  /// The letters filled with a photo, a gradient or one colour.
  TextPainter fillPainter(Rect area) {
    final image = picture?.image;
    if (image != null) {
      final k = math.max(area.width / image.width, area.height / image.height);
      final x = area.center.dx - image.width * k / 2;
      final y = area.center.dy - image.height * k / 2;
      return _layout(own: true, Paint()
        ..colorFilter = photoFilter(this)
        ..shader = ImageShader(
            image,
            TileMode.clamp,
            TileMode.clamp,
            Float64List.fromList(
                [k, 0, 0, 0, 0, k, 0, 0, 0, 0, 1, 0, x, y, 0, 1])));
    }
    return _layout(
        color2 == null ? null : (Paint()..shader = gradientIn(area)),
        own: true);
  }

  late final Path path = _buildPath();

  /// Each part of a pen shape, as (first point, end) numbers.
  List<(int, int)> get parts {
    final starts = [0, ...breaks, points.length ~/ 3];
    return [
      for (var i = 0; i + 1 < starts.length; i++) (starts[i], starts[i + 1])
    ];
  }

  Path get worldPath {
    final c = box.center;
    final cos = math.cos(angle), sin = math.sin(angle);
    return _transform(path, cos, sin, -sin, cos,
        c.dx - cos * c.dx + sin * c.dy, c.dy - sin * c.dx - cos * c.dy);
  }

  /// How much a combined shape was resized after it was made.
  Offset get comboScale => Offset(
      (points[1].dx - points[0].dx) / math.max(1e-6, source.width),
      (points[1].dy - points[0].dy) / math.max(1e-6, source.height));

  /// Moves the parts of a combined or masked shape to where it is now.
  Float64List get mapping {
    final k = comboScale;
    return Float64List.fromList([
      k.dx, 0, 0, 0, //
      0, k.dy, 0, 0, //
      0, 0, 1, 0, //
      points[0].dx - source.left * k.dx,
      points[0].dy - source.top * k.dy, 0, 1
    ]);
  }

  bool get isContainer => type == 'combo' || type == 'clip';

  Path _buildPath() {
    if (isContainer) {
      // for a clipping mask the last part is the mask
      // cutting is slow, and moving does not change it: work it out once
      var done = _cuts[kids];
      if (type != 'clip' && (done == null || done.$1 != op)) {
        done = _cuts[kids] = (op, combinePaths(kids, op));
      }
      final base = type == 'clip' ? kids.last.worldPath : done!.$2;
      return base.transform(mapping);
    }
    final p = Path();
    if (bent) return p..addRect(bentBounds(this).shift(points[0]));
    if (type == 'text') return p..addRect(points[0] & textPainter.size);
    if (type == 'rect' || type == 'image') {
      return p..addRRect(rounded(Rect.fromPoints(points[0], points[1])));
    }
    if (type == 'oval') return p..addOval(Rect.fromPoints(points[0], points[1]));
    if (type == 'poly' && isRound) {
      final n = points.length;
      final round = cornerRadii;
      for (var i = 0; i < n; i++) {
        final v = points[i];
        Offset toward(Offset o) {
          final d = o - v;
          if (d.distance == 0) return v;
          return v + d / d.distance * math.min(round[i], d.distance / 2);
        }

        final a = toward(points[(i + n - 1) % n]);
        final b = toward(points[(i + 1) % n]);
        i == 0 ? p.moveTo(a.dx, a.dy) : p.lineTo(a.dx, a.dy);
        p.quadraticBezierTo(v.dx, v.dy, b.dx, b.dy);
      }
      return p..close();
    }
    if (type == 'pen') {
      void curve(Offset a, Offset b, Offset end) =>
          p.cubicTo(a.dx, a.dy, b.dx, b.dy, end.dx, end.dy);
      for (final (from, to) in parts) {
        final s = from * 3, e = to * 3;
        p.moveTo(points[s].dx, points[s].dy);
        for (var i = s + 3; i < e; i += 3) {
          curve(points[i - 1], points[i + 1], points[i]);
        }
        if (closed) {
          curve(points[e - 1], points[s + 1], points[s]);
          p.close();
        }
      }
      // a part inside another part is a hole
      if (breaks.isNotEmpty) p.fillType = PathFillType.evenOdd;
      return p;
    }
    p.moveTo(points[0].dx, points[0].dy);
    for (final q in points) {
      p.lineTo(q.dx, q.dy);
    }
    if (type == 'poly') p.close();
    return p;
  }

  Rect get box => path.getBounds();

  Rect get visual {
    final r = box;
    return _bounds(_corners(r).map((p) => turn(p, r.center, angle)));
  }

  bool hit(Offset p, double slack) =>
      !hidden &&
      !locked &&
      box.inflate(slack).contains(turn(p, box.center, -angle));

  Shape shift(Offset d) => copy(points: points.map((p) => p + d).toList());

  /// Resize while the local point [anchor] stays at the same place.
  Shape stretch(Offset anchor, double sx, double sy) {
    final Shape next;
    if (type == 'text') {
      final f = math.max(sx, sy);
      final newSize = math.max(8.0, size * f);
      final k = newSize / size;
      next = copy(
          size: newSize,
          outline: outline * k,
          fx: fx.scaled(k),
          deco: deco.copy(size: deco.size * k),
          spacing: spacing * k,
          wrap: wrap * k,
          guide: [for (final g in guide) g * k],
          points: [anchor + (points[0] - anchor) * k]);
    } else {
      next = copy(points: [
        for (final p in points)
          anchor +
              Offset((p.dx - anchor.dx) * sx, (p.dy - anchor.dy) * sy)
      ]);
      if (radii.length == 4 && (type == 'rect' || type == 'image')) {
        var v = radii;
        if (sx < 0) v = [v[1], v[0], v[3], v[2]];
        if (sy < 0) v = [v[3], v[2], v[1], v[0]];
        return _keepPlace(next.copy(radii: v), anchor);
      }
    }
    return _keepPlace(next, anchor);
  }

  Shape _keepPlace(Shape next, Offset anchor) {
    final fix = turn(anchor, box.center, angle) -
        turn(anchor, next.box.center, angle);
    return next.shift(fix);
  }

  /// Rotate the whole shape around [center].
  Shape spin(Offset center, double a) {
    final c = box.center;
    return shift(turn(c, center, a) - c).copy(angle: angle + a);
  }

  Shape flip(Offset center, bool horizontal) {
    Offset mirror(Offset p) => horizontal
        ? Offset(2 * center.dx - p.dx, p.dy)
        : Offset(p.dx, 2 * center.dy - p.dy);
    final c = box.center;
    if (type == 'text') return shift(mirror(c) - c).copy(angle: -angle);
    // box corners are named by where they are, so mirroring swaps them
    List<double>? swapped;
    if (radii.length == 4 && (type == 'rect' || type == 'image')) {
      final v = radii;
      swapped = horizontal
          ? [v[1], v[0], v[3], v[2]]
          : [v[3], v[2], v[1], v[0]];
    }
    return copy(
        points: points.map(mirror).toList(),
        angle: -angle,
        radii: swapped,
        fadeAngle: (horizontal ? 180 - fadeAngle : -fadeAngle) % 360);
  }

  /// Break a combined shape back into its parts.
  List<Shape> release() {
    final k = comboScale;
    final middle = (points[0] + points[1]) / 2;
    return [
      // the box of a merged layer is not one of the person's shapes
      for (var kid in type == 'clip' && op == 9
          ? kids.take(kids.length - 1)
          : kids)
        () {
          final from = kid.box.center - source.center;
          final to = middle + Offset(from.dx * k.dx, from.dy * k.dy);
          if (k.dx < 0) kid = kid.flip(kid.box.center, true);
          if (k.dy < 0) kid = kid.flip(kid.box.center, false);
          final tall = type == 'clip' && op == 9 && kid.type == 'text'
              ? k.dx.abs()
              : k.dy.abs();
          final sized = kid.stretch(kid.box.center, k.dx.abs(), tall);
          return sized
              .shift(to - sized.box.center)
              .spin(middle, angle)
              .copy(group: 0);
        }()
    ];
  }

  bool get hasNodes =>
      !const ['text', 'pencil', 'combo', 'clip', 'image'].contains(type);

  /// [chosen]: in outlined letters only this point shows its handles.
  int nodeAt(Offset world, double slack,
      [int chosen = -1, bool onlyChosen = false]) {
    if (!hasNodes) return -1;
    final p = turn(world, box.center, -angle);
    // the nearest one wins, not the first one in the list
    var best = -1;
    var near = slack;
    for (var i = 0; i < points.length; i++) {
      if (type == 'pen' && i % 3 != 0) continue;
      final away = (points[i] - p).distance;
      if (away < near) {
        near = away;
        best = i;
      }
    }
    if (type != 'pen') return best;
    for (var i = 0; i < points.length; i++) {
      if (i % 3 == 0 ||
          ((breaks.isNotEmpty || onlyChosen) && i ~/ 3 != chosen)) {
        continue;
      }
      final away = (points[i] - p).distance;
      if (away < near) {
        near = away;
        best = i;
      }
    }
    return best;
  }

  /// Where a point is on the page.
  Offset nodePlace(int i) => turn(points[i], box.center, angle);

  /// [link]: how the other handle follows. 'free' it stays, 'smooth' it
  /// stays in line and keeps its length, 'mirror' it copies this one.
  Shape moveNode(int i, Offset world, [String link = 'free']) {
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
      final other = i % 3 == 1 ? i + 1 : i - 1;
      final a = list[i] - anchor, b = list[other] - anchor;
      list[i] = local;
      if (breaks.isEmpty) {
        final d = local - anchor;
        if (link == 'mirror') {
          list[other] = anchor - d;
        } else if (link == 'smooth' && d.distance > 0) {
          list[other] = anchor - d / d.distance * b.distance;
        }
      } else {
        // outlined letters: corners stay corners, smooth points stay smooth
        final smooth = a.dx * b.dx + a.dy * b.dy <
            -0.94 * a.distance * b.distance;
        final d = local - anchor;
        if (smooth && d.distance > 0) {
          list[other] = anchor - d / d.distance * b.distance;
        }
      }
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
        if (breaks.isNotEmpty) 'bk': breaks,
        if (color2 != null) 'c2': color2!.toARGB32(),
        'o': opacity,
        'g': group,
        'h': hidden,
        'l': locked,
        'b': bold,
        'fn': font,
        if (name.isNotEmpty) 'nm': name,
        if (groupName.isNotEmpty) 'gn': groupName,
        'i': italic,
        'sh': shadow,
        'bl': blur,
        if (shadowAngle != 45) 'sha': shadowAngle,
        if (shadowDark != 0.45) 'shd': shadowDark,
        if (shadowColor.toARGB32() != 0xFF000000)
          'shc': shadowColor.toARGB32(),
        if (blurStyle != 0) ...{'bs': blurStyle, 'ba': blurAmount},
        'ol': outline,
        if (fx.active) 'fx': fx.toJson(),
        if (deco.active) 'de': deco.toJson(),
        'ls': spacing,
        'lh': lineHeight,
        'al': textAlign,
        'un': underline,
        'sk': strike,
        'wr': wrap,
        'rd': radius,
        if (radii.isNotEmpty) 'rs': radii,
        'ds': dash,
        'jn': join,
        'gs': stops,
        'cp': cap,
        'sd': side,
        'ha': headA,
        'hb': headB,
        'hs': headSize,
        'pf': profile,
        if (sym != 0) 'sy': sym,
        if (link.isNotEmpty) 'ln': link,
        'cv': curve,
        'sl': slide,
        'fi': filter,
        'br': bright,
        'ct': contrast,
        'st': satur,
        if (exposure != 0) 'ex': exposure,
        if (warmth != 0) 'wm': warmth,
        if (tint != 0) 'tn': tint,
        if (hue != 0) 'hu': hue,
        if (washed != 0) 'ws': washed,
        if (vignette != 0) 'vg': vignette,
        'bm': blend,
        'gt': turnColor,
        'gr': radial,
        if (hub.isNotEmpty) 'gh': hub,
        if (over.isNotEmpty) 'g2': over,
        if (fade != 0) ...{
          'fd': fade,
          'fda': fadeAngle,
          'fdf': fadeFrom,
          'fdt': fadeTo,
          'fdr': fadeFlip,
        },
        'gd': [for (final g in guide) ...[g.dx, g.dy]],
        if (picture != null) 'img': picture!.data,
        if (crop != const Rect.fromLTRB(0, 0, 1, 1))
          'cr': [crop.left, crop.top, crop.right, crop.bottom],
        if (isContainer) ...{
          'ch': [for (final k in kids) k.toJson()],
          'op': op,
          'sf': [source.left, source.top, source.right, source.bottom],
        },
        'p': [for (final q in points) ...[q.dx, q.dy]],
      };

  static Shape fromJson(dynamic j, [Map<String, Picture>? pictures]) {
    final n = (j['p'] as List).map((v) => (v as num).toDouble()).toList();
    final pencil = j['t'] == 'pencil';
    return Shape(
      j['t'],
      [for (var i = 0; i < n.length; i += 2) Offset(n[i], n[i + 1])],
      Color(j['c']),
      stroke: Color(j['k'] ?? (pencil ? j['c'] : 0xFF000000)),
      width: (j['w'] as num?)?.toDouble() ?? (pencil ? 8 : 3),
      text: j['x'] ?? '',
      name: j['nm'] ?? '',
      groupName: j['gn'] ?? '',
      angle: (j['a'] as num?)?.toDouble() ?? 0,
      size: (j['f'] as num?)?.toDouble() ?? 80,
      closed: j['z'] ?? false,
      breaks: [for (final v in j['bk'] ?? []) v as int],
      color2: j['c2'] == null ? null : Color(j['c2']),
      opacity: (j['o'] as num?)?.toDouble() ?? 1,
      group: j['g'] ?? 0,
      hidden: j['h'] ?? false,
      locked: j['l'] ?? false,
      bold: j['b'] ?? false,
      font: j['fn'] ?? '',
      italic: j['i'] ?? false,
      shadow: (j['sh'] as num?)?.toDouble() ?? 0,
      blur: (j['bl'] as num?)?.toDouble() ?? 0,
      shadowAngle: (j['sha'] as num?)?.toDouble() ?? 45,
      shadowDark: (j['shd'] as num?)?.toDouble() ?? 0.45,
      shadowColor: Color(j['shc'] ?? 0xFF000000),
      blurStyle: j['bs'] ?? 0,
      blurAmount: (j['ba'] as num?)?.toDouble() ?? 40,
      outline: (j['ol'] as num?)?.toDouble() ?? 0,
      fx: TextFx.fromJson(j['fx']),
      deco: Deco.fromJson(j['de']),
      spacing: (j['ls'] as num?)?.toDouble() ?? 0,
      lineHeight: (j['lh'] as num?)?.toDouble() ?? 0,
      textAlign: j['al'] ?? 0,
      underline: j['un'] ?? false,
      // 'st' once held both this and the photo colour, which overwrote it
      strike: j['sk'] == true || j['st'] == true,
      wrap: (j['wr'] as num?)?.toDouble() ?? 0,
      dash: j['ds'] is int ? j['ds'] : (j['ds'] == true ? 1 : 0),
      join: j['jn'] ?? 0,
      stops: [for (final v in j['gs'] ?? []) (v as num).toDouble()],
      cap: j['cp'] ?? 0,
      side: j['sd'] ?? 0,
      headA: j['ha'] ?? 0,
      headB: j['hb'] ?? 0,
      headSize: (j['hs'] as num?)?.toDouble() ?? 1,
      profile: j['pf'] ?? 0,
      sym: j['sy'] ?? 0,
      link: j['ln'] ?? '',
      radius: (j['rd'] as num?)?.toDouble() ?? 0,
      radii: [for (final v in j['rs'] ?? []) (v as num).toDouble()],
      picture: pictures?[j['img']],
      curve: (j['cv'] as num?)?.toDouble() ?? 0,
      slide: (j['sl'] as num?)?.toDouble() ?? 0,
      filter: j['fi'] ?? 0,
      bright: (j['br'] as num?)?.toDouble() ?? 0,
      contrast: (j['ct'] as num?)?.toDouble() ?? 0,
      satur: j['st'] is num ? (j['st'] as num).toDouble() : 0,
      exposure: (j['ex'] as num?)?.toDouble() ?? 0,
      warmth: (j['wm'] as num?)?.toDouble() ?? 0,
      tint: (j['tn'] as num?)?.toDouble() ?? 0,
      hue: (j['hu'] as num?)?.toDouble() ?? 0,
      washed: (j['ws'] as num?)?.toDouble() ?? 0,
      vignette: (j['vg'] as num?)?.toDouble() ?? 0,
      blend: j['bm'] ?? 0,
      turnColor: (j['gt'] as num?)?.toDouble() ?? 0,
      radial: j['gr'] ?? false,
      hub: [for (final v in j['gh'] ?? []) (v as num).toDouble()],
      over: [for (final v in j['g2'] ?? []) (v as num).toDouble()],
      fade: j['fd'] ?? 0,
      fadeAngle: (j['fda'] as num?)?.toDouble() ?? 90,
      fadeFrom: (j['fdf'] as num?)?.toDouble() ?? 0,
      fadeTo: (j['fdt'] as num?)?.toDouble() ?? 1,
      fadeFlip: j['fdr'] ?? false,
      guide: [
        for (var i = 0; i < ((j['gd'] as List?)?.length ?? 0); i += 2)
          Offset((j['gd'][i] as num).toDouble(),
              (j['gd'][i + 1] as num).toDouble())
      ],
      kids: [for (final k in j['ch'] ?? []) Shape.fromJson(k, pictures)],
      crop: j['cr'] == null
          ? const Rect.fromLTRB(0, 0, 1, 1)
          : Rect.fromLTRB(
              (j['cr'][0] as num).toDouble(),
              (j['cr'][1] as num).toDouble(),
              (j['cr'][2] as num).toDouble(),
              (j['cr'][3] as num).toDouble()),
      op: j['op'] ?? 0,
      source: j['sf'] == null
          ? Rect.zero
          : Rect.fromLTRB(
              (j['sf'][0] as num).toDouble(),
              (j['sf'][1] as num).toDouble(),
              (j['sf'][2] as num).toDouble(),
              (j['sf'][3] as num).toDouble()),
    );
  }
}

class Doc {
  Doc(this.id, this.w, this.h, this.time, this.shapes, {this.clear = false});
  final bool clear; // no white page behind the objects
  final String id;
  final double w, h;
  final int time;
  final List<Shape> shapes;
}

/// Older copies are added one after another (see keepVersion).
Future<void> _versionQueue = Future.value();

String? _withVersion((String?, String, int, String) a) =>
    addVersion(a.$1, a.$2, a.$3, a.$4);

/// Saved designs that could not be read the last time.
int damagedDocs = 0;

Future<List<Doc>> loadDocs() async {
  try {
    await loadMyFonts();
  } catch (_) {
    // a broken font must not hide the designs
  }
  final prefs = await Store.getInstance();
  final docs = <Doc>[];
  var bad = 0;
  for (final key in prefs.getKeys().where((k) => k.startsWith('doc_'))) {
    try {
      // photos are opened later, only where they are seen
      docs.add(await readDoc(key.substring(4), prefs.getString(key)!,
          photos: false));
    } catch (_) {
      // one damaged design must not hide the others; it stays stored
      bad++;
    }
  }
  damagedDocs = bad;
  docs.sort((a, b) => b.time.compareTo(a.time));
  return docs;
}

/// The photo data of these shapes and of the shapes inside them.
Iterable<String> picturesIn(List<Shape> shapes) sync* {
  for (final s in shapes) {
    final picture = s.picture;
    if (picture != null) yield picture.data;
    yield* picturesIn(s.kids);
  }
}

Future<Doc> readDoc(String id, String text, {bool photos = true}) async {
  final j = jsonDecode(text);
  final pictures = <String, Picture>{};
  Future<void> decode(List list) async {
    for (final s in list) {
      final data = s['img'] as String?;
      if (data != null) {
        pictures[data] =
            photos ? await Picture.load(data) : Picture.later(data);
      }
      await decode(s['ch'] ?? []);
    }
  }

  await decode(j['s']);
  return Doc(
    id,
    (j['w'] as num).toDouble(),
    (j['h'] as num).toDouble(),
    j['time'],
    [for (final s in j['s'] as List) Shape.fromJson(s, pictures)],
    clear: j['t'] == true,
  );
}

/// Deleted designs go to the recycle bin (see bin.dart).
Future<bool> deleteDoc(String id) => moveToBin(id);

const _shapeTools = {
  'rect': (Icons.crop_square, 'Box'),
  'oval': (Icons.circle_outlined, 'Circle'),
  'line': (Icons.horizontal_rule, 'Line'),
  'triangle': (Icons.change_history, 'Triangle'),
  'polygon': (Icons.hexagon_outlined, 'Polygon'),
  'star': (Icons.star_outline, 'Star'),
  'arrow': (Icons.arrow_right_alt, 'Arrow'),
  'brush': (Icons.brush, 'Brush'),
};

/// Dash and gap lengths, counted in line widths.
const linePatterns = [
  <double>[],
  [2.5, 2.5],
  [5.0, 2.5],
  [0.01, 2.0],
  [4.0, 2.0, 0.01, 2.0],
];

/// The same line, cut into pieces.
Path _dashed(Path path, double w, int style) {
  final parts = linePatterns[style];
  final out = Path();
  for (final m in path.computeMetrics()) {
    var d = 0.0;
    for (var k = 0; d < m.length; k += 2) {
      final on = parts[k % parts.length] * w;
      out.addPath(
          m.extractPath(d, math.min(d + on, m.length)), Offset.zero);
      d += on + parts[(k + 1) % parts.length] * w;
    }
  }
  return out;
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
  late List<Shape> shapes = [...?widget.doc?.shapes];
  List<Shape> before = [];
  final undoList = <List<Shape>>[];
  final redoList = <List<Shape>>[];

  String tool = 'select';
  String shapeTool = 'rect';
  int sides = 6, tips = 5;
  double starInner = 0.45; // how far in a star's notches go
  bool grid = look.grid, mirror = false;
  double get cell => widget.width / 20;
  Offset onGrid(Offset p) => Offset(
      (p.dx / cell).round() * cell, (p.dy / cell).round() * cell);
  Set<int> picked = {};
  final kept = <Shape, (double, ui.Picture)>{};
  Offset grab = Offset.zero; // from the finger to the point being dragged
  bool many = false;
  int isolated = 0; // the group being worked inside, 0 = none
  bool safeArea = false; // YouTube guides, only on screen
  bool viewRgb = false; // CMYK preview: tapped to see the RGB colours

  /// 0 again as soon as that group is gone.
  int get inside =>
      isolated != 0 && shapes.any((s) => s.group == isolated) ? isolated : 0;
  bool nodeMode = false;
  int chosenPoint = -1; // the anchor last touched in point editing
  bool shift = false; // keep ratio / straight
  bool alt = false; // from center / drag a copy
  Set<int> dragSet = {};
  Set<int> unpick = {}; // let go on a tap, kept on a drag (Multi)
  int picking = -1; // eyedropper: which part gets the colour
  int dropStop = -1; // eyedropper: the gradient colour it fills, -1 = none
  int gradLayer = 0; // gradient being edited: 0 bottom, 1.. the ones on top

  Shape layerOf(Shape x) => gradLayer > 0 && x.hasOver
      ? x.uppers[math.min(gradLayer, x.uppers.length) - 1]
      : x;

  Shape onLayer(Shape x, Shape Function(Shape) change) {
    // one shape with no top layer: the tools work on the only one it has
    if (gradLayer == 0 || (picked.length == 1 && !x.hasOver)) return change(x);
    final n = picked.length == 1
        ? math.min(gradLayer, x.uppers.length)
        : gradLayer;
    return n <= x.uppers.length ? x.withLayer(n, change(x.uppers[n - 1])) : x;
  }

  // style for new shapes
  Color fill = Colors.blue;
  Color stroke = Colors.black;
  Color? fill2;
  double lineWidth = 6;
  double opacity = 1;
  int lineStyle = 0, lineJoin = 0;
  bool direct = false; // Direct Select: edit single points
  double cornerFrom = 0;
  int moveTab = 0, nudgeStep = 10;

  // view (zoom and move)
  double zoom = 1;
  Offset pan = Offset.zero;
  Size? viewSize;

  // touch
  final fingers = <int, Offset>{};
  // a quick tap with two fingers is Undo, with three Redo
  final landed = <int, Offset>{}; // where each finger came down
  Duration tapAt = Duration.zero;
  int mostFingers = 0;
  bool wandered = false; // some finger moved, so it is not a tap

  int spokes = 0; // radial symmetry: 0 = off, else copies around the middle
  int gradAt = -1; // the shape whose gradient handles are shown
  static Shape? styleClip; // the style taken by "Copy style"

  bool get gradOn =>
      tool == 'select' &&
      picked.length == 1 &&
      picked.first == gradAt &&
      shapes[gradAt].color2 != null &&
      !shapes[gradAt].locked;
  bool pinching = false;
  bool moved = false;
  String drag = '';
  Offset downAt = Offset.zero;
  Offset start = Offset.zero;
  int penIndex = -1;
  int penBefore = -1;
  int node = -1;
  int handle = -1;
  bool closing = false;
  String penMode = 'draw'; // draw, move, add, delete, curve, join, cut
  bool autoJoin = true;
  String handleLink = 'free'; // free, smooth, mirror
  (int, int) linkedPoint = (-1, -1); // the point [handleLink] belongs to
  // while a photo is being traced, new paths are not filled over it
  bool get outlineOnly => shapes.any((s) => s.name == 'Reference');
  Offset? loupe; // where the finger is, for the magnifier
  (Shape, bool)? joinFrom; // the first end tapped with Join
  (Shape, bool)? joinBefore;
  double? guideX, guideY; // where the moving shape is snapping
  List<double> vGuides = [], hGuides = []; // lines pulled from the ruler
  List<double> oldV = [], oldH = [];
  List<(Offset, Offset)> gaps = []; // measured distances shown on screen
  double? turnShown; // angle shown while rotating

  void clearGuides() {
    guideX = guideY = null;
    gaps = [];
    turnShown = null;
  }

  /// Safe areas that are showing now.
  List<Rect> get safeRects {
    final w = widget.width.toDouble(), h = widget.height.toDouble();
    final page = Rect.fromLTWH(0, 0, w, h);
    return [
      if (safeArea) Rect.fromLTRB(w * 0.05, h * 0.05, w * 0.95, h * 0.95),
      if (look.marks) page.deflate(math.min(bleedPx, page.shortestSide / 4)),
    ];
  }

  /// The nearest real point (corner, line end, anchor) of another shape.
  Offset? pointSnap(Offset at, Set<int> skip) {
    if (!look.smart) return null;
    var best = 14 / zoom;
    Offset? met;
    for (var i = 0; i < before.length; i++) {
      final x = before[i];
      if (x.hidden || skip.contains(i) || x.points.length > 300) continue;
      if (!const ['rect', 'poly', 'line', 'pen'].contains(x.type)) continue;
      final c = x.box.center;
      final list = x.type == 'rect' ? _corners(x.box) : x.points;
      for (var k = 0; k < list.length; k += x.type == 'pen' ? 3 : 1) {
        final q = turn(list[k], c, x.angle);
        if ((q - at).distance < best) {
          best = (q - at).distance;
          met = q;
        }
      }
    }
    return met;
  }

  static Rect _flip(Rect r) => Rect.fromLTRB(r.top, r.left, r.bottom, r.right);

  /// Shapes in the same row as [m], from left to right.
  List<Rect> rowOf(Rect m, List<Rect> others) => [
        for (final o in others)
          if (o.top < m.bottom && o.bottom > m.top && !o.contains(m.center)) o
      ]..sort((a, b) => a.left.compareTo(b.left));

  /// Equal spacing across: how far to move, and the two shapes copied.
  (double, (Rect, Rect)?) spacing(Rect m, List<Rect> row) {
    var best = 8 / zoom;
    var move = 0.0;
    (Rect, Rect)? met;
    for (var i = 0; i + 1 < row.length; i++) {
      final a = row[i], b = row[i + 1];
      final g = b.left - a.right;
      if (g <= 0) continue;
      for (final left in [
        b.right + g,
        a.left - g - m.width,
        if (g >= m.width) a.right + (g - m.width) / 2,
      ]) {
        if ((left - m.left).abs() < best) {
          best = (left - m.left).abs();
          move = left - m.left;
          met = (a, b);
        }
      }
    }
    return (move, met);
  }

  /// Distance lines from [m] to its neighbours (or the page) on both sides.
  List<(Offset, Offset)> distances(Rect m, List<Rect> row, double end) {
    Rect? a, b;
    for (final o in row) {
      if (o.right <= m.left + 0.5 && (a == null || o.right > a.right)) a = o;
      if (o.left >= m.right - 0.5 && (b == null || o.left < b.left)) b = o;
    }
    final y = m.center.dy;
    final from = a?.right ?? 0.0, to = b?.left ?? end;
    return [
      if (m.left - from > 0.5) (Offset(from, y), Offset(m.left, y)),
      if (to - m.right > 0.5) (Offset(m.right, y), Offset(to, y)),
    ];
  }

  (Offset, Offset) gapLine((Rect, Rect) pair) {
    final (a, b) = pair;
    final y = (math.max(a.top, b.top) + math.min(a.bottom, b.bottom)) / 2;
    return (Offset(a.right, y), Offset(b.left, y));
  }

  @override
  void initState() {
    super.initState();
    // leaving the app with a pop-up open must not lose what is set in it
    _leaving = AppLifecycleListener(onInactive: saveIfChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => remindBackup());
    if (widget.doc != null) keepVersion('Opened');
    Store.getInstance().then((prefs) {
      final keys = pageKeys(prefs);
      if (keys.length < 2 || !mounted) return;
      setState(() {
        pages = keys;
        viewSize = null; // the tabs take room: fit the page again
      });
    });
    if (look.proof) {
      Proof.load().then((_) {
        if (mounted) setState(() {});
      });
    }
    Store.getInstance().then((prefs) {
      final data = prefs.getString('guides_$id');
      if (data == null || !mounted) return;
      final j = jsonDecode(data);
      List<double> read(List list) =>
          [for (final v in list) (v as num).toDouble()];
      setState(() {
        vGuides = read(j[0]);
        hGuides = read(j[1]);
      });
    });
  }

  @override
  void dispose() {
    _leaving.dispose();
    super.dispose();
  }

  late final AppLifecycleListener _leaving;
  // what was last written, to know if anything is still unsaved
  late List<Shape> _written = [...?widget.doc?.shapes];
  // the page as it was before a preview that is not yet applied
  List<Shape>? _beforePreview;

  /// Writes the page if it differs from what was last written. A preview that
  /// still waits for Apply is left out.
  void saveIfChanged() {
    final now = _beforePreview ?? shapes;
    if (!listEquals(now, _written)) save(now);
  }

  Future<void> saveGuides() async {
    final prefs = await Store.getInstance();
    await prefs.setString('guides_$id', jsonEncode([vGuides, hGuides]));
  }

  bool guideDown() {
    if (!ruler) return false;
    oldV = [...vGuides];
    oldH = [...hGuides];
    if (downAt.dx < 20 || downAt.dy < 20) {
      if (downAt.dx < 20 && downAt.dy < 20) return false;
      final upright = downAt.dx < 20;
      final list = upright ? vGuides : hGuides;
      list.add(upright ? start.dx : start.dy);
      node = list.length - 1;
      drag = upright ? 'vguide' : 'hguide';
      return true;
    }
    if (tool != 'select' || shapes.any((s) => s.hit(start, 10 / zoom))) {
      return false;
    }
    final v = vGuides.indexWhere((g) => (g - start.dx).abs() < 12 / zoom);
    final h = hGuides.indexWhere((g) => (g - start.dy).abs() < 12 / zoom);
    if (v == -1 && h == -1) return false;
    node = v != -1 ? v : h;
    drag = v != -1 ? 'vguide' : 'hguide';
    return true;
  }

  /// Nearest snap: how far to move, and the line that was met.
  (double, double?) snapTo(List<double> mine, List<double> lines,
      {double reach = 8}) {
    var best = reach / zoom;
    var move = 0.0;
    double? met;
    for (final line in lines) {
      for (final m in mine) {
        if ((line - m).abs() < best) {
          best = (line - m).abs();
          move = line - m;
          met = line;
        }
      }
    }
    return (move, met);
  }
  bool ruler = look.ruler;

  Offset toCanvas(Offset screen) => (screen - pan) / zoom;

  void fit(Size size) {
    zoom = math.min(
        (size.width - 32) / widget.width, (size.height - 32) / widget.height);
    pan = Offset((size.width - widget.width * zoom) / 2,
        (size.height - widget.height * zoom) / 2);
  }

  bool get clear => widget.doc?.clear ?? false;

  String encodeDoc([List<Shape>? list]) => jsonEncode({
        'w': widget.width,
        'h': widget.height,
        'time': DateTime.now().millisecondsSinceEpoch,
        if (clear) 't': true,
        's': [for (final s in list ?? shapes) s.toJson()],
      });

  Future<void> save([List<Shape>? list]) async {
    if (_deleted) return;
    _written = [...list ?? shapes];
    final data = encodeDoc(list);
    final prefs = await Store.getInstance();
    if (!await prefs.setString('doc_$id', data) && mounted) {
      message(both('Not saved! Free some phone storage',
          'সেভ হয়নি! ফোনের জায়গা খালি করুন'));
    }
    // a copy every few minutes of work (see Settings)
    if (DateTime.now().difference(lastVersion).inMinutes >= look.versionMinutes) {
      await keepVersion('Auto');
    }
  }

  DateTime lastVersion = DateTime.now();

  Future<void> keepVersion(String label) async {
    if (_deleted) return;
    lastVersion = DateTime.now();
    final data = encodeDoc();
    final prefs = await Store.getInstance();
    if (label == 'Opened' && !prefs.containsKey('doc_$id')) return;
    final key = 'ver_$id';
    final now = lastVersion.millisecondsSinceEpoch;
    // one at a time, so that two copies never replace each other
    final job = _versionQueue.then((_) async {
      // the heavy work is done away from the screen
      final next = await compute(
          _withVersion, (await prefs.read(key), data, now, label));
      if (next != null) await prefs.setString(key, next);
    });
    _versionQueue = job.catchError((Object _) {});
    await job;
  }

  Future<void> versionSheet() async {
    final prefs = await Store.getInstance();
    Future<List<(Map<String, dynamic>, Doc)>> load() async => [
          for (final v in readVersions(await prefs.read('ver_$id')))
            (v, await readDoc(id, v['d'] as String))
        ];
    var list = await load();
    if (!mounted) return;

    String when(int time) {
      final t = DateTime.fromMillisecondsSinceEpoch(time);
      String two(int n) => '$n'.padLeft(2, '0');
      return '${two(t.day)}/${two(t.month)}  ${two(t.hour)}:${two(t.minute)}';
    }

    await sheet((c, setSheet) {
      return ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.bookmark_add_outlined),
            title: Text(tr('Save version now')),
            onTap: () async {
              await keepVersion('Saved');
              list = await load();
              if (c.mounted) setSheet(() {});
            },
          ),
          if (list.isEmpty)
            ListTile(title: Text(tr('No versions yet'))),
          for (final (v, doc) in list)
            ListTile(
              leading: SizedBox(
                width: 56,
                height: 56,
                child: FittedBox(
                  child: SizedBox(
                    width: doc.w,
                    height: doc.h,
                    child: CustomPaint(painter: ArtPainter(doc.shapes, -1)),
                  ),
                ),
              ),
              title: Text(when(v['t'] as int)),
              subtitle: Text('${v['n']}'),
              trailing: Text(tr('Restore')),
              onTap: () async {
                Navigator.pop(c);
                // the work of now is kept too, so nothing is lost
                await keepVersion('Before restore');
                if (!mounted) return;
                change([...doc.shapes]);
                setState(() {
                  picked = {};
                  nodeMode = false;
                });
                message('Restored. Undo brings the old one back');
              },
            ),
        ],
      );
    });
  }

  void exportSheet() {
    final doc = Doc(id, widget.width, widget.height, 0, [...shapes],
        clear: clear);
    final chosen = [
      for (final i in picked.toList()..sort())
        if (!shapes[i].hidden) shapes[i]
    ];
    sheet(
        (c, _) => ExportPanel(doc, chosen, (note) {
              Navigator.pop(c);
              message(note);
            }));
  }

  void commit(List<Shape> old) {
    if (identical(old, shapes)) return;
    undoList.add(old);
    if (undoList.length > 100) undoList.removeAt(0);
    redoList.clear();
    save();
  }

  void change(List<Shape> next) {
    final old = shapes;
    setState(() {
      shapes = next;
      penIndex = -1;
      commit(old);
    });
  }

  void history(List<List<Shape>> from, List<List<Shape>> to) {
    if (from.isEmpty || fingers.isNotEmpty) return;
    setState(() {
      to.add(shapes);
      shapes = from.removeLast();
      picked = {};
      if (!(tool == 'pen' &&
          penIndex >= 0 &&
          penIndex < shapes.length &&
          shapes[penIndex].type == 'pen' &&
          openLine(shapes[penIndex]))) {
        penIndex = -1;
      }
      nodeMode = false;
      gradAt = -1;
    });
    save();
  }

  void map(Shape Function(Shape) action) {
    if (picked.isEmpty) return;
    final next = [...shapes];
    for (final i in picked) {
      next[i] = action(next[i]);
    }
    shapes = next;
  }

  void edit(Shape Function(Shape) action) {
    if (picked.isEmpty) return;
    final old = shapes;
    setState(() {
      map(action);
      commit(old);
    });
  }

  Set<int> groupOf(int i) {
    final g = shapes[i].group;
    if (g == 0 || g == inside) return {i};
    return {
      for (var j = 0; j < shapes.length; j++)
        if (shapes[j].group == g) j
    };
  }

  /// Selection box: its rectangle and rotation.
  (Rect, double) get frame {
    if (picked.length == 1) {
      final s = shapes[picked.first];
      return (s.box, s.angle);
    }
    return (
      picked
          .map((i) => shapes[i].visual)
          .reduce((a, b) => a.expandToInclude(b)),
      0
    );
  }

  /// 4 corners + 1 rotate handle, in canvas coordinates.
  List<Offset> get handles {
    final (r, a) = frame;
    return [
      for (final p in [..._corners(r), r.topCenter - Offset(0, 36 / zoom)])
        turn(p, r.center, a)
    ];
  }

  /// Handles in the middle of the sides: (0 top, 1 right, 2 bottom, 3 left).
  /// They stretch one way only. Very small things do not get them.
  List<(int, Offset)> get sideSpots {
    if (picked.isEmpty || nodeMode || gradOn) return [];
    final (r, a) = frame;
    final wide = r.width * zoom, high = r.height * zoom;
    final spots = [
      if (wide >= 70 && high >= 30) ...[
        (0, r.topCenter),
        (2, r.bottomCenter)
      ],
      if (high >= 70 && wide >= 30) ...[
        (1, r.centerRight),
        (3, r.centerLeft)
      ],
    ];
    return [for (final (side, p) in spots) (side, turn(p, r.center, a))];
  }

  /// Text has only one size. To be stretched it goes into a box of its own
  /// (the same kind as a merged layer), and Unmerge gives the text back.
  Shape stretchable(Shape x) {
    if (x.type != 'text') return x;
    final flat = x.copy(angle: 0, group: 0);
    final r = flat.box.inflate(x.width +
        x.outline +
        x.shadow * 1.42 +
        x.blur * 2 +
        x.fx.spread +
        x.size * 0.12);
    return Shape('clip', [r.topLeft, r.bottomRight], Colors.white,
        width: 0,
        op: mergedOp,
        angle: x.angle,
        group: x.group,
        name: x.name.isEmpty ? x.text.split('\n').first : x.name,
        kids: [
          flat,
          Shape('rect', [r.topLeft, r.bottomRight], Colors.white, width: 0)
        ],
        source: r);
  }

  void stretchSide(Offset p) {
    final list = before;
    final single = picked.length == 1;
    final (r, a) = single
        ? (list[picked.first].box, list[picked.first].angle)
        : (
            picked
                .map((i) => list[i].visual)
                .reduce((x, y) => x.expandToInclude(y)),
            0.0
          );
    final upDown = handle == 0 || handle == 2;
    final edge = [r.top, r.right, r.bottom, r.left][handle];
    // the other side stays; with Alt the middle stays
    final stay = alt
        ? (upDown ? r.center.dy : r.center.dx)
        : [r.bottom, r.left, r.top, r.right][handle];
    var local = turn(p, r.center, -a);
    clearGuides();
    if (a.abs() < 0.001) {
      final (d, line) = snapTo(
          [upDown ? local.dy : local.dx], snapLines(!upDown, picked));
      if (upDown) {
        guideY = line;
        local += Offset(0, d);
      } else {
        guideX = line;
        local += Offset(d, 0);
      }
    }
    final was = edge - stay;
    final f = was.abs() < 1
        ? 1.0
        : math.max(0.05, ((upDown ? local.dy : local.dx) - stay) / was);
    if ((f - 1).abs() < 0.002) {
      shapes = [...list];
      return;
    }
    final sx = upDown ? 1.0 : f, sy = upDown ? f : 1.0;
    final anchor =
        upDown ? Offset(r.center.dx, stay) : Offset(stay, r.center.dy);
    shapes = [...list];
    for (final i in picked) {
      final x = stretchable(list[i]);
      if (single) {
        shapes[i] = x.stretch(anchor, sx, sy);
      } else {
        // a part lying on its side stretches along its own other direction
        final lying = math.sin(x.angle).abs() > 0.7;
        final c = x.box.center;
        final to = anchor + Offset((c.dx - anchor.dx) * sx, (c.dy - anchor.dy) * sy);
        shapes[i] =
            x.stretch(c, lying ? sy : sx, lying ? sx : sy).shift(to - c);
      }
    }
  }

  /// Round-corner dots inside a box, photo or polygon.
  List<Offset> get cornerDots {
    if (picked.length != 1 || nodeMode || tool != 'select' || gradOn) return [];
    final x = shapes[picked.first];
    final r = x.box;
    if (x.locked ||
        !const ['rect', 'image', 'poly'].contains(x.type) ||
        r.shortestSide * zoom < 70) {
      return [];
    }
    final List<Offset> dots;
    if (x.type == 'poly') {
      final mid = x.points.reduce((a, b) => a + b) / x.points.length.toDouble();
      final round = x.cornerRadii;
      dots = [
        for (final (i, v) in x.points.indexed)
          v +
              (mid - v) /
                  math.max(1.0, (mid - v).distance) *
                  math.min(math.max(round[i], 28 / zoom),
                      (mid - v).distance * 0.6)
      ];
    } else {
      // every dot sits as deep as its own corner is round
      final round = x.cornerRadii;
      dots = [
        for (var i = 0; i < 4; i++)
          _corners(r.deflate(math.min(
              math.max(round[i], 22 / zoom), r.shortestSide / 2)))[i]
      ];
    }
    return [for (final p in dots) turn(p, r.center, x.angle)];
  }

  void dragCorner(Offset p) {
    final x = before[picked.first];
    final c = x.box.center;
    final d = turn(p, c, -x.angle) - turn(start, c, -x.angle);
    double more;
    if (x.type == 'poly') {
      final mid = x.points.reduce((a, b) => a + b) / x.points.length.toDouble();
      final in_ = mid - x.points[node];
      more = (d.dx * in_.dx + d.dy * in_.dy) / math.max(1.0, in_.distance);
    } else {
      final sx = node == 0 || node == 3 ? 1 : -1, sy = node < 2 ? 1 : -1;
      more = (d.dx * sx + d.dy * sy) / 2;
    }
    final value =
        (cornerFrom + more).clamp(0.0, x.box.shortestSide / 2).toDouble();
    // Alt: only the corner under the finger; otherwise all of them
    final next = alt
        ? x.withRadii([...x.cornerRadii]..[node] = value)
        : x.copy(radius: value);
    // keep a turned shape in its place
    final k = c - next.box.center;
    shapes = [...before];
    shapes[picked.first] = next.shift(k - turn(k, Offset.zero, x.angle));
  }

  /// Boxes and circles become point shapes for Direct Select.
  Shape withPoints(Shape x) {
    if (x.type != 'rect' && x.type != 'oval') return x;
    final r = Rect.fromPoints(x.points[0], x.points[1]);
    final List<Offset> list;
    if (x.type == 'rect') {
      list = _corners(r);
    } else {
      final h = Offset(r.width * 0.276, 0), v = Offset(0, r.height * 0.276);
      list = [
        for (final (a, t) in [
          (r.topCenter, h),
          (r.centerRight, v),
          (r.bottomCenter, -h),
          (r.centerLeft, -v),
        ]) ...[a, a - t, a + t]
      ];
    }
    final j = x.toJson();
    j['t'] = x.type == 'rect' ? 'poly' : 'pen';
    j['z'] = true;
    j['p'] = [for (final q in list) ...[q.dx, q.dy]];
    return Shape.fromJson(
        j, {if (x.picture != null) x.picture!.data: x.picture!});
  }

  void makeEditable(int i) {
    final x = withPoints(shapes[i]);
    if (identical(x, shapes[i])) return;
    final old = shapes;
    shapes = [...shapes]..[i] = x;
    commit(old);
    before = shapes;
  }

  // ---------------- touch ----------------

  void down(PointerDownEvent e) {
    if (fingers.isEmpty) {
      landed.clear();
      tapAt = e.timeStamp;
      mostFingers = 0;
      wandered = false;
    }
    fingers[e.pointer] = e.localPosition;
    landed[e.pointer] = e.localPosition;
    mostFingers = math.max(mostFingers, fingers.length);
    if (fingers.length > 1) {
      if (!pinching) {
        // a finger that had already travelled was not tapping
        if (fingers.keys.any(
            (k) => (fingers[k]! - landed[k]!).distance > 18)) {
          wandered = true;
        }
        cancelDrag();
      }
      pinching = true;
      trail.clear();
      touched.clear();
      return;
    }
    before = shapes;
    moved = false;
    downAt = e.localPosition;
    start = toCanvas(downAt);
    drag = '';
    if (picking != -1) return;
    if (tool == 'knife' || tool == 'scissors') {
      setState(() => trail.add(start));
      return;
    }
    if (tool == 'builder') {
      setState(() => builderTouch(start));
      return;
    }
    if (tool == 'pen') loupe = e.localPosition;
    var onGuide = false;
    setState(() => onGuide = guideDown());
    if (onGuide) return;
    setState(() {
      if (tool == 'select') {
        selectDown();
      } else if (tool == 'pen') {
        penDown();
      } else if (tool != 'text') {
        picked = {};
        drag = 'draw';
      }
    });
  }

  /// Where the gradient handles sit, on the page.
  List<Offset> get gradientDots {
    final x = layerOf(shapes[gradAt]);
    final r = x.box, stops = x.stopList;
    final List<Offset> dots;
    if (x.radial) {
      // the same size as the circle the colours are drawn in
      final full = math.max(1.0, r.shortestSide * x.centre[2]);
      final mid = r.topLeft +
          Offset(x.centre[0] * r.width, x.centre[1] * r.height);
      dots = [mid, mid + Offset(full * stops.last.$1, 0)];
    } else {
      final way = Offset.fromDirection(x.turnColor * math.pi / 180);
      dots = [
        r.center + way * ((stops.first.$1 - 0.5) * r.width),
        r.center + way * ((stops.last.$1 - 0.5) * r.width)
      ];
    }
    return [for (final p in dots) turn(p, r.center, x.angle)];
  }

  /// One end is dragged: its side gives the direction, its distance the spread.
  void dragGradient(Offset p) {
    final whole = before[picked.first];
    final x = layerOf(whole);
    final r = x.box;
    final v = turn(p, r.center, -x.angle) - r.center;
    final stops = x.stopList;
    var first = stops.first.$1, last = stops.last.$1;
    var way = x.turnColor;
    var hub = x.hub;
    if (x.radial) {
      var [across, down, reach] = x.centre;
      final at = v + r.center; // the finger, on the unturned shape
      if (node == 0) {
        // the centre dot: move the middle of the circle
        across = ((at.dx - r.left) / math.max(1.0, r.width))
            .clamp(-0.5, 1.5)
            .toDouble();
        down = ((at.dy - r.top) / math.max(1.0, r.height))
            .clamp(-0.5, 1.5)
            .toDouble();
      } else {
        // the outer dot: spread; past the old size the circle grows
        final far = (at -
                (r.topLeft + Offset(across * r.width, down * r.height)))
            .distance;
        final side = math.max(1.0, r.shortestSide);
        if (far <= side * reach) {
          last = (far / (side * reach)).clamp(first + 0.05, 1.0).toDouble();
        } else {
          last = 1;
          reach = math.min(3.0, far / side);
        }
      }
      hub = [across, down, reach];
    } else {
      final far = v.distance / math.max(1.0, r.width);
      way = v.direction * 180 / math.pi + (node == 0 ? 180 : 0);
      way %= 360;
      if (node == 0) {
        first = (0.5 - far).clamp(0.0, last - 0.05).toDouble();
      } else {
        last = (0.5 + far).clamp(first + 0.05, 1.0).toDouble();
      }
    }
    // colours in between keep their share of the new length
    final length = math.max(0.0001, stops.last.$1 - stops.first.$1);
    shapes = [...before];
    shapes[picked.first] = onLayer(whole, (_) => x.copy(turnColor: way, hub: hub, stops: [
      for (final (at, colour) in stops) ...[
        (first + (at - stops.first.$1) / length * (last - first))
            .clamp(0.0, 1.0)
            .toDouble(),
        colour.toARGB32().toDouble()
      ]
    ]));
  }

  void startGradient() {
    final i = picked.first;
    if (shapes[i].locked) return message('This shape is locked');
    if (shapes[i].color2 == null) {
      final light = shapes[i].color.computeLuminance() > 0.6;
      edit((x) => x.copy(color2: light ? Colors.black : Colors.white));
    }
    setState(() {
      nodeMode = false;
      gradAt = i;
    });
  }

  void selectDown() {
    if (gradOn) {
      final dots = gradientDots;
      for (var i = dots.length - 1; i >= 0; i--) {
        if ((dots[i] - start).distance < 24 / zoom) {
          node = i;
          drag = 'gradient';
          return;
        }
      }
    }
    gradAt = -1;
    if (picked.isNotEmpty) {
      if (nodeMode) {
        node = shapes[picked.first].nodeAt(start, 28 / zoom, chosenPoint);
        if (node != -1) {
          grab = shapes[picked.first].nodePlace(node) - start;
          chosenPoint =
              shapes[picked.first].type == 'pen' ? node ~/ 3 : node;
          readKind(picked.first, chosenPoint);
          drag = 'node';
          return;
        }
      } else if (!picked.any((i) => shapes[i].locked)) {
        final dots = cornerDots;
        for (var i = 0; i < dots.length; i++) {
          if ((dots[i] - start).distance < 18 / zoom) {
            node = i;
            cornerFrom = shapes[picked.first].cornerRadii[i];
            drag = 'corner';
            return;
          }
        }
        final h = handles;
        for (var i = 0; i < h.length; i++) {
          if ((h[i] - start).distance < 24 / zoom) {
            handle = i;
            drag = i == 4 ? 'rotate' : 'resize';
            return;
          }
        }
        for (final (side, spot) in sideSpots) {
          if ((spot - start).distance < 18 / zoom) {
            handle = side;
            drag = 'side';
            return;
          }
        }
      }
    }
    final i = shapes.lastIndexWhere((s) =>
        (inside == 0 || s.group == inside) && s.hit(start, 10 / zoom));
    unpick = {};
    if (i == -1) {
      // with Multi on, a drag between the chosen shapes moves them all
      if (many &&
          picked.isNotEmpty &&
          picked
              .map((k) => shapes[k].visual)
              .reduce((a, b) => a.expandToInclude(b))
              .contains(start)) {
        unpick = {...picked};
        dragSet = {...picked};
        drag = 'move';
        return;
      }
      // with Multi on, a drag over empty space draws a selection box
      drag = many ? 'box' : 'pan';
      boxTo = start;
      return;
    }
    nodeMode = false;
    final found = groupOf(i);
    if (direct && !many) {
      picked = {i};
      makeEditable(i);
      nodeMode = shapes[i].hasNodes;
      node = nodeMode ? shapes[i].nodeAt(start, 28 / zoom) : -1;
      if (node != -1) grab = shapes[i].nodePlace(node) - start;
      drag = node != -1 ? 'node' : 'move';
      chosenPoint = node == -1
          ? -1
          : (shapes[i].type == 'pen' ? node ~/ 3 : node);
      readKind(i, chosenPoint);
      return;
    }
    if (many) {
      // a chosen shape can be dragged; only a tap takes it out
      if (picked.contains(i)) {
        unpick = found;
      } else {
        picked = picked.union(found);
      }
      drag = 'move';
    } else {
      if (!picked.contains(i)) picked = found;
      drag = 'move';
    }
    dragSet = {...picked};
  }

  // ---------------- pen ----------------

  double get snap => 26 / zoom;

  /// A newly touched point keeps its own kind; the same point keeps
  /// what was chosen for it (so Free can break a smooth point).
  void readKind(int i, int k) {
    final s = shapes[i];
    if (s.type != 'pen' || k < 0 || linkedPoint == (i, k)) return;
    linkedPoint = (i, k);
    final kind = kindOf(s.points, k);
    handleLink = kind == 'corner' ? 'free' : kind;
  }

  bool openLine(Shape s) =>
      s.isLine &&
      !s.hidden &&
      !s.locked &&
      s.breaks.isEmpty &&
      (inside == 0 || s.group == inside);

  /// The first and last place of an open line.
  (Offset, Offset) endsOf(Shape s) {
    final c = s.box.center;
    final last = s.type == 'pen' ? s.points.length - 3 : s.points.length - 1;
    return (
      turn(s.points.first, c, s.angle),
      turn(s.points[last], c, s.angle)
    );
  }

  /// The open line with an end near [p]: (number, true for its last end).
  (int, bool)? endNear(Offset p, {int skip = -1}) {
    (int, bool)? best;
    var near = snap;
    for (var i = shapes.length - 1; i >= 0; i--) {
      if (i == skip || !openLine(shapes[i])) continue;
      final (a, b) = endsOf(shapes[i]);
      if ((a - p).distance < near) {
        near = (a - p).distance;
        best = (i, false);
      }
      if ((b - p).distance < near) {
        near = (b - p).distance;
        best = (i, true);
      }
    }
    return best;
  }

  /// [x] redrawn along [points]. A line that gets closed stays unfilled.
  Shape lineAs(Shape x, List<Offset> points, bool closed) {
    final next = penFrom(x, [points], closed);
    return closed && x.isLine
        ? next.copy(color: const Color(0x00000000), noGradient: true)
        : next;
  }

  /// Any editable shape as pen points on the page.
  List<Offset> penPointsOf(Shape s) {
    if (s.isLine) return openPoints(s);
    var x = s;
    if (x.type == 'rect' || x.type == 'oval') {
      if (x.radius == 0 && x.radii.isEmpty) x = withPoints(x);
    }
    if (x.type == 'pen') {
      final c = x.box.center;
      return [for (final q in x.points) turn(q, c, x.angle)];
    }
    final rings = contoursOf(s.worldPath);
    return rings.isEmpty ? [] : ringPoints(rings.first.$1);
  }

  bool penEditable(Shape s) =>
      !s.hidden &&
      canEdit(s) &&
      s.type != 'combo' &&
      s.breaks.isEmpty &&
      (inside == 0 || s.group == inside);

  /// A new Pen point sticks to the page edges and middle and to other shapes.
  /// The reach is wider than usual, as the finger hides the place.
  Offset penSnap(Offset at, Set<int> skip) {
    final q = pointSnap(at, skip);
    if (q != null) {
      guideX = q.dx;
      guideY = q.dy;
      return q;
    }
    final (dx, x) = snapTo([at.dx], snapLines(true, skip), reach: 14);
    final (dy, y) = snapTo([at.dy], snapLines(false, skip), reach: 14);
    guideX = x;
    guideY = y;
    return at + Offset(dx, dy);
  }

  void penDown() {
    closing = false;
    penBefore = penIndex;
    joinBefore = joinFrom;
    if (penMode != 'draw') {
      penEdit();
      return;
    }
    drag = 'pen';
    nodeMode = false;
    if (penIndex == -1) {
      picked = {};
      final end = endNear(start);
      if (end != null) {
        // carry on an old line from the end that was touched
        final (i, last) = end;
        final old = openPoints(shapes[i]);
        shapes = [...shapes]
          ..[i] = lineAs(shapes[i], last ? old : reversePath(old), false);
        penIndex = i;
        drag = '';
        return;
      }
      start = penSnap(start, {});
      shapes = [
        ...shapes,
        Shape('pen', [start, start, start], outlineOnly ? const Color(0x00000000) : fill,
            stroke: stroke,
            color2: outlineOnly ? null : fill2,
            opacity: opacity,
            width: lineWidth > 0 ? lineWidth : 3)
      ];
      penIndex = shapes.length - 1;
      return;
    }
    final s = shapes[penIndex];
    if (s.points.length >= 9 && (s.points[0] - start).distance < 22 / zoom) {
      closing = true;
      return;
    }
    // on the newest point: drag sets only the next handle, a tap makes
    // the next piece start straight
    if ((s.points[s.points.length - 3] - start).distance < 22 / zoom) {
      drag = 'penOut';
      return;
    }
    final other = endNear(start, skip: penIndex);
    if (other != null) {
      // touching the end of another line joins the two
      final (j, last) = other;
      final q = openPoints(shapes[j]);
      var all =
          appendPath(s.points, last ? reversePath(q) : q, 0.5);
      final ring = closePath(all, snap);
      final closed = ring.length < all.length;
      shapes = [...shapes]..[penIndex] = lineAs(s, ring, closed);
      shapes.removeAt(j);
      if (j < penIndex) penIndex--;
      if (closed) penIndex = -1;
      drag = '';
      return;
    }
    start = penSnap(start, {penIndex});
    shapes = [...shapes]
      ..[penIndex] = s.copy(points: [...s.points, start, start, start]);
  }

  /// Every Pen mode other than Draw.
  void penEdit() {
    drag = '';
    if (penMode == 'join') {
      penJoin();
      return;
    }
    if (penMode == 'move' && nodeMode && picked.length == 1) {
      node = shapes[picked.first]
          .nodeAt(start, 28 / zoom, chosenPoint, true);
      if (node != -1) {
        grabNode(picked.first);
        return;
      }
    }
    for (var i = shapes.length - 1; i >= 0; i--) {
      final s = shapes[i];
      if (!penEditable(s) ||
          !s.visual.inflate(30 / zoom).contains(start)) {
        continue;
      }
      final pts = penPointsOf(s);
      if (pts.length < 6) continue;
      final closed = !s.isLine;
      final (piece, t, far) = nearestPiece(pts, closed, start);
      var at = -1;
      var near = 28 / zoom;
      for (var k = 0; k < countOf(pts); k++) {
        final away = (anchorAt(pts, k) - start).distance;
        if (away < near) {
          near = away;
          at = k;
        }
      }
      // handles may stick out far from the line, so Move looks at them too
      final onLine = far < 24 / zoom;
      if (at < 0 && !(onLine && (penMode == 'add' || penMode == 'move'))) {
        continue;
      }
      picked = {i};
      nodeMode = true;
      var next = pts;
      switch (penMode) {
        case 'move':
          // a drag starts from [before], so the change to pen points is
          // made a step of its own first
          if (s.type != 'pen' || s.angle != 0) {
            final old = shapes;
            shapes = [...shapes]..[i] = lineAs(s, pts, closed);
            commit(old);
            before = shapes;
          }
          node = shapes[i].nodeAt(start, 28 / zoom, -1, true);
          chosenPoint = node < 0 ? -1 : node ~/ 3;
          if (node != -1) grabNode(i);
          return;
        case 'add':
          linkedPoint = (-1, -1);
          if (t < 0.02 || t > 0.98) {
            message(both('There is already a point here',
                'এখানে আগে থেকেই পয়েন্ট আছে'));
            return;
          }
          next = splitPiece(pts, piece, t);
          chosenPoint = piece + 1;
        case 'delete':
          if (countOf(pts) <= (closed ? 3 : 2)) {
            message(both('No more points can be removed',
                'আর পয়েন্ট মোছা যাবে না'));
            return;
          }
          next = [...pts]..removeRange(at * 3, at * 3 + 3);
          chosenPoint = -1;
          linkedPoint = (-1, -1);
        case 'cut':
          if (!closed && (at == 0 || at == countOf(pts) - 1)) {
            message(both('This is already an end', 'এটি আগে থেকেই শেষ মাথা'));
            return;
          }
          final parts = cutPath(pts, closed, at);
          shapes = [...shapes]
            ..replaceRange(
                i, i + 1, [for (final q in parts) lineAs(s, q, false)]);
          picked = {};
          nodeMode = false;
          return;
      }
      shapes = [...shapes]..[i] = lineAs(s, next, closed);
      return;
    }
    drag = 'pan';
  }

  void grabNode(int i) {
    grab = shapes[i].nodePlace(node) - start;
    chosenPoint = node ~/ 3;
    readKind(i, chosenPoint);
    drag = 'node';
  }

  /// Join: tap one end, then the end it should meet.
  void penJoin() {
    final end = endNear(start);
    if (end == null) {
      drag = 'pan';
      return;
    }
    final (j, last) = end;
    final first = joinFrom;
    final i = first == null ? -1 : shapes.indexOf(first.$1);
    if (first == null || i < 0) {
      joinFrom = (shapes[j], last);
      return;
    }
    joinFrom = null;
    if (i == j) {
      if (first.$2 == last) return; // the same end again: start over
      final p = openPoints(shapes[i]);
      if (countOf(p) < 2) return;
      shapes = [...shapes]
        ..[i] = lineAs(shapes[i], closePath(p, snap), true);
      return;
    }
    var a = openPoints(shapes[i]), b = openPoints(shapes[j]);
    if (!first.$2) a = reversePath(a);
    if (last) b = reversePath(b);
    final all = appendPath(a, b, snap);
    final ring = closePath(all, snap);
    shapes = [...shapes]
      ..[i] = lineAs(shapes[i], ring, ring.length < all.length);
    shapes.removeAt(j);
  }

  /// After a pencil stroke: stick it to the ends it touches.
  void joinStroke() {
    final n = shapes.length - 1;
    final s = shapes[n];
    if (!openLine(s)) return;
    final (from, to) = endsOf(s);
    final a = endNear(from, skip: n);
    var b = endNear(to, skip: n);
    var closed = false;
    if (a != null && b != null && a.$1 == b.$1) {
      closed = a.$2 != b.$2; // both ends of one line: a ring
      b = null;
    }
    final selfRing = a == null &&
        b == null &&
        (from - to).distance < snap &&
        s.box.longestSide > snap * 3;
    if (a == null && b == null && !selfRing) return;
    var all = openPoints(s);
    if (a != null) {
      final q = openPoints(shapes[a.$1]);
      all = appendPath(a.$2 ? q : reversePath(q), all, snap);
    }
    if (b != null) {
      final q = openPoints(shapes[b.$1]);
      all = appendPath(all, b.$2 ? reversePath(q) : q, snap);
    }
    final ring = closePath(all, snap);
    closed = closed || ring.length < all.length;
    final at = a?.$1 ?? b?.$1 ?? n;
    final next = [...shapes];
    next[at] = lineAs(shapes[at], closed ? ring : all, closed);
    final gone = [n, if (a != null) a.$1, if (b != null) b.$1]
      ..remove(at)
      ..sort();
    for (final i in gone.reversed) {
      next.removeAt(i);
    }
    shapes = next;
  }

  /// A path of a single point is nothing; it is removed.
  void endPath() {
    if (penIndex >= 0 &&
        penIndex < shapes.length &&
        shapes[penIndex].points.length < 6) {
      shapes = [...shapes]..removeAt(penIndex);
    }
    penIndex = -1;
  }

  Future<void> addReference() async {
    final picture = await choosePhoto();
    final image = picture?.image;
    if (!mounted || image == null) return;
    final k = math.min(
        widget.width / image.width, widget.height / image.height);
    final r = Rect.fromCenter(
        center: Offset(widget.width / 2, widget.height / 2),
        width: image.width * k,
        height: image.height * k);
    final old = shapes;
    setState(() {
      endPath();
      // in front of what is there; paths drawn from now on go above it
      shapes = [
        ...shapes,
        Shape('image', [r.topLeft, r.bottomRight], Colors.white,
            width: 0,
            opacity: 0.45,
            locked: true,
            name: 'Reference',
            picture: picture)
      ];
      picked = {};
      nodeMode = false;
      commit(old);
    });
  }

  void changeReference(Shape? Function(Shape) change) {
    final old = shapes;
    setState(() {
      endPath();
      picked = {};
      nodeMode = false;
      shapes = [
        for (final s in shapes)
          if (s.name != 'Reference') s else if (change(s) case final next?) next
      ];
      commit(old);
    });
  }

  Widget penChip(String label, IconData icon, VoidCallback run,
          [bool on = false]) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: ChoiceChip(
            visualDensity: VisualDensity.compact,
            showCheckmark: false,
            avatar: Icon(icon, size: 16),
            label: Text(tr(label)),
            selected: on,
            onSelected: (_) => run()),
      );

  void pickPenMode(String mode) {
    final old = shapes;
    setState(() {
      penMode = mode;
      joinFrom = null;
      endPath();
      if (mode == 'draw') {
        picked = {};
        nodeMode = false;
      }
      commit(old);
    });
  }

  void finishPath() {
    final old = shapes;
    setState(() {
      endPath();
      picked = {};
      nodeMode = false;
      joinFrom = null;
      commit(old);
    });
  }

  /// Adds the photo to trace; once it is there, dims or removes it.
  void photoMenu() {
    if (!outlineOnly) {
      addReference();
      return;
    }
    sheet((c, setSheet) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Wrap(alignment: WrapAlignment.center, runSpacing: 6, children: [
            for (final (label, value) in const [
              ('Light', 0.25),
              ('Medium', 0.45),
              ('Clear', 0.8)
            ])
              penChip(label, Icons.opacity,
                  () => changeReference((s) => s.copy(opacity: value))),
            penChip('Remove photo', Icons.hide_image_outlined, () {
              Navigator.pop(c);
              changeReference((_) => null);
            }),
          ]),
        ));
  }

  /// What the touched point is, and how its two handles behave.
  void setNode(String kind) {
    final i = picked.first;
    final s = shapes[i];
    final k = chosenPoint;
    if (s.type != 'pen' || k < 0 || k * 3 >= s.points.length) return;
    final old = shapes;
    final pts = [...s.points];
    final p = pts[k * 3];
    if (kind == 'corner') {
      pts[k * 3 + 1] = pts[k * 3 + 2] = p;
    } else {
      var into = pts[k * 3 + 1] - p, out = pts[k * 3 + 2] - p;
      final n = countOf(pts);
      if (into.distance < 0.5 && out.distance < 0.5) {
        // a sharp point gets handles that follow its neighbours
        final before = s.closed || k > 0 ? anchorAt(pts, (k + n - 1) % n) : p;
        final after = s.closed || k < n - 1 ? anchorAt(pts, (k + 1) % n) : p;
        final d = after - before;
        if (d.distance > 0) {
          final way = d / d.distance;
          into = way * -((p - before).distance / 3);
          out = way * ((after - p).distance / 3);
        }
      }
      if (kind != 'free') {
        final d = out - into;
        if (d.distance > 0) {
          final way = d / d.distance;
          final both = (into.distance + out.distance) / 2;
          into = way * -(kind == 'mirror' ? both : into.distance);
          out = way * (kind == 'mirror' ? both : out.distance);
        }
      }
      pts[k * 3 + 1] = p + into;
      pts[k * 3 + 2] = p + out;
    }
    setState(() {
      if (kind != 'corner') handleLink = kind;
      shapes = [...shapes]..[i] = s.copy(points: pts);
      commit(old);
    });
  }

  Widget penButton(String label, IconData icon, VoidCallback run,
          [bool on = false]) =>
      Expanded(
        child: InkWell(
          onTap: run,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
                color: on ? _orange.withValues(alpha: 0.22) : null,
                borderRadius: BorderRadius.circular(12)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 20, color: on ? _orange : Colors.white70),
              const SizedBox(height: 2),
              FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(tr(label), style: const TextStyle(fontSize: 11))),
            ]),
          ),
        ),
      );

  Widget penBar() {
    final node = penMode == 'move' &&
        nodeMode &&
        picked.length == 1 &&
        chosenPoint >= 0 &&
        shapes[picked.first].type == 'pen';
    final sharp = node &&
        chosenPoint < countOf(shapes[picked.first].points) &&
        isCorner(shapes[picked.first].points, chosenPoint);
    return Material(
      color: _panel,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          // kinds of point, only while one is touched
          if (node)
            Row(children: [
              penButton('Free', Icons.call_split, () => setNode('free'),
                  !sharp && handleLink == 'free'),
              penButton('Smooth', Icons.gesture, () => setNode('smooth'),
                  !sharp && handleLink == 'smooth'),
              penButton('Mirror', Icons.sync_alt, () => setNode('mirror'),
                  !sharp && handleLink == 'mirror'),
              penButton('Corner', Icons.change_history,
                  () => setNode('corner'), sharp),
            ]),
          LayoutBuilder(builder: (context, size) {
            final buttons = <Widget>[
              for (final (mode, label, icon) in const [
              ('draw', 'Draw', Icons.draw),
              ('move', 'Edit', Icons.open_with),
              ('add', 'Add', Icons.add_circle_outline),
              ('delete', 'Delete', Icons.remove_circle_outline),
              ('join', 'Join', Icons.link),
              ('cut', 'Cut', Icons.content_cut),
            ])
                penButton(
                    label, icon, () => pickPenMode(mode), penMode == mode),
              penButton('Photo', Icons.image_outlined, photoMenu),
              penButton('Done', Icons.check, finishPath),
            ];
            if (size.maxWidth >= 400) return Row(children: buttons);
            return Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: buttons.sublist(0, 4)),
              Row(children: buttons.sublist(4)),
            ]);
          }),
        ]),
      ),
    );
  }

  void cancelDrag() {
    setState(() {
      loupe = null;
      shapes = before;
      if (drag.endsWith('guide')) {
        vGuides = oldV;
        hGuides = oldH;
      }
      if (drag == 'move') picked = dragSet;
      // a second finger takes back whatever the first one did
      if (tool == 'pen' && !drag.endsWith('guide')) {
        penIndex = penBefore;
        joinFrom = joinBefore;
      }
      drag = '';
      clearGuides();
    });
  }

  void move(PointerMoveEvent e) {
    final old = fingers[e.pointer];
    if (old == null) return;
    if (pinching) {
      if ((e.localPosition - landed[e.pointer]!).distance > 18) {
        wandered = true;
      }
      // the page holds still until it is clear this is not a tap
      if (wandered) {
        pinch(e.pointer, e.localPosition);
      } else {
        fingers[e.pointer] = e.localPosition;
      }
      return;
    }
    fingers[e.pointer] = e.localPosition;
    if (loupe != null) setState(() => loupe = e.localPosition);
    if (!moved && (e.localPosition - downAt).distance < 6) return;
    moved = true;
    final p = toCanvas(e.localPosition);
    if (tool == 'knife' || tool == 'scissors') {
      setState(() => trail.add(p));
      return;
    }
    if (tool == 'builder') {
      setState(() => builderTouch(p));
      return;
    }
    setState(() {
      switch (drag) {
        case 'vguide':
          vGuides[node] = p.dx;
        case 'hguide':
          hGuides[node] = p.dy;
        case 'pan':
          pan += e.localPosition - old;
        case 'box':
          boxTo = p;
        case 'move':
          moveShapes(p - start);
        case 'resize':
          resize(p);
        case 'rotate':
          rotate(p);
        case 'side':
          stretchSide(p);
        case 'corner':
          dragCorner(p);
        case 'gradient':
          dragGradient(p);
        case 'node':
          var to = p + grab;
          // a point sticks like a new Pen point; its handles stay free
          if (before[picked.first].type != 'pen' || node % 3 == 0) {
            to = penSnap(to, {picked.first});
          }
          shapes = [...before];
          shapes[picked.first] =
              before[picked.first].moveNode(node, to, handleLink);
        case 'penOut':
          final s = shapes[penIndex];
          shapes = [...shapes]
            ..[penIndex] = s.copy(points: [...s.points]..last = p);
        case 'pen':
          final s = shapes[penIndex];
          final list = [...s.points];
          if (closing) {
            // shapes the last piece, without touching the first one
            list[1] = list[0] * 2 - p;
          } else {
            list[list.length - 2] = start * 2 - p;
            list[list.length - 1] = p;
          }
          shapes = [...shapes];
          shapes[penIndex] = s.copy(points: list);
        case 'draw':
          draw(p);
      }
    });
  }

  void pinch(int pointer, Offset to) {
    if (fingers.length < 2) return;
    final keys = fingers.keys.take(2).toList();
    final a = fingers[keys[0]]!, b = fingers[keys[1]]!;
    fingers[pointer] = to;
    final c = fingers[keys[0]]!, d = fingers[keys[1]]!;
    final oldDistance = math.max(1.0, (a - b).distance);
    final next =
        (zoom * (c - d).distance / oldDistance).clamp(0.05, 20.0).toDouble();
    final oldMid = (a + b) / 2, newMid = (c + d) / 2;
    setState(() {
      pan = newMid - (oldMid - pan) * (next / zoom);
      zoom = next;
    });
  }

  void moveShapes(Offset d) {
    if (dragSet.any((i) => before[i].locked)) return;
    // Shift: one direction only, and snapping must not break it
    final lockY = shift && d.dx.abs() > d.dy.abs();
    final lockX = shift && !lockY;
    if (lockY) d = Offset(d.dx, 0);
    if (lockX) d = Offset(0, d.dy);
    final r = dragSet
        .map((i) => before[i].visual)
        .reduce((a, b) => a.expandToInclude(b));
    final m = r.shift(d);
    final skip = alt ? <int>{} : dragSet;
    var (dx, x) = snapTo([m.left, m.center.dx, m.right],
        snapLines(true, skip, safe: false));
    var (dy, y) = snapTo([m.top, m.center.dy, m.bottom],
        snapLines(false, skip, safe: false));
    // safe area: only the edges of the shape stick to it
    for (final z in look.smart ? safeRects : const <Rect>[]) {
      for (final (mine, line) in [(m.left, z.left), (m.right, z.right)]) {
        final (v, l) = snapTo([mine], [line]);
        if (l != null && (x == null || v.abs() < dx.abs())) (dx, x) = (v, l);
      }
      for (final (mine, line) in [(m.top, z.top), (m.bottom, z.bottom)]) {
        final (v, l) = snapTo([mine], [line]);
        if (l != null && (y == null || v.abs() < dy.abs())) (dy, y) = (v, l);
      }
    }
    final others = [
      if (look.smart)
        for (var i = 0; i < before.length; i++)
          if (!before[i].hidden && !skip.contains(i)) before[i].visual
    ];
    (Rect, Rect)? sameX, sameY;
    if (x == null && !lockX) {
      (dx, sameX) = spacing(m, rowOf(m, others));
    }
    if (y == null && !lockY) {
      final f = _flip(m);
      (dy, sameY) = spacing(f, rowOf(f, [for (final o in others) _flip(o)]));
    }
    if (lockX) (dx, x) = (0.0, null);
    if (lockY) (dy, y) = (0.0, null);
    guideX = x;
    guideY = y;
    gaps = [];
    if (look.smart) {
      final at = m.shift(Offset(dx, dy)), f = _flip(at);
      final flipped = [for (final o in others) _flip(o)];
      gaps = [
        ...distances(at, rowOf(at, others), widget.width.toDouble()),
        for (final (p, q)
            in distances(f, rowOf(f, flipped), widget.height.toDouble()))
          (Offset(p.dy, p.dx), Offset(q.dy, q.dx)),
        if (sameX != null) gapLine(sameX),
      ];
      if (sameY != null) {
        final (p, q) = gapLine(sameY);
        gaps.add((Offset(p.dy, p.dx), Offset(q.dy, q.dx)));
      }
    }
    d += Offset(dx, dy);
    shapes = [...before];
    if (alt) {
      // leave the original and drag a copy
      final added = <int>{};
      var g = before.fold(0, (int top, s) => math.max(top, s.group)) + 1;
      final groups = <int, int>{};
      for (final i in dragSet.toList()..sort()) {
        final s = before[i];
        added.add(shapes.length);
        shapes.add(s.shift(d).copy(
            group:
                s.group == 0 ? 0 : groups.putIfAbsent(s.group, () => g++)));
      }
      picked = added;
    } else {
      picked = {...dragSet};
      for (final i in dragSet) {
        shapes[i] = before[i].shift(d);
      }
    }
  }

  /// Every line a corner can stick to, across (x) or down (y).
  List<double> snapLines(bool across, Set<int> skip, {bool safe = true}) {
    final end = across ? widget.width : widget.height;
    // Smart guide off: only the ruler and grid still hold
    if (!look.smart) {
      return [
        if (ruler) ...(across ? vGuides : hGuides),
        if (grid)
          for (var v = cell; v < end; v += cell) v,
      ];
    }
    return [
      if (safe)
        for (final z in safeRects) ...(across ? [z.left, z.right] : [z.top, z.bottom]),
      0,
      end / 2,
      end,
      if (look.marks) ...[-bleedPx, end + bleedPx],
      if (ruler) ...(across ? vGuides : hGuides),
      if (grid)
        for (var v = cell; v < end; v += cell) v,
      for (var i = 0; i < before.length; i++)
        if (!before[i].hidden && !skip.contains(i)) ...[
          if (across) ...[
            before[i].visual.left,
            before[i].visual.center.dx,
            before[i].visual.right
          ] else ...[
            before[i].visual.top,
            before[i].visual.center.dy,
            before[i].visual.bottom
          ]
        ]
    ];
  }

  /// For resizing in proportion: moves [f] so that the dragged corner lands
  /// on the nearest line, across or down.
  double snapFactor(double f, Offset anchor, Offset corner) {
    final at = anchor + (corner - anchor) * f;
    final (dx, x) = snapTo([at.dx], snapLines(true, picked));
    final (dy, y) = snapTo([at.dy], snapLines(false, picked));
    final wide = corner.dx - anchor.dx, high = corner.dy - anchor.dy;
    if (x != null && wide.abs() >= 1 && (y == null || dx.abs() <= dy.abs())) {
      guideX = x;
      return math.max(0.05, (x - anchor.dx) / wide);
    }
    if (y != null && high.abs() >= 1) {
      guideY = y;
      return math.max(0.05, (y - anchor.dy) / high);
    }
    return f;
  }

  void resize(Offset p) {
    final list = before;
    final single = picked.length == 1;
    final Rect r;
    final double a;
    if (single) {
      r = list[picked.first].box;
      a = list[picked.first].angle;
    } else {
      r = picked
          .map((i) => list[i].visual)
          .reduce((x, y) => x.expandToInclude(y));
      a = 0;
    }
    final corners = _corners(r);
    final corner = corners[handle];
    final anchor = alt ? r.center : corners[(handle + 2) % 4];
    var local = turn(p, r.center, -a);
    clearGuides();
    final straight = a.abs() < 0.001;
    final keep = !single ||
        shift ||
        const ['image', 'text'].contains(list[picked.first].type);
    if (straight && !keep) {
      var (dx, x) = snapTo([local.dx], snapLines(true, picked));
      var (dy, y) = snapTo([local.dy], snapLines(false, picked));
      guideX = x;
      guideY = y;
      local += Offset(dx, dy);
      // same width or height as another shape
      final k = alt ? 2 : 1;
      for (var i = 0; i < before.length && look.smart; i++) {
        if (before[i].hidden || picked.contains(i)) continue;
        final o = before[i].visual;
        final w = local.dx - anchor.dx, h = local.dy - anchor.dy;
        if (x == null && (w.abs() * k - o.width).abs() < 8 / zoom) {
          x = local.dx;
          local = Offset(anchor.dx + w.sign * o.width / k, local.dy);
          gaps.add((o.topLeft, o.topRight));
          gaps.add((Offset(anchor.dx, local.dy), Offset(local.dx, local.dy)));
        }
        if (y == null && (h.abs() * k - o.height).abs() < 8 / zoom) {
          y = local.dy;
          local = Offset(local.dx, anchor.dy + h.sign * o.height / k);
          gaps.add((o.topLeft, o.bottomLeft));
          gaps.add((Offset(local.dx, anchor.dy), Offset(local.dx, local.dy)));
        }
      }
    }
    double factor(double now, double was) =>
        was.abs() < 1 ? 1 : math.max(0.05, now / was);
    var sx = factor(local.dx - anchor.dx, corner.dx - anchor.dx);
    var sy = factor(local.dy - anchor.dy, corner.dy - anchor.dy);
    if (keep && single) {
      sx = sy = math.max(sx, sy);
      if (straight) sx = sy = snapFactor(sx, anchor, corner);
      // kept in proportion: stop when as wide or as tall as another shape
      if (straight && look.smart && guideX == null && guideY == null) {
        for (var i = 0; i < before.length; i++) {
          if (before[i].hidden || picked.contains(i)) continue;
          final o = before[i].visual;
          if ((r.width * sx - o.width).abs() < 8 / zoom) {
            sx = sy = o.width / r.width;
            gaps = [(o.topLeft, o.topRight)];
            break;
          }
          if ((r.height * sy - o.height).abs() < 8 / zoom) {
            sx = sy = o.height / r.height;
            gaps = [(o.topLeft, o.bottomLeft)];
            break;
          }
        }
      }
    }
    shapes = [...list];
    if (!single) {
      final f = snapFactor(
          math.max(
              0.05,
              (local - anchor).distance /
                  math.max(1, (corner - anchor).distance)),
          anchor,
          corner);
      for (final i in picked) {
        final s = list[i];
        final c = s.box.center;
        shapes[i] = s.stretch(c, f, f).shift((c - anchor) * (f - 1));
      }
    } else {
      shapes[picked.first] = list[picked.first].stretch(anchor, sx, sy);
    }
  }

  void rotate(Offset p) {
    final list = before;
    final r = picked.length == 1
        ? list[picked.first].box
        : picked
            .map((i) => list[i].visual)
            .reduce((x, y) => x.expandToInclude(y));
    final c = r.center;
    var turnBy = (p - c).direction - (start - c).direction;
    if (shift) {
      const step = math.pi / 12;
      final from = picked.length == 1 ? list[picked.first].angle : 0.0;
      turnBy = ((from + turnBy) / step).round() * step - from;
    } else if (picked.length == 1) {
      // snap to every 45 degrees
      const step = math.pi / 4;
      final total = list[picked.first].angle + turnBy;
      final near = (total / step).round() * step;
      if ((total - near).abs() < 0.07) {
        turnBy += near - total;
      } else if (look.smart) {
        // the same tilt as another shape
        for (var i = 0; i < list.length; i++) {
          final other = list[i].angle;
          if (i == picked.first || list[i].hidden) continue;
          if ((total - other).abs() < 0.05) {
            turnBy += other - total;
            break;
          }
        }
      }
    }
    turnShown = look.smart
        ? (picked.length == 1 ? list[picked.first].angle : 0.0) + turnBy
        : null;
    shapes = [...list];
    for (final i in picked) {
      shapes[i] = list[i].spin(c, turnBy);
    }
  }

  List<Offset> ring(Rect r, int count, [double inner = 1]) => [
        for (var i = 0; i < count; i++)
          r.center +
              Offset(
                  math.cos(-math.pi / 2 + i * 2 * math.pi / count) *
                      r.width /
                      2 *
                      (i.isOdd ? inner : 1),
                  math.sin(-math.pi / 2 + i * 2 * math.pi / count) *
                      r.height /
                      2 *
                      (i.isOdd ? inner : 1))
      ];

  List<Offset> arrow(Offset a, Offset b) {
    final v = b - a;
    final len = v.distance;
    if (len < 1) return [a, b, a];
    final u = v / len, n = Offset(-u.dy, u.dx);
    final neck = b - u * (len * 0.35);
    final thin = n * (len * 0.07), wide = n * (len * 0.18);
    return [
      a + thin,
      neck + thin,
      neck + wide,
      b,
      neck - wide,
      neck - thin,
      a - thin
    ];
  }

  /// Copy number [k] of the ring around the middle of the page.
  Shape spoke(Shape s, int k) => s.spin(
      Offset(widget.width / 2, widget.height / 2), 2 * math.pi * k / spokes);

  Shape make(Offset p) {
    final snap = grid && tool != 'pencil';
    final begin = snap ? onGrid(start) : start;
    var d = (snap ? onGrid(p) : p) - begin;
    if (shift && (tool == 'line' || tool == 'arrow')) {
      const step = math.pi / 4;
      d = Offset.fromDirection(
          (d.direction / step).round() * step, d.distance);
    } else if (shift && tool != 'pencil') {
      // same width and height (equal sides for the triangle)
      final side = math.max(d.dx.abs(), d.dy.abs());
      final tall = tool == 'triangle' ? side * math.sqrt(3) / 2 : side;
      d = Offset(d.dx < 0 ? -side : side, d.dy < 0 ? -tall : tall);
    }
    final centered = alt && tool != 'pencil';
    final from = centered ? begin - d : begin;
    final to = begin + d;
    final r = Rect.fromPoints(from, to);
    if (tool == 'spiral' || tool == 'gridlines') {
      final (points, breaks) = tool == 'spiral'
          ? (spiralPoints(r, turns), const <int>[])
          : gridLines(r, gridRows, gridColumns);
      return Shape('pen', points, fill,
          stroke: fill,
          breaks: breaks,
          opacity: opacity,
          dash: lineStyle,
          join: lineJoin,
          width: math.max(4, lineWidth));
    }
    final (type, points) = switch (tool) {
      'triangle' => (
          'poly',
          [r.topCenter, r.bottomRight, r.bottomLeft]
        ),
      'polygon' => ('poly', ring(r, sides)),
      'star' => ('poly', ring(r, tips * 2, starInner)),
      'arrow' => ('poly', arrow(from, to)),
      'brush' => ('pencil', [from, to]),
      _ => (tool, [from, to]),
    };
    return Shape(type, points, fill,
        stroke: const ['pencil', 'brush', 'line'].contains(tool) ? fill : stroke,
        color2: fill2,
        opacity: opacity,
        dash: lineStyle,
        join: lineJoin,
        width: lineWidth);
  }

  void draw(Offset p) {
    if (tool == 'pencil' || tool == 'brush') {
      final points = shapes.length > before.length
          ? [...shapes.last.points, p]
          : [start, p];
      shapes = [...before, make(p).copy(points: points)];
    } else {
      final none = <int>{};
      // both corners of a new shape stick to the page and to other shapes
      final (sdx, _) = snapTo([start.dx], snapLines(true, none));
      final (sdy, _) = snapTo([start.dy], snapLines(false, none));
      start = pointSnap(start, none) ?? start + Offset(sdx, sdy);
      final (dx, x) = snapTo([p.dx], snapLines(true, none));
      final (dy, y) = snapTo([p.dy], snapLines(false, none));
      guideX = x;
      guideY = y;
      final q = pointSnap(p, none);
      if (q != null) {
        guideX = q.dx;
        guideY = q.dy;
      }
      shapes = [...before, make(q ?? p + Offset(dx, dy))];
    }
  }

  void up(PointerEvent e) {
    if (fingers.remove(e.pointer) == null) return;
    if (loupe != null) setState(() => loupe = null);
    if (pinching) {
      if (e is! PointerUpEvent) wandered = true;
      if (fingers.isEmpty) {
        pinching = false;
        final quick = e.timeStamp - tapAt < const Duration(milliseconds: 350);
        if (quick && !wandered) {
          if (mostFingers == 2) history(undoList, redoList);
          if (mostFingers == 3) history(redoList, undoList);
        }
      }
      return;
    }
    if (picking != -1) {
      pickColor(toCanvas(e.localPosition));
      return;
    }
    if (tool == 'knife' || tool == 'scissors') {
      if (e is PointerUpEvent) {
        cutToolEnd();
      } else {
        setState(trail.clear);
      }
      return;
    }
    if (tool == 'builder') {
      builderEnd();
      return;
    }
    if (drag.endsWith('guide')) {
      setState(() {
        final upright = drag == 'vguide';
        final at = upright ? e.localPosition.dx : e.localPosition.dy;
        // dropped back on the ruler: remove the line
        if (at < 20) (upright ? vGuides : hGuides).removeAt(node);
        drag = '';
      });
      saveGuides();
      return;
    }
    if (tool == 'text') {
      if (!moved) addText(start);
      return;
    }
    // a tap on an empty photo place asks for the photo
    final askPhoto = tool == 'select' &&
        !moved &&
        !many &&
        drag == 'move' &&
        picked.length == 1 &&
        shapes[picked.first].type == 'rect' &&
        shapes[picked.first].name == photoSlot;
    final tappedEnd =
        e is PointerUpEvent && !moved && drag == 'gradient' ? node : -1;
    setState(() {
      clearGuides();
      if (drag == 'move' && !moved) picked = picked.difference(unpick);
      unpick = {};
      if (drag == 'box') {
        final area = Rect.fromPoints(start, boxTo);
        for (var i = 0; i < shapes.length; i++) {
          final x = shapes[i];
          final r = x.visual;
          // something around the whole box (a background) is left out
          final around = r.contains(area.topLeft) &&
              r.contains(area.bottomRight);
          if (moved &&
              !x.hidden &&
              !x.locked &&
              !around &&
              (inside == 0 || x.group == inside) &&
              r.overlaps(area)) {
            picked = picked.union(groupOf(i));
          }
        }
      }
      if (moved && const ['move', 'resize', 'rotate', 'side'].contains(drag)) {
        remember();
      }
      if ((drag == 'pan' || drag == 'box') && !moved) {
        picked = {};
        nodeMode = false;
      }
      if (drag == 'penOut' && !moved) {
        final s = shapes[penIndex];
        shapes = [...shapes]
          ..[penIndex] = s.copy(
              points: [...s.points]..last = s.points[s.points.length - 3]);
      }
      if (drag == 'pen') {
        if (closing) {
          final ring = shapes[penIndex];
          shapes = [...shapes];
          shapes[penIndex] = ring.copy(
              closed: true,
              width: lineWidth == 0 && !outlineOnly ? 0 : ring.width);
          penIndex = -1;
        }
      }
      if (drag == 'draw' &&
          shapes.length > before.length &&
          shapes.last.box.longestSide * zoom < 6) {
        shapes = before;
      }
      final drawn = drag == 'draw' && shapes.length > before.length;
      if (drawn && tool == 'brush') {
        shapes = [...before, brushStroke(shapes.last)];
      }
      if (drawn && tool == 'pencil' && autoJoin && !mirror && spokes == 0) {
        joinStroke();
      }
      var made = drawn ? 1 : 0;
      if (drawn && mirror) {
        final centre = Offset(widget.width / 2, widget.height / 2);
        shapes = [...shapes, shapes.last.flip(centre, true)];
        made = 2;
      }
      if (drawn && spokes > 0) {
        final own = shapes.sublist(shapes.length - made);
        // one group, so the whole ring moves together
        final group =
            before.fold(0, (int top, s) => math.max(top, s.group)) + 1;
        shapes = [
          ...before,
          for (var k = 0; k < spokes; k++)
            for (final s in own) spoke(s, k).copy(group: group)
        ];
        made = shapes.length - before.length;
      }
      drag = '';
      commit(before);
      // select the new shape so it can be changed right away
      if (drawn && tool != 'pencil' && tool != 'brush') {
        tool = 'select';
        picked = {for (var i = shapes.length - made; i < shapes.length; i++) i};
      }
    });
    if (askPhoto) putPhoto(picked.first);
    if (tappedEnd != -1) stopSheet(tappedEnd);
  }

  // ---------------- actions ----------------

  /// Text becomes curves that Direct Select can edit.
  /// The text itself stays in Layers, hidden.
  Future<void> textToOutline() async {
    final text = shapes[picked.first];
    if (text.locked) return;
    if (text.picture != null || text.deco.pattern != 0) {
      message(both('Remove the Photo fill / Pattern first', 'আগে Photo fill / Pattern সরিয়ে নিন'));
      return;
    }
    final screen = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: Center(
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                CircularProgressIndicator(color: _orange),
                SizedBox(height: 12),
                Text(both('Making outline…', 'Outline হচ্ছে…')),
              ]),
            ),
          ),
        ),
      ),
    );
    var waiting = true;
    void done() {
      if (waiting) screen.pop();
      waiting = false;
    }

    try {
      final made =
          await outlineText(text, text.group == 0 ? newGroup() : text.group);
      done();
      if (!mounted) return;
      final i = shapes.indexOf(text); // it may have changed meanwhile
      if (i == -1) return;
      if (made.isEmpty) {
        message(both('Nothing to outline', 'Outline করার মতো কিছু পাওয়া যায়নি'));
        return;
      }
      change([...shapes]
        ..[i] = text.copy(hidden: true, group: 0)
        ..insertAll(i + 1, made));
      setState(() {
        nodeMode = false;
        chosenPoint = -1;
        picked = {for (var n = 0; n < made.length; n++) i + 1 + n};
      });
      message(text.fx.glow > 0 || text.fx.depth > 0
          ? both('Outlined (without Glow/3D). The original text is hidden in Layers', 'Outline হয়েছে (Glow/3D বাদ)। আসল লেখা Layers-এ লুকানো আছে')
          : both('Outlined. The original text is hidden in Layers', 'Outline হয়েছে। আসল লেখা Layers-এ লুকানো আছে'));
    } catch (_) {
      done();
      if (mounted) message(both('Could not outline this text', 'এই লেখা Outline করা গেল না'));
    }
  }

  Future<void> bringSvg() async {
    try {
      final made = await importSvg(widget.width, widget.height);
      if (made == null || !mounted) return;
      if (made.isEmpty) {
        message(importNote.isEmpty ? 'No shapes found in this file' : importNote);
        return;
      }
      final group = newGroup();
      change([...shapes, for (final x in made) x.copy(group: group)]);
      if (importNote.isNotEmpty) message(importNote);
    } catch (_) {
      if (mounted) {
        message(both('This file could not be opened', 'এই ফাইলটি খোলা গেল না'));
      }
    }
  }

  /// Shape Builder: cut overlapping shapes into separate pieces.
  void divide() {
    try {
      if (makePieces() != null) setState(() => picked = {});
    } on StateError {
      message('These shapes could not be divided. Move one a little.');
    }
  }

  // Shape Builder: drag across pieces to join them, with Alt to remove them
  final builderPieces = <Shape>{};
  final touched = <Shape>{};
  final trail = <Offset>[];

  // The pieces are only for touching: the shapes themselves stay whole, and
  // an action changes just the shape it is done to.
  final builderAll = <Shape>{}; // every shape and cut line of this session
  final touchedAt = <Shape, Offset>{};

  void startBuilder() {
    final chosen = picked.toList()..sort();
    final all = [for (final i in chosen) shapes[i]];
    final List<Shape>? pieces;
    try {
      pieces = makePieces(from: all);
    } on StateError {
      message('These shapes could not be divided. Move one a little.');
      return;
    }
    if (pieces == null) return;
    builderAll
      ..clear()
      ..addAll(all);
    builderPieces
      ..clear()
      ..addAll(pieces);
    setState(() => picked = {});
    choose('builder');
    message('Drag across pieces to join them. Turn on Alt to remove.');
  }

  /// The pieces of the shapes as they are now, also after Undo.
  void refreshPieces() {
    final now = [
      for (final x in shapes)
        if (builderAll.contains(x)) x
    ];
    builderPieces.clear();
    if (now.any((x) => !x.isLine)) {
      try {
        builderPieces.addAll(makePieces(from: now) ?? const []);
      } on StateError {
        message('These shapes could not be divided. Move one a little.');
      }
    }
  }

  void builderTouch(Offset to) {
    if (trail.isEmpty) {
      refreshPieces();
      touchedAt.clear();
    }
    final from = trail.isEmpty ? to : trail.last;
    final steps = math.max(1, ((to - from).distance / 4).ceil());
    for (var i = 1; i <= steps; i++) {
      final p = Offset.lerp(from, to, i / steps)!;
      for (final x in builderPieces.toList().reversed) {
        if (x.worldPath.contains(p)) {
          touched.add(x);
          touchedAt.putIfAbsent(x, () => p);
          break;
        }
      }
    }
    trail.add(to);
  }

  void builderEnd() {
    final found = [
      for (final x in builderPieces)
        if (touched.contains(x)) x
    ];
    final first = touched.isEmpty ? null : touched.first;
    trail.clear();
    touched.clear();
    if (first == null || (!alt && found.length < 2)) {
      setState(() {});
      return;
    }
    try {
      builderApply(found, first);
    } on StateError {
      message('That piece could not be changed. Move a shape a little.');
    }
    setState(refreshPieces);
  }

  void builderApply(List<Shape> found, Shape first) {
    final next = [...shapes];
    // [from] without [piece], in the same place in the stack
    void takeAway(Shape from, Shape piece) {
      final rest = combinePaths([from, piece], 1).getBounds();
      final at = next.indexOf(from);
      if (rest.width <= 1 || rest.height <= 1) {
        next.removeAt(at);
        return;
      }
      final left = joinShapes([from, piece], 1, from);
      next[at] = left;
      builderAll.add(left);
    }

    // the top shape under a touch
    Shape? owner(Offset p) {
      for (final x in next.reversed) {
        if (builderAll.contains(x) && !x.isLine && x.worldPath.contains(p)) {
          return x;
        }
      }
      return null;
    }

    if (alt) {
      for (final piece in found) {
        final from = owner(touchedAt[piece]!);
        if (from != null) takeAway(from, piece);
      }
    } else {
      final joined = joinShapes(found, 0, first);
      final owners = {
        for (final piece in found)
          for (final x in next)
            if (builderAll.contains(x) &&
                !x.isLine &&
                x.worldPath.contains(touchedAt[piece]!))
              x
      };
      var top = 0;
      for (final x in owners) {
        top = math.max(top, next.indexOf(x));
      }
      next.insert(math.min(next.length, top + 1), joined);
      builderAll.add(joined);
      for (final x in owners) {
        takeAway(x, joined);
      }
    }
    change(next);
  }

  Shape joinShapes(List<Shape> kids, int op, Shape style) {
    final b = combinePaths(kids, op).getBounds();
    return Shape('combo', [b.topLeft, b.bottomRight], style.color,
        stroke: style.stroke,
        width: style.width,
        color2: style.color2,
        hub: style.hub,
        over: style.over,
        opacity: style.opacity,
        blurStyle: style.blurStyle,
        blurAmount: style.blurAmount,
        picture: style.picture,
        crop: style.crop,
        kids: kids,
        op: op,
        source: b);
  }

  /// With [from] the pieces are only worked out, the page is not changed.
  List<Shape>? makePieces({List<Shape>? from}) {
    final chosen = picked.toList()..sort();
    final all = from ?? [for (final i in chosen) shapes[i]];
    // pen and line strokes are not pieces: they cut the shapes
    final parts = [
      for (final x in all)
        if (!x.isLine) x
    ];
    if (parts.isEmpty || !all.every(canEdit)) {
      message('Text, photos and locked shapes cannot be divided');
      return null;
    }
    final pieces = <Shape>[];
    for (var mask = 1; mask < (1 << parts.length); mask++) {
      final inside = <Shape>[], outside = <Shape>[];
      for (var i = 0; i < parts.length; i++) {
        (mask & (1 << i) != 0 ? inside : outside).add(parts[i]);
      }
      var piece =
          inside.length == 1 ? inside.first : joinShapes(inside, 2, inside.last);
      if (outside.isNotEmpty) {
        piece = joinShapes([piece, ...outside], 1, inside.last);
      }
      final r = piece.worldPath.getBounds();
      if (r.width > 1 && r.height > 1) pieces.add(piece);
    }
    // areas that do not touch are pieces of their own
    final single = [for (final x in pieces) ...splitApart(x)];
    pieces
      ..clear()
      ..addAll(single);
    for (final line in all.where((x) => x.isLine)) {
      for (final (points, _) in contoursOf(line.worldPath)) {
        // a little longer at both ends, so a line that stops on the edge cuts
        Offset beyond(Offset end, Offset near) => (end - near).distance < 1e-6
            ? end
            : end + (end - near) / (end - near).distance * 6;
        final knife = [
          beyond(points.first, points[1]),
          ...points,
          beyond(points.last, points[points.length - 2]),
        ];
        final next = [
          for (final x in pieces) ...bandCut(x, knife) ?? [x]
        ];
        pieces
          ..clear()
          ..addAll(next);
      }
    }
    if (from == null) {
      change([
        for (var i = 0; i < shapes.length; i++)
          if (!picked.contains(i)) shapes[i],
        ...pieces
      ]);
    }
    return pieces;
  }

  // the pages of this project, for the tabs; empty while there is only one
  List<String> pages = [];
  bool _switching = false; // a second tap must not switch twice
  bool _deleted = false; // this page was deleted: never write it again

  int pageNumber(String key) => pageOf(key.substring(4));

  List<String> pageKeys(Store prefs) {
    final mine = RegExp('^doc_${projectOf(id)}(_p\\d+)?\$');
    return prefs.getKeys().where(mine.hasMatch).toList()
      ..sort((a, b) => pageNumber(a).compareTo(pageNumber(b)));
  }

  Future<void> openPage(String key) async {
    final prefs = await Store.getInstance();
    final text = prefs.getString(key);
    if (text == null) return;
    final doc = await readDoc(key.substring(4), text);
    if (mounted) Navigator.pop(context, doc);
  }

  Future<void> switchPage(String key) async {
    if (_switching || key == 'doc_$id') return;
    _switching = true;
    await save();
    await openPage(key);
    _switching = false;
  }

  Future<void> addPage(bool duplicate) async {
    if (_switching) return;
    _switching = true;
    await save();
    final prefs = await Store.getInstance();
    final key =
        'doc_${projectOf(id)}_p${pageNumber(pageKeys(prefs).last) + 1}';
    await prefs.setString(
        key,
        jsonEncode({
          if (clear) 't': true,
          'w': widget.width,
          'h': widget.height,
          'time': DateTime.now().millisecondsSinceEpoch,
          's': [if (duplicate) for (final x in shapes) x.toJson()],
        }));
    await openPage(key);
    _switching = false;
  }

  Future<void> deletePage() async {
    if (_switching) return;
    _switching = true;
    final prefs = await Store.getInstance();
    final keys = pageKeys(prefs);
    final at = keys.indexOf('doc_$id');
    if (keys.length < 2 || at < 0) {
      _switching = false;
      return;
    }
    await save(); // the bin gets the newest drawing
    _deleted = true;
    await _versionQueue; // a copy being written must not come back
    if (!await deleteDoc(id)) {
      _deleted = false;
      _switching = false;
      message(both('Not deleted! Free some phone storage',
          'ডিলিট হয়নি! ফোনের জায়গা খালি করুন'));
      return;
    }
    // the page before it, or the next one when the first was deleted
    await openPage(keys[at > 0 ? at - 1 : 1]);
  }

  void confirmDeletePage(int number) {
    sheet((c, setSheet) {
      return ListView(
        shrinkWrap: true,
        children: [
          ListTile(
              title: Text(both('Delete page $number? It stays in the recycle bin for 30 days.',
                  'পেজ $number মুছবেন? ৩০ দিন রিসাইকেল বিনে থাকবে।'))),
          ListTile(
              leading:
                  const Icon(Icons.delete_outline, color: Colors.redAccent),
              title: Text(tr('Delete'),
                  style: const TextStyle(color: Colors.redAccent)),
              onTap: () {
                Navigator.pop(c);
                deletePage();
              }),
          ListTile(
              leading: const Icon(Icons.close),
              title: Text(tr('Cancel')),
              onTap: () => Navigator.pop(c)),
        ],
      );
    });
  }

  /// Artboards: every page is saved as its own design, under one name.
  Future<void> pagesSheet() async {
    await save();
    final prefs = await Store.getInstance();
    final keys = pageKeys(prefs);
    if (!mounted) return;
    sheet((c, setSheet) {
      return ListView(
        shrinkWrap: true,
        children: [
          for (final (i, key) in keys.indexed)
            ListTile(
                leading: const Icon(Icons.crop_portrait),
                title: Text('Page ${i + 1}'),
                selected: key == 'doc_$id',
                onTap: () {
                  Navigator.pop(c);
                  switchPage(key);
                }),
          ListTile(
              leading: const Icon(Icons.add),
              title: Text(tr('New page')),
              onTap: () {
                Navigator.pop(c);
                addPage(false);
              }),
          ListTile(
              leading: const Icon(Icons.copy),
              title: Text(tr('Duplicate this page')),
              onTap: () {
                Navigator.pop(c);
                addPage(true);
              }),
          if (keys.length > 1)
            ListTile(
                leading:
                    const Icon(Icons.delete_outline, color: Colors.redAccent),
                title: Text(both('Delete this page', 'এই পেজ ডিলিট করুন'),
                    style: const TextStyle(color: Colors.redAccent)),
                onTap: () {
                  Navigator.pop(c);
                  confirmDeletePage(keys.indexOf('doc_$id') + 1);
                }),
        ],
      );
    });
  }

  /// One tab for each page, and + for a new one.
  Widget pageTabs() {
    Widget tab(Widget child, bool on, VoidCallback tap, {double? width}) =>
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Material(
            color: on ? _orange : _panel,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: tap,
              child: Container(
                  width: width,
                  alignment: Alignment.center,
                  padding: width == null
                      ? const EdgeInsets.symmetric(horizontal: 16)
                      : null,
                  child: child),
            ),
          ),
        );

    return Container(
      height: 34,
      margin: const EdgeInsets.only(top: 4, bottom: 6),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          for (final (i, key) in pages.indexed)
            tab(
                Text('Page ${i + 1}',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: key == 'doc_$id' ? FontWeight.bold : null,
                        color: key == 'doc_$id'
                            ? Colors.black87
                            : Colors.white)),
                key == 'doc_$id',
                () => switchPage(key)),
          tab(const Icon(Icons.add, size: 20), false, () => addPage(false),
              width: 34),
        ],
      ),
    );
  }

  /// Calligraphy pen: a flat nib held at 45 degrees, thin at both ends.
  Shape brushStroke(Shape line) {
    final p = line.points;
    final half = math.max(line.width, 6.0) * 1.2;
    final left = <Offset>[], right = <Offset>[];
    for (var i = 0; i < p.length; i++) {
      final end = math.min(i, p.length - 1 - i);
      final o = const Offset(0.707, -0.707) *
          (half * math.min(1.0, 0.15 + end / 6));
      left.add(p[i] + o);
      right.add(p[i] - o);
    }
    return Shape('poly', [...left, ...right.reversed], line.color,
        stroke: line.color, width: 0, opacity: line.opacity);
  }

  bool canEdit(Shape x) =>
      !x.locked && !const ['text', 'image', 'clip'].contains(x.type);

  // ---------------- path tools ----------------

  void startCutTool(String name) {
    choose(name);
    trail.clear();
    message(name == 'knife'
        ? both('Draw a line right across a shape to cut it',
            'শেপের এপার থেকে ওপারে আঙুল টেনে কাটুন')
        : both('Tap on the edge of a shape or on a line',
            'শেপের কিনারা বা লাইনের উপর চাপ দিন'));
  }

  void cutToolEnd() {
    if (trail.isEmpty) return;
    final line = [trail.first];
    for (final p in trail) {
      if ((p - line.last).distance >= 4 / zoom) line.add(p);
    }
    final tap = trail.last;
    trail.clear();
    var done = false;
    final next = [...shapes];
    // from the top, so that new pieces do not disturb the numbers
    for (var i = next.length - 1; i >= 0; i--) {
      final x = next[i];
      if (!canEdit(x) || x.hidden) continue;
      final pieces = tool == 'knife'
          ? knifeCut(x, line)
          : scissorCut(x, tap, 24 / zoom);
      if (pieces == null) continue;
      next.replaceRange(i, i + 1, pieces);
      done = true;
      if (tool == 'scissors') break;
    }
    if (done) {
      change(next);
    } else {
      setState(() {});
      message(both('Nothing was cut. Turn text into outlines first',
          'কিছু কাটা যায়নি। লেখা হলে আগে To Outline করুন'));
    }
  }

  void joinPicked() {
    final ids = [
      for (final i in picked.toList()..sort())
        if (openLine(shapes[i])) i
    ];
    if (ids.isEmpty) {
      message(both('Join works with Pen, Pencil and Line strokes',
          'Join শুধু Pen, Pencil আর Line-এ কাজ করে'));
      return;
    }
    var all = openPoints(shapes[ids.first]);
    final left = [for (final i in ids.skip(1)) openPoints(shapes[i])];
    // always take the line whose end is closest to an end of the chain
    while (left.isNotEmpty) {
      var best = (0, false, false);
      var near = double.infinity;
      for (var n = 0; n < left.length; n++) {
        for (final flipAll in [false, true]) {
          for (final flip in [false, true]) {
            final end = flipAll ? all.first : all[all.length - 3];
            final from = flip ? left[n][left[n].length - 3] : left[n].first;
            if ((end - from).distance < near) {
              near = (end - from).distance;
              best = (n, flipAll, flip);
            }
          }
        }
      }
      final (n, flipAll, flip) = best;
      final next = left.removeAt(n);
      all = appendPath(flipAll ? reversePath(all) : all,
          flip ? reversePath(next) : next, snap);
    }
    final ring = closePath(all, snap);
    // one line alone is simply closed
    final closed = ring.length < all.length || ids.length == 1;
    if (closed && countOf(all) < 3) {
      message(both('This line is too short to close',
          'লাইনটি বন্ধ করার মতো বড় নয়'));
      return;
    }
    final next = [...shapes]
      ..[ids.first] =
          lineAs(shapes[ids.first], closed ? ring : all, closed);
    for (final i in ids.skip(1).toList().reversed) {
      next.removeAt(i);
    }
    change(next);
    setState(() {
      picked = {ids.first};
      nodeMode = false;
    });
  }

  /// A pop-up that shows its result on the page while it is being set.
  /// Apply keeps it; closing the pop-up any other way takes it back.
  Future<void> previewSheet({
    required FutureOr<List<Shape>?> Function(List<Shape> old, List<int> ids)
        make,
    required List<Widget> Function(VoidCallback redo, VoidCallback refresh)
        controls,
    bool keepPicked = false,
    String? failed,
  }) async {
    final old = shapes;
    final chosen = picked;
    final ids = picked.toList()..sort();
    var open = true, dirty = false, running = false;

    // one result at a time, always ending with the newest setting
    Future<void> redo() async {
      dirty = true;
      if (running) return;
      running = true;
      while (dirty && open) {
        dirty = false;
        final next = await make(old, ids);
        if (!mounted || !open) break;
        setState(() {
          shapes = next ?? old;
          // new objects move the numbers, so the handles are hidden
          picked = keepPicked || next == null ? chosen : {};
        });
      }
      running = false;
    }

    setState(() => nodeMode = false);
    _beforePreview = old;
    redo();
    var keepIt = false;
    await sheet((c, setSheet) => SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ...controls(() {
              setSheet(() {});
              redo();
            }, () => setSheet(() {})),
            const SizedBox(height: 6),
            FilledButton(
                onPressed: () {
                  keepIt = true;
                  Navigator.pop(c);
                },
                child: Text(both('Apply', 'প্রয়োগ করুন'))),
            const SizedBox(height: 12),
          ]),
        ));
    open = false;
    if (!mounted) return;
    final shown = shapes;
    final List<Shape>? next;
    try {
      next = keepIt ? await make(old, ids) : null;
    } finally {
      _beforePreview = null;
    }
    if (!mounted || !identical(shown, shapes)) return;
    setState(() {
      shapes = old;
      picked = chosen;
      if (next == null) return;
      shapes = next;
      penIndex = -1;
      if (!keepPicked) picked = {};
      commit(old);
    });
    if (keepIt && next == null && failed != null) message(failed);
  }

  /// Colour choices; the chosen one has a ring.
  Widget colourRow(Color now, ValueChanged<Color> pick) =>
      Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
        for (final colour in const [
          Colors.white,
          Colors.black,
          Colors.red,
          Colors.yellow,
          Colors.blue
        ])
          InkWell(
            onTap: () => pick(colour),
            customBorder: const CircleBorder(),
            child: Container(
              width: 40,
              height: 40,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: now == colour ? _orange : Colors.white24,
                      width: now == colour ? 3 : 1)),
              child: DecoratedBox(
                  decoration:
                      BoxDecoration(color: colour, shape: BoxShape.circle)),
            ),
          ),
      ]);

  void smoothSheet() {
    var level = 2.0, round = 2.0;
    previewSheet(
      keepPicked: true,
      make: (old, ids) => [
        for (var i = 0; i < old.length; i++)
          ids.contains(i) && canEdit(old[i])
              ? smoothShape(old[i], level, round)
              : old[i]
      ],
      controls: (redo, refresh) => [
        _slider('${both('Smooth', 'মসৃণ')} ${level.round()}', level, 0, 10, (v) {
          level = v.roundToDouble();
          redo();
        }),
        _slider('${both('Round', 'কোনা গোল')} ${round.round()}', round, 0, 10,
            (v) {
          round = v.roundToDouble();
          redo();
        }),
      ],
    );
  }

  /// Two kinds of outline: a new path, or a thick border kept behind (it
  /// also works on text).
  void offsetPathSheet() {
    var far = 20.0;
    Color colour = Colors.black;
    var behind = picked.any((i) => shapes[i].type == 'text');
    previewSheet(
      make: (old, ids) async {
        if (behind) {
          return [
            for (var i = 0; i < old.length; i++) ...[
              // canEdit leaves text out, so text has its own copy
              if (ids.contains(i) &&
                  old[i].type == 'text' &&
                  !old[i].locked)
                old[i].copy(
                    color: colour,
                    stroke: colour,
                    noGradient: true,
                    noPicture: true,
                    group: 0,
                    outline: old[i].outline +
                        old[i].fx.ringWidth +
                        math.max(5.0, far),
                    // the letter room stays, the other looks do not
                    fx: TextFx(kern: old[i].fx.kern),
                    deco: old[i].deco.copy(pattern: 0)),
              if (ids.contains(i) && canEdit(old[i]))
                old[i].copy(
                    color: colour,
                    stroke: colour,
                    noGradient: true,
                    dash: 0,
                    group: 0,
                    width: old[i].width + math.max(5.0, far) * 2),
              old[i]
            ]
          ];
        }
        final made = <Shape, Shape>{};
        for (final i in ids) {
          if (!canEdit(old[i])) continue;
          final o = await offsetPath(old[i], far, colour);
          if (o != null) made[old[i]] = o;
        }
        if (made.isEmpty) return null;
        return [
          for (final x in old) ...[
            // outside goes behind, inside goes on top
            if (far >= 0 && made[x] != null) made[x]!,
            x,
            if (far < 0 && made[x] != null) made[x]!,
          ]
        ];
      },
      failed: both('Could not make an offset here. Turn text into outlines first',
          'Offset করা গেল না। লেখা হলে আগে To Outline করুন'),
      controls: (redo, refresh) => [
        Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
          for (final (value, label) in [
            (false, both('New path', 'নতুন পাথ')),
            (true, both('Back border', 'পেছনে বর্ডার')),
          ])
            ChoiceChip(
                label: Text(label),
                showCheckmark: false,
                selected: behind == value,
                onSelected: (_) {
                  behind = value;
                  if (behind && far < 5) far = 20;
                  redo();
                }),
        ]),
        _slider('Distance ${far.round()}', far, behind ? 5 : -40, 80, (v) {
          far = v;
          redo();
        }),
        colourRow(colour, (v) {
          colour = v;
          redo();
        }),
      ],
    );
  }

  // ---------------- box, again, shear, line tools ----------------

  Offset boxTo = Offset.zero;
  int turns = 4, gridRows = 3, gridColumns = 3;

  /// The last move, resize or turn made with a finger.
  Shape Function(Shape, Offset)? lastChange;

  void remember() {
    if (picked.isEmpty || before.length != shapes.length) return;
    final i = picked.first;
    final was = before[i], now = shapes[i];
    if (drag == 'move') {
      final d = now.visual.center - was.visual.center;
      lastChange = (x, _) => x.shift(d);
    } else if (drag == 'rotate') {
      final a = now.angle - was.angle;
      lastChange = (x, c) => x.spin(c, a);
    } else {
      Rect around(List<Shape> list) => picked.length == 1
          ? list[i].box
          : picked
              .map((n) => list[n].visual)
              .reduce((a, b) => a.expandToInclude(b));
      final a = around(before), b = around(shapes);
      final sx = b.width / math.max(1, a.width);
      final sy = b.height / math.max(1, a.height);
      lastChange = (x, c) {
        final own = x.box.center;
        final far = own - c;
        return x
            .stretch(own, sx, sy)
            .shift(Offset(far.dx * (sx - 1), far.dy * (sy - 1)));
      };
    }
  }

  void againSheet() {
    if (lastChange == null) {
      message(both('First move, resize or turn something with your finger',
          'আগে আঙুল দিয়ে কিছু সরান, ছোট-বড় করুন বা ঘোরান'));
      return;
    }
    menu('Again', [
      (Icons.replay, 'Again', () => again(false), false),
      (Icons.control_point_duplicate, 'Copy again', () => again(true), false),
    ], back: picked.isEmpty ? null : editMenu);
  }

  void again(bool copy) {
    final act = lastChange;
    final ids = [
      for (final i in picked.toList()..sort())
        if (!shapes[i].locked) i
    ];
    if (act == null || ids.isEmpty) return;
    final centre = ids
        .map((i) => shapes[i].visual)
        .reduce((a, b) => a.expandToInclude(b))
        .center;
    final next = [...shapes];
    if (copy) {
      var g = newGroup();
      final groups = <int, int>{};
      final added = <int>{};
      for (final i in ids) {
        final s = shapes[i];
        added.add(next.length);
        next.add(act(s, centre).copy(
            group: s.group == 0 ? 0 : groups.putIfAbsent(s.group, () => g++)));
      }
      change(next);
      setState(() => picked = added);
    } else {
      for (final i in ids) {
        next[i] = act(shapes[i], centre);
      }
      change(next);
    }
  }

  Future<void> shearSheet() async {
    final old = shapes;
    final ids = [
      for (final i in picked)
        if (canEdit(old[i])) i
    ];
    if (ids.isEmpty) {
      message(both('Turn text into outlines first', 'লেখা হলে আগে To Outline করুন'));
      return;
    }
    final centre = ids
        .map((i) => old[i].visual)
        .reduce((a, b) => a.expandToInclude(b))
        .center;
    var x = 0.0, y = 0.0;
    setState(() => nodeMode = false);
    await sheet((c, setSheet) {
      void apply() {
        setState(() {
          shapes = old;
          if (x.round() == 0 && y.round() == 0) return;
          final next = [...old];
          for (final i in ids) {
            next[i] = shearShape(old[i], math.tan(x * math.pi / 180),
                math.tan(y * math.pi / 180), centre);
          }
          shapes = next;
        });
        setSheet(() {});
      }

      return Column(mainAxisSize: MainAxisSize.min, children: [
        _slider('${both('Sideways', 'পাশে')} ${x.round()}°', x, -45, 45, (v) {
          x = v;
          apply();
        }),
        _slider('${both('Up / down', 'উপর-নিচ')} ${y.round()}°', y, -45, 45,
            (v) {
          y = v;
          apply();
        }),
        const SizedBox(height: 12),
      ]);
    });
    if (mounted && !identical(shapes, old)) {
      setState(() => commit(old));
    } else if (mounted) {
      saveIfChanged(); // set back to zero after the app was left
    }
  }

  void lineToolSheet(String name) {
    sheet((c, setSheet) {
      Widget count(String label, int value, int most, ValueChanged<int> set) =>
          _slider('$label $value', value.toDouble(), 1, most.toDouble(),
              (v) => setSheet(() => set(v.round())));
      return Column(mainAxisSize: MainAxisSize.min, children: [
        if (name == 'spiral')
          count(both('Turns', 'প্যাঁচ'), turns, 10, (v) => turns = v)
        else ...[
          count(both('Rows', 'সারি'), gridRows, 12, (v) => gridRows = v),
          count(both('Columns', 'কলাম'), gridColumns, 12,
              (v) => gridColumns = v),
        ],
        FilledButton(
            onPressed: () {
              Navigator.pop(c);
              choose(name);
              message(both('Drag on the page to draw', 'পাতায় আঙুল টেনে আঁকুন'));
            },
            child: Text(both('Draw', 'আঁকুন'))),
        const SizedBox(height: 12),
      ]);
    });
  }

  void cutSheet() {
    if (!picked.any((i) => canEdit(shapes[i]))) {
      message('Text, photos and locked shapes cannot be cut');
      return;
    }
    var at = 0.5, gap = 24.0, steps = 2, rows = 2, way = 0;
    var keep = false; // cut the gap out, so the outline stays as it is
    previewSheet(
      make: (old, ids) => [
        for (var i = 0; i < old.length; i++)
          if (ids.contains(i) && canEdit(old[i]))
            ...cutOne(old[i], at, way, steps, rows, gap, keep)
          else
            old[i]
      ],
      controls: (redo, refresh) => [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          // one row on every phone: it gets smaller when there is no room
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (value, label) in [
            (0, tr('Vertical')),
            (1, tr('Horizontal')),
            (2, both('Both', 'দুই দিকে'))
          ])
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: ChoiceChip(
                visualDensity: VisualDensity.compact,
                showCheckmark: false,
                label: Text(label),
                selected: way == value,
                onSelected: (_) {
                  way = value;
                  // a grid usually should keep the circle a circle
                  keep = value == 2;
                  redo();
                })),
          FilterChip(
              visualDensity: VisualDensity.compact,
              showCheckmark: false,
              avatar: Icon(
                  keep ? Icons.check_box : Icons.check_box_outline_blank,
                  size: 16),
              label: Text(both('Keep outline', 'আকৃতি ঠিক রাখো')),
              selected: keep,
              onSelected: (v) {
                keep = v;
                redo();
              }),
        ]))),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(children: [
            _slider(
                '${way == 2 ? both('Columns', 'কলাম') : both('Steps', 'ধাপ')} $steps',
                steps.toDouble(),
                2,
                10, (v) {
              steps = v.round();
              redo();
            }),
            if (way == 2)
              _slider('${both('Rows', 'সারি')} $rows', rows.toDouble(), 2, 10,
                  (v) {
                rows = v.round();
                redo();
              }),
            _slider('${both('Gap', 'ফাঁকা')} ${gap.round()}', gap, 0, 100, (v) {
              gap = v.roundToDouble();
              redo();
            }),
            // with more pieces they are all the same size
            if (way != 2 && steps == 2)
              _slider('${both('Position', 'জায়গা')} ${(at * 100).round()}%',
                  at, 0.1, 0.9, (v) {
                at = v;
                redo();
              }),
          ]),
        ),
      ],
    );
  }

  /// Points along the first outline of a shape.
  List<Offset> outlinePoints(Shape x, int count) {
    for (final m in x.worldPath.computeMetrics()) {
      return [
        for (var i = 0; i < count; i++)
          m.getTangentForOffset(m.length * i / (count - 1))!.position
      ];
    }
    return [];
  }

  /// [x] in pieces, [space] apart. [way]: 0 side by side, 1 one above the
  /// other, 2 both (a grid of [steps] columns and [rows] rows). [at] places the
  /// cut of two pieces. [keep]: the gap is cut away and nothing moves.
  List<Shape> cutOne(Shape x, double at, int way, int steps, int rows,
      double space, bool keep) {
    final r = x.worldPath.getBounds();
    final columns = way == 1 ? 1 : steps;
    final lineCount = way == 0 ? 1 : (way == 1 ? steps : rows);
    List<double> cuts(int n, double start, double length) => [
          for (var k = 1; k < n; k++)
            start + length * (way != 2 && n == 2 ? at : k / n)
        ];
    final across = cuts(columns, r.left, r.width);
    final down = cuts(lineCount, r.top, r.height);
    Offset move(int c, int d) =>
        keep ? Offset.zero : Offset(space * c, space * d);
    final half = keep ? space / 2 : 0.0;
    final out = <Shape>[];
    if (x.isLine) {
      var run = <Offset>[];
      (int, int)? cell;
      void close() {
        if (run.length > 1) {
          final piece = Shape('pencil', run, x.color,
              stroke: x.stroke,
              width: x.width,
              opacity: x.opacity,
              dash: x.dash,
              fade: x.fade,
              fadeAngle: x.fadeAngle,
              fadeFrom: x.fadeFrom,
              fadeTo: x.fadeTo,
              fadeFlip: x.fadeFlip);
          out.add(piece.shift(move(cell!.$1, cell!.$2)));
        }
        run = [];
      }

      for (final p in outlinePoints(x, 400)) {
        final now = (
          across.where((line) => p.dx > line).length,
          down.where((line) => p.dy > line).length
        );
        if (now != cell) close();
        cell = now;
        final inGap = across.any((line) => (p.dx - line).abs() < half) ||
            down.any((line) => (p.dy - line).abs() < half);
        inGap ? close() : run.add(p);
      }
      close();
      return out;
    }
    final far = r.inflate(x.width + 10);
    for (var d = 0; d < lineCount; d++) {
      for (var c = 0; c < columns; c++) {
        final band = Rect.fromLTRB(
            c == 0 ? far.left : across[c - 1] + half,
            d == 0 ? far.top : down[d - 1] + half,
            c == columns - 1 ? far.right : across[c] - half,
            d == lineCount - 1 ? far.bottom : down[d] - half);
        if (band.width <= 0 || band.height <= 0) continue;
        final parts = [
          x,
          Shape('rect', [band.topLeft, band.bottomRight], x.color)
        ];
        final b = combinePaths(parts, 2).getBounds();
        if (b.isEmpty) continue;
        final piece = Shape('combo', [b.topLeft, b.bottomRight], x.color,
            stroke: x.stroke,
            width: x.width,
            color2: x.color2,
            hub: x.hub,
            over: x.over,
            opacity: x.opacity,
            shadow: x.shadow,
            blur: x.blur,
            blurStyle: x.blurStyle,
            blurAmount: x.blurAmount,
            picture: x.picture,
            crop: x.crop,
            filter: x.filter,
            bright: x.bright,
            contrast: x.contrast,
            satur: x.satur,
            exposure: x.exposure,
            warmth: x.warmth,
            tint: x.tint,
            hue: x.hue,
            washed: x.washed,
            vignette: x.vignette,
            fade: x.fade,
            fadeAngle: x.fadeAngle,
            fadeFrom: x.fadeFrom,
            fadeTo: x.fadeTo,
            fadeFlip: x.fadeFlip,
            kids: parts,
            op: 2,
            source: b);
        out.add(piece.shift(move(c, d)));
      }
    }
    return out;
  }

  /// A wider copy behind the shape, like the white edge of a sticker.
  void blendSheet() {
    var steps = 5;
    final two = picked.toList()..sort();
    if (two.length != 2 || !two.every((i) => canEdit(shapes[i]))) {
      message('Select two shapes (not text or photos)');
      return;
    }
    previewSheet(
      make: (old, ids) => blended(old, ids, steps),
      controls: (redo, refresh) => [
        _slider('Steps $steps', steps.toDouble(), 1, 20, (v) {
          steps = v.round();
          redo();
        }),
      ],
    );
  }

  List<Shape>? blended(List<Shape> old, List<int> two, int steps) {
    final a = old[two[0]], b = old[two[1]];
    final pa = outlinePoints(a, 90), pb = outlinePoints(b, 90);
    if (pa.isEmpty || pb.isEmpty) return null;
    return [
      ...old.sublist(0, two[0] + 1),
      for (var k = 1; k <= steps; k++)
        Shape(
            a.isLine && b.isLine ? 'pencil' : 'poly',
            [
              for (var i = 0; i < 90; i++)
                Offset.lerp(pa[i], pb[i], k / (steps + 1))!
            ],
            Color.lerp(a.color, b.color, k / (steps + 1))!,
            stroke: Color.lerp(a.stroke, b.stroke, k / (steps + 1))!,
            width: a.width + (b.width - a.width) * k / (steps + 1),
            opacity: a.opacity + (b.opacity - a.opacity) * k / (steps + 1)),
      ...old.sublist(two[0] + 1),
    ];
  }

  /// A web address, phone number or e-mail for the chosen thing.
  Future<void> linkSheet() async {
    final i = picked.first;
    if (shapes[i].locked) return message('This shape is locked');
    var value = shapes[i].link;
    var wrong = false;
    String? result; // null = closed without a choice
    await sheet((c, setSheet) {
      void done() {
        final typed = value.trim();
        if (typed.isNotEmpty && linkTarget(typed) == null) {
          setSheet(() => wrong = true);
          return;
        }
        result = typed;
        Navigator.pop(c);
      }

      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(both('Link', 'লিংক'),
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              TextFormField(
                initialValue: value,
                autofocus: value.isEmpty,
                keyboardType: TextInputType.url,
                autocorrect: false,
                onChanged: (v) {
                  value = v;
                  if (wrong) setSheet(() => wrong = false);
                },
                onFieldSubmitted: (_) => done(),
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  hintText: 'www.example.com',
                  helperText: both('Website, phone number or e-mail',
                      'ওয়েবসাইট, ফোন নম্বর বা ইমেইল লিখুন'),
                  errorText: wrong
                      ? both('This link is not right', 'লিংকটা ঠিক নেই')
                      : null,
                ),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      result = '';
                      Navigator.pop(c);
                    },
                    child: Text(both('Remove', 'মুছুন')),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 2,
                  child: FilledButton(onPressed: done, child: Text(tr('OK'))),
                ),
              ]),
            ]),
      );
    });
    final link = result;
    if (link == null || !mounted || link == shapes[i].link) return;
    edit((s) => s.copy(link: link));
  }

  Future<String?> askText(String old) {
    var value = old;
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Write text')),
        content: TextFormField(
            initialValue: old,
            autofocus: true,
            maxLines: null,
            onChanged: (v) => value = v),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, value),
              child: Text(tr('OK'))),
        ],
      ),
    );
  }

  Future<void> addText(Offset at) async {
    final value = await composeText(context, '');
    if (value == null || value.trim().isEmpty || !mounted) return;
    change([
      ...shapes,
      Shape('text', [at], fill,
          color2: fill2, opacity: opacity, text: value, font: look.font)
    ]);
    setState(() {
      tool = 'select';
      picked = {shapes.length - 1};
    });
  }

  Future<void> editText() async {
    final i = picked.first;
    final value = await composeText(context, shapes[i].text);
    if (value == null || value.trim().isEmpty || !mounted) return;
    edit((s) => s.copy(
        text: value,
        fx: s.fx.copy(kern: shiftKern(s.text, value, s.fx.kern))));
  }

  int newGroup() =>
      shapes.fold(0, (int top, s) => math.max(top, s.group)) + 1;

  void duplicate() {
    var g = newGroup();
    final groups = <int, int>{};
    final next = [...shapes];
    final added = <int>{};
    for (final i in picked.toList()..sort()) {
      final s = shapes[i];
      added.add(next.length);
      next.add(s.shift(const Offset(40, 40)).copy(
          locked: false,
          group: s.group == 0 ? 0 : groups.putIfAbsent(s.group, () => g++)));
    }
    change(next);
    setState(() => picked = added);
  }

  void deletePicked() {
    final next = [
      for (var i = 0; i < shapes.length; i++)
        if (!picked.contains(i)) shapes[i]
    ];
    setState(() {
      picked = {};
      nodeMode = false;
    });
    change(next);
  }

  bool get isGroup =>
      picked.length > 1 &&
      shapes[picked.first].group != 0 &&
      picked.every((i) => shapes[i].group == shapes[picked.first].group);

  void toggleGroup() {
    final g = isGroup ? 0 : newGroup();
    edit((s) => s.copy(group: g, groupName: ''));
    setState(() => many = false);
  }

  void align(int side) {
    // One object (or one group) aligns to the page.
    // Several objects align to each other.
    final union = picked
        .map((i) => shapes[i].visual)
        .reduce((a, b) => a.expandToInclude(b));
    final onPage = picked.length == 1 || isGroup;
    final to = onPage
        ? Offset.zero & Size(widget.width, widget.height)
        : union;
    final old = shapes;
    final next = [...shapes];
    for (final i in picked) {
      final r = onPage ? union : shapes[i].visual;
      next[i] = shapes[i].shift(switch (side) {
        0 => Offset(to.left - r.left, 0),
        1 => Offset(to.center.dx - r.center.dx, 0),
        2 => Offset(to.right - r.right, 0),
        3 => Offset(0, to.top - r.top),
        4 => Offset(0, to.center.dy - r.center.dy),
        _ => Offset(0, to.bottom - r.bottom),
      });
    }
    setState(() {
      shapes = next;
      commit(old);
    });
  }

  /// 2 = to front, 1 = forward, -1 = backward, -2 = to back
  void order(int step) {
    final chosen = picked.toList()..sort();
    final moving = [for (final i in chosen) shapes[i]];
    final rest = [
      for (var i = 0; i < shapes.length; i++)
        if (!picked.contains(i)) shapes[i]
    ];
    final at = switch (step) {
      2 => rest.length,
      -2 => 0,
      1 => math.min(rest.length, chosen.last - chosen.length + 2),
      _ => math.max(0, chosen.first - 1),
    };
    rest.insertAll(at, moving);
    change(rest);
    setState(
        () => picked = {for (var i = 0; i < moving.length; i++) at + i});
  }

  void addSticker(String pick) {
    final side = widget.width / 4;
    final sticker = Shape('text',
        [Offset(widget.width / 2 - side / 2, widget.height / 2 - side / 2)],
        const Color(0xFF000000),
        stroke: const Color(0xFF000000),
        width: 0,
        text: pick, size: side);
    change([...shapes, sticker]);
    setState(() {
      tool = 'select';
      picked = {shapes.length - 1};
    });
  }

  /// A photo from the gallery; null when none was chosen.
  Future<Picture?> choosePhoto() async {
    final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85);
    if (file == null) return null;
    return Picture.load(base64Encode(await file.readAsBytes()));
  }

  /// Fills a photo place, or changes the photo of an image. The box stays
  /// as it is and the middle of the photo is shown.
  Future<void> putPhoto(int i) async {
    final old = shapes[i];
    try {
      final picture = await choosePhoto();
      final image = picture?.image;
      if (!mounted || picture == null) return;
      final at = shapes.indexOf(old);
      if (at < 0) return;
      if (image == null) {
        message('This photo could not be opened');
        return;
      }
      final r = Rect.fromPoints(old.points[0], old.points[1]);
      final want = r.width / math.max(1, r.height);
      final have = image.width / image.height;
      final w = have > want ? want / have : 1.0;
      final h = have > want ? 1.0 : have / want;
      final crop = Rect.fromLTWH((1 - w) / 2, (1 - h) / 2, w, h);
      final made = old.type == 'image'
          ? old.copy(picture: picture, crop: crop)
          : Shape('image', old.points, Colors.white,
              stroke: old.stroke,
              width: old.width,
              radius: old.radius,
              radii: old.radii,
              angle: old.angle,
              opacity: old.opacity,
              group: old.group,
              shadow: old.shadow,
              blur: old.blur,
              blurStyle: old.blurStyle,
              blurAmount: old.blurAmount,
              picture: picture,
              crop: crop);
      change([...shapes]..[at] = made);
    } catch (_) {
      if (mounted) message('Could not add the photo');
    }
  }

  /// The picture copied in another app, at most 1600 px; null if none.
  Future<Picture?> clipboardPhoto() async {
    var bytes = await Pasteboard.image;
    if (bytes == null || bytes.isEmpty) {
      message(both('No image copied. Use "Copy image" first',
          'কোনো ছবি কপি করা নেই। আগে "Copy image" করুন'));
      return null;
    }
    final probe = (await (await ui.instantiateImageCodec(bytes)).getNextFrame())
        .image;
    if (math.max(probe.width, probe.height) > 1600) {
      final wide = probe.width >= probe.height;
      final codec = await ui.instantiateImageCodec(bytes,
          targetWidth: wide ? 1600 : null, targetHeight: wide ? null : 1600);
      final small = (await codec.getNextFrame()).image;
      final png = await small.toByteData(format: ui.ImageByteFormat.png);
      bytes = png!.buffer.asUint8List();
    }
    return Picture.load(base64Encode(bytes));
  }

  Future<void> pasteImage() => addImage(from: clipboardPhoto);

  Future<void> addImage({Future<Picture?> Function()? from}) async {
    try {
      final picture = await (from ?? choosePhoto)();
      if (picture == null) return;
      if (!mounted) return;
      final image = picture.image;
      if (image == null) {
        message('This photo could not be opened');
        return;
      }
      // fit inside 80% of the page, in the middle
      final k = math.min(widget.width * 0.8 / image.width,
          widget.height * 0.8 / image.height);
      final r = Rect.fromCenter(
          center: Offset(widget.width / 2, widget.height / 2),
          width: image.width * k,
          height: image.height * k);
      change([
        ...shapes,
        Shape('image', [r.topLeft, r.bottomRight], Colors.white,
            width: 0, picture: picture)
      ]);
      setState(() {
        tool = 'select';
        nodeMode = false;
        picked = {shapes.length - 1};
      });
    } catch (_) {
      if (mounted) message('Could not add the photo');
    }
  }

  void paintPart(int part, Color color) {
    if (part == 1) {
      stroke = color;
      map((x) => x.copy(
          stroke: color,
          width: x.width == 0 ? math.max(6, lineWidth) : x.width));
    } else if (part == 2) {
      fill2 = color;
      map((x) => x.copy(color2: color));
    } else {
      fill = color;
      map((x) => x.isLine ? x.copy(stroke: color) : x.copy(color: color));
    }
  }

  /// Eyedropper: read the colour of the page where the finger was.
  Future<void> pickColor(Offset at) async {
    final part = picking;
    final page = Size(widget.width, widget.height);
    final onPage = (Offset.zero & page).contains(at);
    if (!onPage && !look.outside) {
      message(both('Tap inside the page', 'পাতার ভেতরে চাপ দিন'));
      return;
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..translate(-at.dx, -at.dy);
    ArtPainter(shapes, -1, clip: !look.outside).paint(canvas, page);
    final dot = await recorder.endRecording().toImage(1, 1);
    // straight: a half see-through edge outside the page keeps its colour
    final data =
        await dot.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    dot.dispose();
    if (data == null || !mounted) return;
    if (data.getUint8(3) == 0) {
      // nothing is there; the eyedropper stays on for another try
      message(both('No colour there', 'ওখানে কোনো রং নেই'));
      return;
    }
    final color = Color.fromARGB(
        255, data.getUint8(0), data.getUint8(1), data.getUint8(2));
    final old = shapes;
    final stop = part == 0 ? dropStop : -1;
    setState(() {
      picking = -1;
      dropStop = -1;
      if (stop < 0) {
        paintPart(part, color);
      } else {
        map((x) => x.color2 == null ? x : onLayer(x, (l) {
              final list = [...l.stopList];
              if (stop >= list.length) return l;
              // a see-through colour stays as see-through as it was
              list[stop] =
                  (list[stop].$1, color.withValues(alpha: list[stop].$2.a));
              return l.copy(
                  color: list.first.$2,
                  color2: list.last.$2,
                  stops: [
                    for (final e in list) ...[e.$1, e.$2.toARGB32().toDouble()]
                  ]);
            }));
      }
      commit(old);
    });
    // back to the gradient, on the same colour
    if (stop >= 0) await colorSheet(0, stop);
  }

  void message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(
        noteBar(context, tr(text), duration: const Duration(seconds: 3)));
  }

  void combine(int op) {
    final chosen = picked.toList()..sort();
    final parts = [for (final i in chosen) shapes[i]];
    if (parts.any((s) =>
        s.type == 'text' ||
        s.type == 'image' ||
        s.type == 'clip' ||
        s.isLine ||
        s.locked)) {
      message('Text, photos, lines and locked shapes cannot be combined');
      return;
    }
    final r = combinePaths(parts, op).getBounds();
    if (r.isEmpty) {
      message('Nothing is left. Let the shapes overlap first');
      return;
    }
    final style = op == 1 ? parts.first : parts.last;
    final made = Shape('combo', [r.topLeft, r.bottomRight], style.color,
        stroke: style.stroke,
        width: style.width,
        color2: style.color2,
        hub: style.hub,
        over: style.over,
        opacity: style.opacity,
        shadow: style.shadow,
        blur: style.blur,
        blurStyle: style.blurStyle,
        blurAmount: style.blurAmount,
        picture: style.picture,
        crop: style.crop,
        kids: parts,
        op: op,
        source: r);
    final rest = [
      for (var i = 0; i < shapes.length; i++)
        if (!picked.contains(i)) shapes[i]
    ];
    final at = chosen.last - chosen.length + 1;
    rest.insert(at, made);
    change(rest);
    setState(() {
      picked = {at};
      many = false;
    });
  }

  /// Code of a clip that is only a merge of layers, not a real mask.
  static const mergedOp = 9;

  bool get isMerged =>
      picked.length == 1 &&
      shapes[picked.first].type == 'clip' &&
      shapes[picked.first].op == mergedOp;

  /// Several shapes become one layer and keep their colours. Inside it is a
  /// clip whose mask is a box around everything, so export works as before.
  void mergeLayers() {
    if (isMerged) return separate();
    final chosen = picked.toList()..sort();
    if (chosen.length < 2) {
      return message(both('Select two or more shapes (press Multi)',
          'দুই বা বেশি শেপ বাছুন (Multi চেপে)'));
    }
    if (chosen.any((i) => shapes[i].locked || shapes[i].hidden)) {
      return message(both(
          'Unlock and show them first', 'আগে লক খুলুন ও দেখান'));
    }
    final parts = [for (final i in chosen) shapes[i].copy(group: 0)];
    // room for borders, shadows and glow
    Rect reach(Shape x) => x.visual.inflate(x.width +
        x.outline +
        x.shadow * 1.42 +
        x.blur * 2 +
        x.fx.spread +
        (x.type == 'text' ? x.size * 0.2 : 2) +
        (x.isLine ? math.max(x.width, 2) * 5 * x.headSize : 0));
    final r = parts.map(reach).reduce((a, b) => a.expandToInclude(b));
    final made = Shape('clip', [r.topLeft, r.bottomRight], Colors.white,
        width: 0,
        op: mergedOp,
        name: both('Merged', 'মার্জ'),
        kids: [
          ...parts,
          Shape('rect', [r.topLeft, r.bottomRight], Colors.white, width: 0)
        ],
        source: r);
    final rest = [
      for (var i = 0; i < shapes.length; i++)
        if (!picked.contains(i)) shapes[i]
    ];
    final to = chosen.last - chosen.length + 1;
    rest.insert(to, made);
    change(rest);
    setState(() {
      picked = {to};
      many = false;
    });
  }

  /// The top closed shape becomes the mask, everything else goes inside.
  void makeMask() {
    final chosen = picked.toList()..sort();
    final at = chosen.lastWhere((i) {
      final s = shapes[i];
      return s.type != 'image' && s.type != 'text' && !s.isLine;
    }, orElse: () => -1);
    if (at == -1 || chosen.any((i) => shapes[i].locked)) {
      message('Select a photo and a shape (circle, star, box...)');
      return;
    }
    final mask = shapes[at];
    final r = mask.worldPath.getBounds();
    final made = Shape('clip', [r.topLeft, r.bottomRight], Colors.white,
        stroke: mask.stroke,
        width: 0,
        kids: [
          for (final i in chosen)
            if (i != at) shapes[i],
          mask
        ],
        source: r);
    final rest = [
      for (var i = 0; i < shapes.length; i++)
        if (!picked.contains(i)) shapes[i]
    ];
    final to = chosen.last - chosen.length + 1;
    rest.insert(to, made);
    change(rest);
    setState(() {
      picked = {to};
      many = false;
    });
  }

  Future<void> cropPhoto() async {
    final i = picked.first;
    final s = shapes[i];
    final image = s.picture?.image;
    if (image == null) return;
    final next = await Navigator.push<Rect>(context,
        MaterialPageRoute(builder: (_) => _CropScreen(image, s.crop)));
    if (next == null || !mounted) return;
    // keep the remaining part exactly where it was on the page
    final a = s.points[0], size = s.points[1] - s.points[0];
    Offset place(double u, double v) => Offset(
        a.dx + (u - s.crop.left) / s.crop.width * size.dx,
        a.dy + (v - s.crop.top) / s.crop.height * size.dy);
    final cut = s.copy(
        crop: next,
        points: [place(next.left, next.top), place(next.right, next.bottom)]);
    final fix =
        turn(cut.box.center, s.box.center, s.angle) - cut.box.center;
    edit((_) => cut.shift(fix));
  }

  void separate() {
    final i = picked.first;
    final parts = shapes[i].release();
    change([...shapes]..replaceRange(i, i + 1, parts));
    setState(
        () => picked = {for (var j = 0; j < parts.length; j++) i + j});
  }

  void flip(bool horizontal) {
    final c = frame.$1.center;
    edit((s) => s.flip(c, horizontal));
  }

  // ---------------- sheets ----------------

  /// Three rows of buttons (each 64 high) and the two gaps between them.
  static const threeRows = 3 * 64.0 + 2 * 10.0;

  /// Every pop-up may take 40% of the screen, 50% in one-hand mode. Less
  /// content makes it smaller, more scrolls.
  double sheetHeight(BuildContext c) {
    final part = look.oneHand ? 0.5 : 0.4;
    // the room under the pop-up (navigation bar) is part of that share
    return MediaQuery.sizeOf(c).height * part - MediaQuery.paddingOf(c).bottom;
  }

  /// Whether the pop-up being drawn has been pulled up to the full screen.
  bool sheetFull = false;

  /// One clean look for every pop-up. Pull its handle up for the full screen,
  /// down to make it small again, and down once more to close it.
  Future<void> sheet(Widget Function(BuildContext, StateSetter) body) {
    var full = false;
    var pulled = 0.0;
    return showModalBottomSheet(
      context: context,
      backgroundColor: _panel,
      barrierColor: Colors.black12,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) => Padding(
          padding:
              EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
          child: SafeArea(
          child: Theme(
            data: Theme.of(c).copyWith(
                sliderTheme: Theme.of(c).sliderTheme.copyWith(
                    trackHeight: 2,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 7),
                    overlayShape:
                        const RoundSliderOverlayShape(overlayRadius: 16))),
            child: Builder(builder: (inner) {
              // the status bar's room is read from the editor, because the
              // pop-up itself is not told about it
              final tall = MediaQuery.sizeOf(c).height;
              final most = math.min(
                  tall * 0.8,
                  tall -
                      MediaQuery.paddingOf(context).top -
                      MediaQuery.paddingOf(c).bottom -
                      MediaQuery.viewInsetsOf(c).bottom -
                      8);
              sheetFull = full;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                constraints: BoxConstraints(
                    minHeight: full ? most : 0,
                    maxHeight: full ? most : math.min(most, sheetHeight(c))),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // the whole strip can be pulled, not only the small line
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragStart: (_) => pulled = 0,
                      onVerticalDragUpdate: (d) => pulled += d.delta.dy,
                      onVerticalDragEnd: (d) {
                        final speed = d.primaryVelocity ?? 0;
                        if (pulled < -20 || speed < -300) {
                          setSheet(() => full = true);
                        } else if (pulled > 20 || speed > 300) {
                          if (full) {
                            setSheet(() => full = false);
                          } else {
                            Navigator.pop(c);
                          }
                        }
                      },
                      child: SizedBox(
                        height: 28,
                        child: Center(
                          child: Container(
                            width: 32,
                            height: 4,
                            decoration: BoxDecoration(
                                color: Colors.white24,
                                borderRadius: BorderRadius.circular(2)),
                          ),
                        ),
                      ),
                    ),
                    Flexible(child: body(c, setSheet)),
                  ],
                ),
              );
            }),
          ),
        ),
        ),
      ),
    );
  }

  /// A small grid of buttons; tapping one closes it.
  /// Which group a choice of the Edit menu belongs to:
  /// 0 = what is inside, 1 = the outline's form, 2 = the rest.
  /// The Edit menu's sections: 0 text or photo, 1 shape, 2 path, 3 style,
  /// 4 arrange.
  static int editGroup(String label) {
    if (const ['Size', 'Corner', 'Split', 'Shear', 'Distort', 'Fold'].contains(label)) {
      return 1;
    }
    if (const ['Points', 'Join', 'Smooth', 'Offset Path', 'Border to Shape']
        .contains(label)) {
      return 2;
    }
    if (const [
      'Gradient', 'Border', 'Copy style', 'Paste style', 'Auto Shade', 'Edge Light',
      'Wave Lines', 'Fan Rays' //
    ].contains(label)) {
      return 3;
    }
    return const ['Repeat', 'Again', 'Isolate', 'Shape Fill', 'Link'].contains(label)
        ? 4
        : 0;
  }

  int editTab = 0; // the section last opened in the Edit menu

  /// The second group's colour must stay apart from the accent.
  Color groupColour(int group) {
    if (group == 2) return Colors.white70;
    if (group == 0) return _orange;
    final blue = const [0xFF60A5FA, 0xFF22D3EE].contains(look.accentValue);
    return Color(blue ? 0xFFF472B6 : 0xFF60A5FA);
  }

  void menu(String title, List<(IconData, String, VoidCallback, bool)> items,
      {bool grouped = false, VoidCallback? back}) {
    final scroll = ScrollController();
    // on a shape the photo tools sit with the shape tools; text keeps them
    final words = items.any((e) => e.$2 == 'Edit text');
    int groupOfTool(String label) {
      // text has no Shape or Path tab of its own
      if (words && label == 'Size') return 0;
      if (words && label == 'Offset Path') return 3;
      if (!words &&
          const ['Photo fill', 'Adjust photo', 'No photo'].contains(label)) {
        return 1;
      }
      return editGroup(label);
    }

    final groups = [
      for (var g = 0; g < 5; g++)
        if (items.any((e) => groupOfTool(e.$2) == g)) g
    ];
    String section(int g) => switch (g) {
          0 => items.any((e) => e.$2 == 'Edit text' || e.$2 == 'On path')
              ? both('Text', 'লেখা')
              : both('Photo', 'ছবি'),
          1 => both('Shape', 'আকৃতি'),
          2 => both('Path', 'পাথ'),
          3 => both('Style', 'স্টাইল'),
          _ => both('Arrange', 'সাজান'),
        };
    // Edit and Effect tools can be held to float them over the page
    final names = title == 'Edit'
        ? englishNames(editItems)
        : title == 'Effect'
            ? englishNames(effectItems)
            : null;
    sheet((c, setSheet) {
      final tab = !grouped || groups.contains(editTab) ? editTab : groups.first;
      final shown = grouped
          ? [...items.where((e) => groupOfTool(e.$2) == tab)]
          : items;
      return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // the title or the sections stay while the buttons scroll
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: !grouped
                  ? Row(children: [
                      // a menu opened from another menu can go back
                      if (back != null)
                        InkResponse(
                          radius: 22,
                          onTap: () {
                            Navigator.pop(c);
                            back();
                          },
                          child: const Padding(
                              padding: EdgeInsets.only(right: 12),
                              child: Icon(Icons.arrow_back, size: 20)),
                        ),
                      Expanded(
                        child: Text(tr(title),
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.bold)),
                      ),
                    ])
                  : Row(children: [
                      for (final g in groups)
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => setSheet(() => editTab = g),
                            child: Container(
                              alignment: Alignment.center,
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              decoration: BoxDecoration(
                                  color: g == tab
                                      ? _orange.withValues(alpha: 0.22)
                                      : null,
                                  borderRadius: BorderRadius.circular(10)),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(section(g),
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: g == tab
                                            ? _orange
                                            : Colors.white60)),
                              ),
                            ),
                          ),
                        ),
                    ]),
            ),
            Flexible(
              child: Padding(
                // outside the scroll, so a fourth row never peeps in
                padding: const EdgeInsets.only(bottom: 12),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      maxHeight: sheetFull ? double.infinity : threeRows),
                  child: Scrollbar(
                    controller: scroll,
                    thumbVisibility: true,
                    child: SingleChildScrollView(
                      controller: scroll,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: LayoutBuilder(builder: (c, limits) {
                        final wide = (limits.maxWidth / 5).floorToDouble();
                        return SizedBox(
                          width: limits.maxWidth,
                          child: Wrap(
                              alignment: WrapAlignment.center,
                              runSpacing: 10,
                              children: [
                                for (final item in shown)
                                  menuTile(
                                      item.$1,
                                      item.$2,
                                      _orange,
                                      item.$4,
                                      wide, () {
                                    Navigator.pop(c);
                                    item.$3();
                                  },
                                      glyph: title == 'Combine'
                                          ? CustomPaint(
                                              size: const Size.square(28),
                                              painter: _CombineIcon(
                                                  item.$2,
                                                  _orange,
                                                  Theme.of(c)
                                                      .colorScheme
                                                      .onSurface))
                                          : null,
                                      onHold: names == null
                                          ? null
                                          : () {
                                              Navigator.pop(c);
                                              toggleFloat(
                                                  names[items.indexOf(item)]);
                                            }),
                              ]),
                        );
                      }),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
    });
  }

  /// A tinted icon with its name below; filled when it is switched on.
  Widget menuTile(IconData icon, String label, Color colour, bool on,
          double width, VoidCallback onTap,
          {VoidCallback? onHold, Widget? glyph}) =>
      InkWell(
        onTap: onTap,
        onLongPress: onHold,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          width: width,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                  color: on ? colour : colour.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(13)),
              child: glyph == null
                  ? Icon(icon, size: 22, color: on ? Colors.black : colour)
                  : Center(child: glyph),
            ),
            const SizedBox(height: 4),
            Container(
              height: 16,
              // a gap, so long names of two neighbours never touch
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(tr(label), style: const TextStyle(fontSize: 11)),
              ),
            ),
          ]),
        ),
      );

  void selectMenu() {
    void use(bool value) {
      choose('select');
      setState(() {
        direct = value;
        chosenPoint = -1;
        if (!value || picked.length != 1) return;
        makeEditable(picked.first);
        nodeMode = shapes[picked.first].hasNodes;
      });
    }

    menu('Selection', [
      (Icons.near_me, 'Select', () => use(false), !direct),
      (Icons.near_me_outlined, 'Direct', () => use(true), direct),
      (Icons.colorize, 'Same colour', selectSameColour, false),
    ]);
  }

  void selectSameColour() {
    if (picked.isEmpty) {
      message(both('Tap one object first', 'আগে একটি জিনিসে চাপ দিন'));
      return;
    }
    final colour = shapes[picked.first].color.toARGB32();
    choose('select');
    setState(() {
      many = true;
      nodeMode = false;
      picked = {
        for (var i = 0; i < shapes.length; i++)
          if (!shapes[i].hidden &&
              !shapes[i].locked &&
              shapes[i].type != 'image' &&
              (inside == 0 || shapes[i].group == inside) &&
              shapes[i].color.toARGB32() == colour)
            i
      };
    });
  }

  void highlightSheet() {
    final first = shapes[picked.first];
    var fx = first.fx.copy(
        box: first.fx.box == 0 ? 0xFFFFD600 : first.fx.box,
        boxPad: first.fx.box == 0 ? first.size * 0.2 : first.fx.boxPad);
    final most = math.max(60.0, first.size);
    previewSheet(
      keepPicked: true,
      make: (old, ids) => [
        for (var i = 0; i < old.length; i++)
          ids.contains(i) && old[i].type == 'text' && !old[i].locked
              ? old[i].copy(
                  fx: old[i]
                      .fx
                      .copy(box: fx.box, boxPad: fx.boxPad, boxRound: fx.boxRound))
              : old[i]
      ],
      controls: (redo, refresh) => [
        Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
          ChoiceChip(
              label: Text(both('No box', 'বক্স ছাড়া')),
              selected: fx.box == 0,
              onSelected: (_) {
                fx = fx.copy(box: 0);
                redo();
              }),
        ]),
        const SizedBox(height: 6),
        colourRow(Color(fx.box), (v) {
          fx = fx.copy(box: v.toARGB32());
          redo();
        }),
        _slider(both('Room', 'ফাঁক'), fx.boxPad, 0, most, (v) {
          fx = fx.copy(boxPad: v);
          redo();
        }),
        _slider(both('Round', 'গোল কোনা'), fx.boxRound, 0, 1, (v) {
          fx = fx.copy(boxRound: v);
          redo();
        }),
      ],
    );
  }

  Future<void> outlineBorder() async {
    final from = shapes;
    final ids = picked.toList()..sort();
    final made = <int, Shape>{};
    for (final i in ids) {
      final s = from[i];
      if (!canEdit(s) || (!s.isLine && s.width <= 0)) continue;
      final o = await outlineStroke(s);
      if (o != null) made[i] = o;
    }
    if (!mounted || !identical(from, shapes)) return;
    if (made.isEmpty) {
      message(both('Give the shape a border first', 'আগে shape-এ একটি Border দিন'));
      return;
    }
    change([
      for (var i = 0; i < from.length; i++)
        if (made[i] == null)
          from[i]
        else ...[
          // the filled part stays under its old border
          if (!from[i].isLine && (from[i].color.a > 0 || from[i].color2 != null))
            from[i].copy(width: 0),
          made[i]!
        ]
    ]);
    setState(() => picked = {});
  }

  void isolate() {
    setState(() {
      isolated = shapes[picked.first].group;
      picked = {};
      many = false;
      nodeMode = false;
      tool = 'select';
    });
  }

  Future<void> freeDistort() async {
    final old = shapes;
    final ids = [
      for (final i in picked.toList()..sort())
        if (canEdit(old[i])) i
    ];
    if (ids.isEmpty) {
      message(both('Turn text into outlines first', 'লেখা হলে আগে To Outline করুন'));
      return;
    }
    final next = await Navigator.push<List<Shape>>(
        context,
        MaterialPageRoute(
            builder: (_) => DistortScreen(
                Doc(id, widget.width, widget.height, 0, old, clear: clear),
                ids)));
    if (next == null || !mounted || !identical(old, shapes)) return;
    setState(() => nodeMode = false);
    change(next);
  }

  void drawMenu() => menu('Draw', drawItems());

  List<(IconData, String, VoidCallback, bool)> drawItems() => [
        (Icons.edit, 'Pencil', () => choose('pencil'), tool == 'pencil'),
        (Icons.gesture, 'Pen', () => choose('pen'), tool == 'pen'),
        (Icons.brush, 'Brush', () => choose('brush'), tool == 'brush'),
        (Icons.carpenter, 'Knife', () => startCutTool('knife'), tool == 'knife'),
        (Icons.content_cut, 'Scissors', () => startCutTool('scissors'),
            tool == 'scissors'),
        ...labDraw,
      ];

  void changePoint(String op) {
    final x = withPoints(shapes[picked.first]);
    final next = editPoint(x, chosenPoint, op);
    if (next == null) {
      message(chosenPoint < 0 ||
              !identical(x, shapes[picked.first])
          ? both('Tap a point first', 'আগে একটি পয়েন্টে চাপ দিন')
          : both('This cannot be done on this point', 'এই পয়েন্টে এটা করা যাবে না'));
      return;
    }
    change([...shapes]..[picked.first] = next);
    setState(() {
      if (op == 'add') {
        // choose the new point
        final count = next.type == 'pen'
            ? next.points.length ~/ 3
            : next.points.length;
        final openEnd = !(next.type == 'poly' || next.closed) &&
            chosenPoint >= count - 2;
        if (!openEnd) chosenPoint++;
      }
      if (op == 'delete') chosenPoint = -1;
    });
  }

  /// The buttons shown while points are being edited.
  Widget pointBar() => Material(
        color: _panel,
        borderRadius: BorderRadius.circular(14),
        child: Row(children: [
          for (final (icon, label, op) in const [
            (Icons.add_circle_outline, 'Add point', 'add'),
            (Icons.remove_circle_outline, 'Remove', 'delete'),
            (Icons.change_history, 'Corner', 'corner'),
            (Icons.circle_outlined, 'Smooth', 'smooth'),
          ])
            Expanded(child: action(icon, label, () => changePoint(op))),
        ]),
      );

  /// Put new shapes on the page and select them.
  void place(List<Shape> made) {
    final from = shapes.length;
    change([...shapes, ...made]);
    setState(() {
      tool = 'select';
      nodeMode = false;
      many = false;
      picked = {for (var i = from; i < shapes.length; i++) i};
    });
  }

  /// The person's own PNG pictures: add some, tap to place, hold to remove.
  Widget myPngs(Store store, BuildContext c, StateSetter setSheet) {
    final keys = [
      for (final k in store.getKeys())
        if (k.startsWith('png_')) k
    ]..sort((a, b) => b.compareTo(a)); // newest first
    return GridView.count(
      crossAxisCount: 5,
      padding: const EdgeInsets.all(8),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: [
        InkWell(
          onTap: () async {
            await addMyPngs(store);
            if (c.mounted) setSheet(() {});
          },
          child: DecoratedBox(
            decoration: BoxDecoration(
                border: Border.all(color: _orange),
                borderRadius: BorderRadius.circular(10)),
            child: Icon(Icons.add, color: _orange),
          ),
        ),
        for (final key in keys)
          InkWell(
            key: ValueKey(key),
            onTap: () {
              Navigator.pop(c);
              addImage(from: () => Picture.load(store.getString(key)!));
            },
            onLongPress: () async {
              final yes = await showDialog<bool>(
                context: c,
                builder: (d) => AlertDialog(
                  title: Text(both('Remove this PNG?', 'এই PNG মুছবেন?')),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(d, false),
                        child: Text(tr('Cancel'))),
                    TextButton(
                        onPressed: () => Navigator.pop(d, true),
                        child: Text(tr('Delete'))),
                  ],
                ),
              );
              if (yes != true) return;
              await store.remove(key);
              if (c.mounted) setSheet(() {});
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: ColoredBox(
                color: const Color(0xFFBDBDBD),
                child: Image.memory(base64Decode(store.getString(key)!),
                    fit: BoxFit.contain, cacheWidth: 160),
              ),
            ),
          ),
      ],
    );
  }

  /// Picks PNG files and keeps them, at most 1600 px wide or tall. The file
  /// is read as it is, so see-through parts stay see-through.
  Future<void> addMyPngs(Store store) async {
    try {
      final files = await openFiles(acceptedTypeGroups: const [
        XTypeGroup(
            label: 'PNG', extensions: ['png'], mimeTypes: ['image/png'])
      ]);
      var n = 0;
      for (final file in files) {
        var bytes = await file.readAsBytes();
        final probe =
            (await (await ui.instantiateImageCodec(bytes)).getNextFrame())
                .image;
        if (math.max(probe.width, probe.height) > 1600) {
          final wide = probe.width >= probe.height;
          final codec = await ui.instantiateImageCodec(bytes,
              targetWidth: wide ? 1600 : null,
              targetHeight: wide ? null : 1600);
          final small = (await codec.getNextFrame()).image;
          final png = await small.toByteData(format: ui.ImageByteFormat.png);
          bytes = png!.buffer.asUint8List();
        }
        await store.setString(
            'png_${DateTime.now().millisecondsSinceEpoch}_${n++}',
            base64Encode(bytes));
      }
    } catch (_) {
      if (mounted) message(both('Could not add the PNG', 'PNG যোগ করা গেল না'));
    }
  }

  /// Stickers, shapes, badges and own PNGs together, one tab for each.
  Future<void> elementsSheet() async {
    final store = await Store.getInstance();
    if (!mounted) return;
    sheet((c, setSheet) {
      final middle = Offset(widget.width / 2, widget.height / 2);
      final side = math.min(widget.width, widget.height);
      return DefaultTabController(
        length: 4,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TabBar(labelColor: _orange, indicatorColor: _orange, tabs: [
            const Tab(icon: Icon(Icons.image_outlined), text: 'PNG'),
            Tab(icon: const Icon(Icons.emoji_emotions_outlined), text: tr('Sticker')),
            Tab(icon: const Icon(Icons.category_outlined), text: tr('Shapes')),
            Tab(icon: const Icon(Icons.workspace_premium_outlined), text: tr('Badge')),
          ]),
          Flexible(
            child: SizedBox(
              height: MediaQuery.sizeOf(c).height * (sheetFull ? 1 : 0.45),
              child: TabBarView(children: [
                myPngs(store, c, setSheet),
                GridView.count(
                  crossAxisCount: 5,
                  children: [
                    for (final s in stickers)
                      InkWell(
                          onTap: () {
                            Navigator.pop(c);
                            addSticker(s);
                          },
                          child: Center(
                              child: Text(s,
                                  style: const TextStyle(fontSize: 30)))),
                  ],
                ),
                libraryGrid(false, (name) {
                  Navigator.pop(c);
                  place([
                    libraryShape(
                        name,
                        Rect.fromCenter(
                            center: middle,
                            width: side * 0.4,
                            height: side * 0.4),
                        fill,
                        line: stroke)
                  ]);
                }),
                libraryGrid(true, (name) {
                  Navigator.pop(c);
                  place(badge(name, middle, side * 0.7, newGroup()));
                }),
              ]),
            ),
          ),
        ]),
      );
    });
  }

  /// Equal gaps between objects. A group counts as one object.
  Map<Object, List<int>> get units {
    final out = <Object, List<int>>{};
    for (final i in picked) {
      if (shapes[i].locked) continue;
      final g = shapes[i].group;
      (out[g == 0 ? 'one$i' : g] ??= []).add(i);
    }
    return out;
  }

  void distribute(bool across) {
    final list = units.values.toList();
    final moves = spaceOut([
      for (final unit in list)
        () {
          final r = unit
              .map((i) => shapes[i].visual)
              .reduce((a, b) => a.expandToInclude(b));
          return across ? (r.left, r.width) : (r.top, r.height);
        }()
    ]);
    final next = [...shapes];
    for (var u = 0; u < list.length; u++) {
      final d = across ? Offset(moves[u], 0) : Offset(0, moves[u]);
      for (final i in list[u]) {
        next[i] = next[i].shift(d);
      }
    }
    change(next);
  }

  Future<void> brandSheet() async {
    final brand = await Brand.load();
    final logo = await brand.logoShapes();
    if (!mounted) return;
    final chosen = [for (final i in picked.toList()..sort()) shapes[i]];
    final text = picked.length == 1 && chosen.first.type == 'text'
        ? chosen.first
        : null;
    sheet((c, setSheet) {
      Future<void> keep(VoidCallback f) async {
        f();
        setSheet(() {});
        await brand.save();
      }

      void close(VoidCallback f) {
        Navigator.pop(c);
        f();
      }

      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            leading: const Icon(Icons.add_photo_alternate_outlined),
            title: Text(both('Place my logo', 'আমার লোগো বসাও')),
            enabled: logo.isNotEmpty,
            onTap: () => close(() => placeLogo(logo)),
          ),
          ListTile(
            leading: const Icon(Icons.save_outlined),
            title: Text(both('Save selection as my logo', 'সিলেক্ট করা জিনিস লোগো হিসেবে রাখো')),
            enabled: chosen.isNotEmpty,
            onTap: () => close(() {
              keep(() => brand.logo = [for (final s in chosen) s.toJson()]);
              message(both('Logo saved', 'লোগো রাখা হয়েছে'));
            }),
          ),
          const Divider(),
          Text(both('My colours (tap to use, hold to remove)', 'আমার রং (চাপ দিলে বসবে, ধরে রাখলে মুছবে)')),
          const SizedBox(height: 8),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final v in brand.colors)
              InkWell(
                customBorder: const CircleBorder(),
                onTap: () => close(() {
                  final old = shapes;
                  setState(() {
                    paintPart(0, Color(v));
                    commit(old);
                  });
                }),
                onLongPress: () => keep(() => brand.colors.remove(v)),
                child: CircleAvatar(radius: 18, backgroundColor: Color(v)),
              ),
            ActionChip(
              avatar: CircleAvatar(
                  backgroundColor:
                      chosen.isEmpty ? fill : chosen.first.color),
              label: Text(both('Save this colour', 'এই রং রাখো')),
              onPressed: () {
                final v =
                    (chosen.isEmpty ? fill : chosen.first.color).toARGB32();
                if (!brand.colors.contains(v)) {
                  keep(() => brand.colors.add(v));
                }
              },
            ),
          ]),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.font_download_outlined),
            title: Text(both('My font: ', 'আমার ফন্ট: ') +
                '${brand.font.isEmpty ? 'Default' : brand.font}'),
            subtitle: Text(both('Select a text to change or apply it', 'একটি লেখা সিলেক্ট করে বদলান বা বসান')),
          ),
          Wrap(spacing: 8, children: [
            ActionChip(
              label: Text(both('Save the font of this text', 'এই লেখার ফন্ট রাখো')),
              onPressed: text == null
                  ? null
                  : () => keep(() => brand.font = text.font),
            ),
            ActionChip(
              label: Text(both('Apply my font to text', 'লেখায় আমার ফন্ট বসাও')),
              onPressed: text == null
                  ? null
                  : () => close(() => edit((s) => s.copy(font: brand.font))),
            ),
          ]),
        ],
      );
    });
  }

  /// The brand logo, a third of the page wide, in the middle.
  void placeLogo(List<Shape> logo) {
    final all =
        logo.map((s) => s.visual).reduce((a, b) => a.expandToInclude(b));
    final k = math.min(widget.width, widget.height) /
        3 /
        math.max(1, all.longestSide);
    final group = newGroup();
    place([
      for (final s in logo)
        scaled(s, k, all.center, Offset(widget.width / 2, widget.height / 2))
            .copy(group: group)
    ]);
  }

  /// [s] made [k] times bigger; the point [from] moves to [to].
  Shape scaled(Shape s, double k, Offset from, Offset to) {
    final c = s.box.center;
    var next = s.stretch(c, k, k);
    next = next.copy(
        width: s.width * k,
        radius: s.radius * k,
        radii: [for (final v in s.radii) v * k],
        shadow: s.shadow * k,
        blur: s.blur * k,
        // the text's edge is already made bigger by stretch
        outline: s.type == 'text' ? next.outline : s.outline * k);
    return next.shift(to + (c - from) * k - next.box.center);
  }

  Future<void> saveAsTemplate() async {
    final name = await askName(context, both('Template name', 'Template-এর নাম'), both('My design', 'আমার ডিজাইন'));
    if (name == null || !mounted) return;
    final data = jsonDecode(encodeDoc()) as Map<String, dynamic>;
    data['name'] = name.isEmpty ? 'Template' : name;
    final prefs = await Store.getInstance();
    await prefs.setString(
        'tpl_${DateTime.now().millisecondsSinceEpoch}', jsonEncode(data));
    if (mounted) message(both('Saved in "My templates" on the Home screen',
        'প্রথম পাতার "আমার টেমপ্লেট"-এ রাখা হয়েছে'));
  }

  /// Makes a copy of this design in another size. This one stays as it is.
  void resizeSheet() {
    sheet((c, _) => ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(both('A copy will be made in the new size', 'নতুন মাপে একটি কপি হবে'))),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(both('Own size', 'নিজের মাপ')),
              onTap: () {
                Navigator.pop(c);
                ownSize();
              },
            ),
            for (final (name, w, h) in readySizes)
              ListTile(
                leading: const Icon(Icons.aspect_ratio),
                title: Text(inEnglish(name)),
                subtitle: Text('${unitNumber(w)} × ${unitNumber(h)} $unitName'),
                onTap: () {
                  Navigator.pop(c);
                  resizeTo(w, h);
                },
              ),
          ],
        ));
  }

  Future<void> resizeTo(double w, double h) async {
    final k = math.min(w / widget.width, h / widget.height);
    final page = Rect.fromLTWH(0, 0, widget.width, widget.height);
    Shape move(Shape s) {
      // a background that covered the old page covers the new one
      final covers = const ['rect', 'image'].contains(s.type) &&
          s.angle == 0 &&
          s.box.inflate(1).expandToInclude(page) == s.box.inflate(1);
      if (!covers) {
        return scaled(s, k, page.center, Offset(w / 2, h / 2));
      }
      if (s.type == 'rect' || s.name == photoSlot) {
        return s.copy(points: [Offset.zero, Offset(w, h)]);
      }
      // a photo is not pulled out of shape
      return scaled(s, math.max(w / s.box.width, h / s.box.height),
          s.box.center, Offset(w / 2, h / 2));
    }

    final next = '${DateTime.now().millisecondsSinceEpoch}';
    final data = jsonEncode({
      'w': w,
      'h': h,
      'time': DateTime.now().millisecondsSinceEpoch,
      if (clear) 't': true,
      's': [for (final s in shapes) move(s).toJson()],
    });
    final prefs = await Store.getInstance();
    await prefs.setString('doc_$next', data);
    final doc = await readDoc(next, data);
    if (mounted) Navigator.pop(context, doc);
  }

  /// Ready colour washes for the whole page.
  void backgroundSheet() {
    sheet((c, _) => GridView.count(
          shrinkWrap: true,
          crossAxisCount: 5,
          padding: const EdgeInsets.all(16),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          children: [
            for (final (a, b) in backgrounds)
              InkWell(
                onTap: () {
                  Navigator.pop(c);
                  setBackground(a, b);
                },
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white24),
                    gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(a), Color(b)]),
                  ),
                ),
              ),
          ],
        ));
  }

  /// Goes under everything and is locked, so it is not moved by mistake.
  /// Choosing another one takes its place.
  void setBackground(int a, int b) {
    final made = Shape(
        'rect', [Offset.zero, Offset(widget.width, widget.height)], Color(a),
        color2: Color(b),
        turnColor: 45,
        width: 0,
        locked: true,
        name: 'Background');
    final had = shapes.isNotEmpty && shapes.first.name == 'Background';
    setState(() {
      picked = {};
      nodeMode = false;
    });
    change([made, ...shapes.skip(had ? 1 : 0)]);
  }

  Future<void> addQr() async {
    final text = await askQrText(context);
    if (text == null || text.isEmpty || !mounted) return;
    try {
      change([
        ...shapes,
        ...qrShapes(text, widget.width, widget.height, newGroup())
      ]);
    } catch (_) {
      message(both('This text is too long for a QR code',
          'এই লেখা QR কোডের জন্য বেশি লম্বা'));
    }
  }

  /// The picked objects become one symbol (one group with one number).
  void makeSymbol() {
    if (picked.isEmpty) {
      message('Select something first');
      return;
    }
    var id = DateTime.now().millisecondsSinceEpoch;
    for (final i in picked) {
      if (shapes[i].sym != 0) id = shapes[i].sym;
    }
    final g = newGroup();
    change([
      for (var i = 0; i < shapes.length; i++)
        picked.contains(i) ? shapes[i].copy(sym: id, group: g) : shapes[i]
    ]);
    message(both('Symbol made. Use Duplicate to make copies',
        'Symbol হয়েছে। কপি বানাতে Duplicate চাপুন'));
  }

  /// Every other copy on this page is redrawn like the picked one,
  /// keeping its own place and size.
  void updateSymbol() {
    final one = picked.isEmpty ? null : shapes[picked.first];
    if (one == null || one.sym == 0 || one.group == 0) {
      message(both('Select a symbol first', 'আগে একটি symbol select করুন'));
      return;
    }
    Rect area(List<Shape> list) =>
        list.map((s) => s.visual).reduce((a, b) => a.expandToInclude(b));
    final master = [
      for (final s in shapes)
        if (s.sym == one.sym && s.group == one.group) s
    ];
    final others = <int, List<Shape>>{};
    for (final s in shapes) {
      if (s.sym == one.sym && s.group != one.group) {
        (others[s.group] ??= []).add(s);
      }
    }
    if (others.isEmpty) {
      message(both('No other copy on this page', 'এই পেজে অন্য কপি নেই'));
      return;
    }
    final from = area(master);
    final next = <Shape>[];
    final done = <int>{};
    for (final s in shapes) {
      final old = s.sym == one.sym ? others[s.group] : null;
      if (old == null) {
        next.add(s);
      } else if (done.add(s.group)) {
        final to = area(old);
        final k = from.longestSide > 0
            ? to.longestSide / from.longestSide
            : 1.0;
        next.addAll([
          for (final m in master)
            scaled(m, k, from.center, to.center).copy(group: s.group)
        ]);
      }
    }
    setState(() => picked = {});
    change(next);
  }

  /// A pop-up of choices, five in a row; answers with the one tapped.
  Future<int?> tilePick(String title, List<(IconData, String)> items) async {
    int? got;
    final scroll = ScrollController();
    await sheet((c, setSheet) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.bold)),
              ),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                        maxHeight: sheetFull ? double.infinity : threeRows),
                    child: Scrollbar(
                      controller: scroll,
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                        controller: scroll,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: LayoutBuilder(builder: (c, limits) {
                          final wide = (limits.maxWidth / 5).floorToDouble();
                          return SizedBox(
                            width: limits.maxWidth,
                            child: Wrap(
                                alignment: WrapAlignment.center,
                                runSpacing: 10,
                                children: [
                                  for (final (n, item) in items.indexed)
                                    menuTile(item.$1, item.$2, _orange, false,
                                        wide, () {
                                      got = n;
                                      Navigator.pop(c);
                                    }),
                                ]),
                          );
                        }),
                      ),
                    ),
                  ),
                ),
              ),
            ]));
    return got;
  }

  /// Which table a new one starts as. A calendar asks for year and month.
  Future<TableStart?> pickTable() async {
    final bangla = look.bangla;
    final choices = tableChoices(bangla);
    final n = await tilePick(both('Table templates', 'টেবিল টেমপ্লেট'),
        [for (final t in choices) (t.icon, t.name)]);
    if (n == null || !mounted) return null;
    if (choices[n].start != null) return choices[n].start;
    final now = DateTime.now().year;
    final y = await tilePick(both('Year', 'সাল'),
        [for (var i = 0; i < 3; i++) (Icons.event, '${now + i}')]);
    if (y == null || !mounted) return null;
    final m = await tilePick(both('Month', 'মাস'), [
      for (final name in monthNames(bangla)) (Icons.calendar_today, name)
    ]);
    if (m == null) return null;
    return calendarTable(now + y, m + 1, bangla);
  }

  Future<void> tableTool() async {
    final before = shapes;
    final made = await tableFlow(context, before, picked, widget.width,
        widget.height, newGroup(), (live) {
      if (mounted) {
        setState(() {
          picked = {};
          shapes = live;
        });
      }
    }, pickTable);
    if (!mounted) return;
    setState(() => shapes = before); // the preview is not an undo step
    if (made == null) return;
    if (made.next != null) change(made.next!);
    setState(() {
      picked = made.picked;
      nodeMode = false;
    });
  }

  List<(IconData, String, VoidCallback, bool)> moreItems() => [
        (Icons.qr_code_2, 'QR code', addQr, false),
        (Icons.hub_outlined, 'Make symbol', makeSymbol, false),
        (Icons.sync, 'Update symbol', updateSymbol, false),
        (Icons.business_center_outlined, 'Brand kit', brandSheet, false),
        (Icons.workspaces, both('Logo tools', 'লোগো টুল'), logoTools, false),
      ];

  void addMenu() => menu('Add', addItems());

  List<(IconData, String, VoidCallback, bool)> addItems() => [
        (Icons.table_chart_outlined, 'Table', tableTool, false),
        (Icons.image_outlined, 'Photo', addImage, false),
        (Icons.content_paste, both('Paste image', 'ছবি পেস্ট'), pasteImage,
            false),
        (Icons.interests_outlined, 'Elements', elementsSheet, false),
        (Icons.wallpaper, 'Background', backgroundSheet, false),
        (Icons.file_open_outlined, 'Import file', bringSvg, false),
        (Icons.auto_fix_high, both('Design trace', 'ডিজাইন ট্রেস'), traceDesign,
            false),
        ...moreItems(),
      ];

  void traceDesign() => designTrace(context, (note) {
        if (mounted) message(note);
      }, addTraced);

  /// A traced picture lands on this page: filling an empty one, a little
  /// smaller when there is work on it already.
  void addTraced(List<Shape> made, double w, double h) {
    if (!mounted) return;
    final empty = shapes.every((s) => s.locked);
    final k = math.min(widget.width / w, widget.height / h) *
        (empty ? 1.0 : 0.8);
    final from = Offset(w / 2, h / 2);
    final to = Offset(widget.width / 2, widget.height / 2);
    final group = newGroup();
    final first = shapes.length;
    change([
      ...shapes,
      for (final s in made) scaled(s, k, from, to).copy(group: group)
    ]);
    setState(() {
      tool = 'select';
      picked = {
        for (var i = first; i < shapes.length; i++)
          if (!shapes[i].hidden) i
      };
    });
    message(both('Traced picture added here', 'ট্রেস করা ছবি এই প্রজেক্টে এসেছে'));
  }

  /// A width and height typed by hand.
  Future<void> ownSize() async {
    var w = unitNumber(widget.width), h = unitNumber(widget.height);
    Widget box(String label, String start, ValueChanged<String> set) =>
        TextFormField(
          initialValue: start,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration:
              InputDecoration(labelText: label, suffixText: unitName),
          onChanged: set,
        );
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(both('Own size', 'নিজের মাপ')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          box(both('Width', 'প্রস্থ'), w, (v) => w = v),
          box(both('Height', 'উচ্চতা'), h, (v) => h = v),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('Cancel'))),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('OK'))),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    double? px(String t) {
      final v = double.tryParse(t.trim());
      return v == null || v <= 0
          ? null
          : (v * unitSize).roundToDouble().clamp(16.0, 16000.0);
    }

    final wide = px(w), tall = px(h);
    if (wide != null && tall != null) await resizeTo(wide, tall);
  }

  void combineMenu() {
    final n = picked.length;
    // lines only cut, so they do not count for Divide and Builder
    final solid = picked.where((i) => !shapes[i].isLine).length;
    final one = n == 1 ? shapes[picked.first] : null;
    final words = picked.any((i) => shapes[i].type == 'text');
    // a mask needs a closed shape to cut with
    final cutter = picked.any((i) =>
        !const ['text', 'image'].contains(shapes[i].type) && !shapes[i].isLine);
    final items = <(IconData, String, VoidCallback, bool)>[
      if (n > 1 && words && cutter)
        (Icons.filter_b_and_w, 'Mask', makeMask, false),
      if (n > 1 && !words) ...[
        (Icons.join_full, 'Unite', () => combine(0), false),
        (Icons.join_left, 'Minus Front', () => combine(1), false),
        (Icons.join_inner, 'Overlap', () => combine(2), false),
        (Icons.difference, 'Exclude', () => combine(3), false),
        if (solid > 0 && solid <= 4)
          (Icons.grid_view, 'Divide', divide, false),
        if (solid > 0 && solid <= 4)
          (Icons.construction, 'Builder', startBuilder, false),
        if (n == 2) (Icons.animation, 'Blend Steps', blendSheet, false),
        (Icons.filter_b_and_w, 'Mask', makeMask, false),
      ],
      if (one != null && one.isContainer)
        (Icons.call_split, 'Separate', separate, false),
    ];
    if (items.isEmpty) {
      message(words
          ? both('To mask text: press Multi and pick a closed shape too',
              'লেখা Mask করতে Multi চেপে একটি বন্ধ শেপও বাছুন')
          : both('Press Multi first and pick one more shape',
              'আগে Multi বোতাম চেপে আরেকটি শেপ বাছুন'));
      return;
    }
    menu('Combine', items);
  }

  void copyStyle() {
    styleClip = shapes[picked.first];
    message('Style copied. Select another shape, then Edit > Style > Paste style');
  }

  /// Colours, border and shadow of the copied shape, on everything selected.
  void pasteStyle() {
    final from = styleClip!;
    final paint = from.isLine ? from.stroke : from.color;
    final border = from.type == 'text' ? from.outline : from.width;
    edit((x) {
      if (x.locked) return x;
      final photo = x.type == 'image';
      var next = x.copy(
          stroke: x.isLine ? paint : from.stroke,
          opacity: from.opacity,
          shadow: from.shadow,
          blur: from.blur,
          shadowAngle: from.shadowAngle,
          shadowDark: from.shadowDark,
          shadowColor: from.shadowColor,
          blend: from.blend,
          dash: from.dash,
          join: from.join);
      // a photo has no fill colour to give or to take
      if (!x.isLine && !photo && from.type != 'image') {
        next = next.copy(
            color: paint,
            color2: from.color2,
            noGradient: from.color2 == null,
            stops: from.stops,
            turnColor: from.turnColor,
            radial: from.radial,
            hub: from.hub,
            over: from.over);
      }
      if (x.type == 'text') return next.copy(outline: border);
      // a line with no thickness would disappear
      return x.isLine && border == 0 ? next : next.copy(width: border);
    });
  }

  /// Type the exact place, size and turn of what is selected.
  Future<void> sizeInput() async {
    if (picked.any((i) => shapes[i].locked)) {
      return message('Unlock the shape first');
    }
    final one = picked.length == 1 ? shapes[picked.first] : null;
    final r = frame.$1;
    String show(double v) => v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2);
    final was = {
      'x': unitNumber(r.left),
      'y': unitNumber(r.top),
      'w': unitNumber(r.width),
      'h': unitNumber(r.height),
      'a': show((one?.angle ?? 0) * 180 / math.pi),
    };
    final now = {...was};
    // text and groups of shapes always keep their proportions
    final always = one == null || one.type == 'text';
    var keep = always;
    var changed = 'w';
    final wBox = TextEditingController(text: was['w']);
    final hBox = TextEditingController(text: was['h']);
    double? read(String key) =>
        double.tryParse(now[key]!.trim().replaceAll(',', '.'));

    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, setBox) {
        void sized(String key, String v) {
          now[key] = v;
          changed = key;
          final typed = read(key);
          if (!keep || typed == null || r.width <= 0 || r.height <= 0) return;
          final other = key == 'w' ? 'h' : 'w';
          now[other] = show(key == 'w'
              ? typed * r.height / r.width
              : typed * r.width / r.height);
          (other == 'w' ? wBox : hBox).text = now[other]!;
        }

        Widget box(String key, String label, [TextEditingController? by]) =>
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: TextFormField(
                  controller: by,
                  initialValue: by == null ? was[key] : null,
                  keyboardType: const TextInputType.numberWithOptions(
                      signed: true, decimal: true),
                  decoration: InputDecoration(labelText: label),
                  onChanged: (v) =>
                      by == null ? now[key] = v : sized(key, v),
                ),
              ),
            );

        return AlertDialog(
          scrollable: true,
          title: Text('${both('Size and place', 'মাপ ও অবস্থান')} ($unitName)'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              box('w', both('Width', 'প্রস্থ'), wBox),
              box('h', both('Height', 'উচ্চতা'), hBox),
            ]),
            Row(children: [box('x', 'X'), box('y', 'Y')]),
            if (one != null)
              Row(children: [box('a', both('Turn °', 'ঘূর্ণন °'))]),
            if (!always)
              SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(both('Keep proportions', 'অনুপাত ঠিক রাখুন')),
                  value: keep,
                  onChanged: (v) => setBox(() => keep = v)),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
            TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(tr('OK'))),
          ],
        );
      }),
    );
    // the closing dialog may still be using the two controllers
    Future.delayed(const Duration(seconds: 1), () {
      wBox.dispose();
      hBox.dispose();
    });
    if (ok != true || !mounted) return;

    // only what was typed is changed, so rounding never moves anything
    double factor(String key, double old) {
      final typed = now[key] == was[key] ? null : read(key);
      final v = typed == null ? null : typed * unitSize;
      return v == null || v < 1 || old < 0.001 ? 1 : math.min(v, 20000) / old;
    }

    double place(String key, double old) =>
        now[key] == was[key] || read(key) == null
            ? old
            : read(key)! * unitSize;

    var sx = factor('w', r.width), sy = factor('h', r.height);
    final to = Offset(place('x', r.left), place('y', r.top));
    if (keep) {
      final k = changed == 'w' && r.width >= 0.001 ? sx : sy;
      sx = sy = k;
    }
    final old = shapes;
    setState(() {
      if (one == null) {
        map((x) => scaled(x, sx, r.topLeft, to));
      } else {
        var next = one;
        if (sx != 1 || sy != 1) next = next.stretch(r.topLeft, sx, sy);
        next = next.shift(to - next.box.topLeft);
        final turned = now['a'] == was['a'] ? null : read('a');
        if (turned != null) next = next.copy(angle: turned * math.pi / 180);
        shapes = [...shapes]..[picked.first] = next;
      }
      // typing the same numbers is not a step to undo
      if (sx == 1 && sy == 1 && to == r.topLeft && now['a'] == was['a']) {
        shapes = old;
      }
      commit(old);
    });
  }

  void editMenu() => menu('Edit', editItems(), grouped: true);

  // ---------------- floating tools ----------------

  /// The names in English, so a saved tool is found in either language.
  List<String> englishNames(
      List<(IconData, String, VoidCallback, bool)> Function() items) {
    final bangla = look.bangla;
    look.bangla = false;
    final names = [for (final e in items()) e.$2];
    look.bangla = bangla;
    return names;
  }

  void toggleFloat(String name) {
    final now = [...look.floats];
    final at = now.indexWhere((f) => f.split('|').first == name);
    if (at >= 0) {
      now.removeAt(at);
      message(both('Floating button removed', 'ভাসমান বোতাম সরানো হলো'));
    } else if (now.length >= 5) {
      return message(both('5 floating buttons at most. Hold one to remove it',
          'সর্বোচ্চ ৫টি। একটি চেপে ধরে আগে সরান'));
    } else {
      // the first free place on the right edge
      final used = [for (final f in now) f.substring(f.indexOf('|') + 1)];
      final place = const ['1|0.05', '1|0.25', '1|0.45', '1|0.65', '1|0.85']
          .firstWhere((p) => !used.contains(p), orElse: () => '0|0.05');
      now.add('$name|$place');
      message(both('Now floating. Drag to move, hold to remove',
          'ভাসছে। টেনে সরান, চেপে ধরলে উঠে যাবে'));
    }
    changeLook(() => look.floats = now);
    setState(() {});
  }

  /// The floating tools that work on what is selected now.
  List<(String, IconData, String, VoidCallback, bool)> floatingTools() {
    final found = <(String, IconData, String, VoidCallback, bool)>[];
    for (final items in [editItems, effectItems]) {
      final names = englishNames(items);
      final shown = items();
      for (var i = 0; i < shown.length; i++) {
        final (icon, label, run, on) = shown[i];
        if (look.floats.any((f) => f.split('|').first == names[i])) {
          found.add((names[i], icon, label, run, on));
        }
      }
    }
    return found;
  }

  List<(IconData, String, VoidCallback, bool)> editItems() {
    final first = shapes[picked.first];
    final one = picked.length == 1 ? first : null;
    // closed shapes can hold a photo (text and photos have their own buttons)
    final holds = one != null &&
        !const ['text', 'image', 'clip'].contains(one.type) &&
        !one.isLine;
    return [
      if (holds) ...[
        (Icons.add_photo_alternate_outlined, 'Photo fill', photoFill, false),
        if (one.picture != null) ...[
          (Icons.control_camera, 'Adjust photo', adjustPhotoSheet, false),
          (
            Icons.hide_image_outlined,
            'No photo',
            () => edit((s) => s.copy(
                noPicture: true, crop: const Rect.fromLTRB(0, 0, 1, 1))),
            false
          ),
        ],
      ],
      if (one?.type == 'text') ...[
        (Icons.edit_note, 'Edit text', editText, false),
        (Icons.font_download_outlined, 'Font', fontSheet, false),
        (Icons.text_format, 'Text Style', textStyleSheet, false),
        (Icons.space_bar, 'Kerning', kerningSheet, first.fx.kern.isNotEmpty),
        (Icons.text_fields, 'Text FX', textFxSheet, first.fx.active),
        (Icons.looks, 'Curve', curveSheet, false),
        (Icons.highlight, 'Highlight', highlightSheet, first.fx.box != 0),
        (Icons.add_photo_alternate_outlined, 'Photo fill', photoFill, false),
        if (one?.picture != null)
          (
            Icons.hide_image_outlined,
            'No photo',
            () => edit((s) => s.copy(noPicture: true)),
            false
          ),
      ],
      if (picked.length == 2 &&
          picked.where((i) => shapes[i].type == 'text').length == 1)
        (Icons.route, 'On path', textOnPath, false),
      if (one?.type == 'image') ...[
        (Icons.photo_library_outlined, 'Change photo',
            () => putPhoto(picked.first), false),
        (Icons.crop, 'Crop', cropPhoto, false),
        (Icons.portrait, 'Remove BG', removeBackground, false),
        (Icons.cleaning_services, 'Eraser', erasePhoto, false),
      ],
      if (one?.type == 'text')
        (Icons.polyline, 'To Outline', textToOutline, false),
      (Icons.straighten, 'Size', sizeInput, false),
      if (one != null &&
          !one.isLine &&
          !const ['image', 'clip'].contains(one.type))
        (Icons.gradient, 'Gradient', startGradient, gradOn),
      if (one != null)
        (Icons.format_paint_outlined, 'Copy style', copyStyle, false),
      if (styleClip != null)
        (Icons.format_paint, 'Paste style', pasteStyle, false),
      if (picked.any((i) => shapes[i].type != 'text'))
        (Icons.vertical_split, 'Split', cutSheet, false),
      (Icons.motion_photos_on_outlined, 'Offset Path', offsetPathSheet, false),
      if (picked.any((i) => shapes[i].isLine))
        (Icons.link, 'Join', joinPicked, false),
      if (picked.any((i) => shapes[i].type != 'text'))
        (Icons.auto_graph, 'Smooth', smoothSheet, false),
      if (picked.any((i) => shapes[i].type != 'text'))
        (Icons.format_italic, 'Shear', shearSheet, false),
      (Icons.replay, 'Again', againSheet, false),
      if (picked.any((i) => canEdit(shapes[i]) && shapes[i].width > 0))
        (Icons.border_style, 'Border to Shape', outlineBorder, false),
      if (picked.any((i) => canEdit(shapes[i])))
        (Icons.transform, 'Distort', freeDistort, false),
      ...labItems,
      if (first.group != 0 &&
          first.group != inside &&
          picked.every((i) => shapes[i].group == first.group))
        (Icons.center_focus_strong, 'Isolate', isolate, false),
      (Icons.line_style, 'Border', () => colorSheet(1), first.dash > 0),
      (Icons.copy_all, 'Repeat', repeatSheet, false),
      if (one != null)
        (Icons.add_link, 'Link', linkSheet, one.link.isNotEmpty),
      if (const ['rect', 'image', 'poly'].contains(one?.type))
        (Icons.rounded_corner, 'Corner', cornerSheet, false),
      if (one != null && one.hasNodes)
        (
          Icons.control_point,
          'Points',
          () => setState(() {
                if (!nodeMode) makeEditable(picked.first);
                nodeMode = !nodeMode;
                chosenPoint = -1;
              }),
          nodeMode
        ),
    ];
  }

  /// Gradual see-through from one side or around the middle.
  void fadeSheet() {
    final open = [
      for (final i in picked)
        if (!shapes[i].locked) i
    ];
    if (open.isEmpty) {
      message('This shape is locked');
      return;
    }
    final first = shapes[open.first];
    // an older round "circle" fade opens as Radial
    var kind = first.fade == 0 ? 1 : math.min(first.fade, 2);
    var angle = first.fadeAngle % 360;
    var from = first.fadeFrom, to = first.fadeTo;
    var flip = first.fadeFlip;
    previewSheet(
      keepPicked: true,
      make: (old, ids) => [
        for (var i = 0; i < old.length; i++)
          if (ids.contains(i) && !old[i].locked)
            old[i].copy(
                fade: kind,
                fadeAngle: angle,
                fadeFrom: from,
                fadeTo: to,
                fadeFlip: flip)
          else
            old[i]
      ],
      controls: (redo, refresh) => [
        Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
          for (final (i, label) in [
            both('None', 'নেই'),
            both('Linear', 'সোজা'),
            both('Radial', 'রেডিয়াল'),
          ].indexed)
            ChoiceChip(
                label: Text(label),
                showCheckmark: false,
                selected: kind == i,
                onSelected: (_) {
                  kind = i;
                  redo();
                }),
        ]),
        if (kind == 1)
          Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
            for (final (icon, degrees) in const [
              (Icons.arrow_upward, 270.0),
              (Icons.arrow_downward, 90.0),
              (Icons.arrow_back, 180.0),
              (Icons.arrow_forward, 0.0),
            ])
              IconButton(
                  icon: Icon(icon,
                      color: angle == degrees ? _orange : Colors.white),
                  onPressed: () {
                    angle = degrees;
                    redo();
                  }),
          ]),
        if (kind > 1)
          Center(
            child: FilterChip(
                label: Text(both('Reverse', 'উল্টো')),
                selected: flip,
                onSelected: (v) {
                  flip = v;
                  redo();
                }),
          ),
        if (kind != 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Column(children: [
              if (kind == 1)
                _slider('${both('Angle', 'কোণ')} ${angle.round()}°', angle, 0,
                    360, (v) {
                  angle = v.roundToDouble();
                  redo();
                }),
              _slider('${both('Start', 'শুরু')} ${(from * 100).round()}%',
                  from, 0, 0.99, (v) {
                from = v;
                if (to < from + 0.01) to = from + 0.01;
                redo();
              }),
              _slider(
                  '${both('End', 'শেষ')} ${(to * 100).round()}%', to, 0.01, 1,
                  (v) {
                to = v;
                if (from > to - 0.01) from = to - 0.01;
                redo();
              }),
            ]),
          ),
      ],
    );
  }

  void effectMenu() => menu('Effect', effectItems());

  List<(IconData, String, VoidCallback, bool)> effectItems() {
    final first = shapes[picked.first];
    final one = picked.length == 1 ? first : null;
    return [
      (Icons.filter_drama_outlined, 'Shadow', shadowSheet, first.hasShadow),
      (Icons.contrast, 'Blend mode', effectSheet, false),
      (Icons.blur_on, 'Blur', blurSheet, first.blurStyle != 0),
      (Icons.waves, 'Warp/Pattern', decoSheet, first.deco.active),
      (Icons.palette_outlined, 'Recolor', recolorSheet, false),
      if (picked.any((i) => const ['text', 'image'].contains(shapes[i].type)))
        (Icons.dashboard_customize, both('Magic layout', 'ম্যাজিক লেআউট'),
            layoutMenu, false),
      if (picked.any((i) => const ['text', 'image'].contains(shapes[i].type)))
        (Icons.invert_colors, both('Colour match', 'রং মেলানো'), colorMatch,
            false),
      (Icons.auto_awesome_motion, both('More FX', 'আরও ইফেক্ট'), moreFx, false),
      if (one?.type == 'image')
        (Icons.wb_sunny, both('Enhance', 'উজ্জ্বল'), () => bake('enhance'), false),
      if (one?.type == 'image')
        (Icons.blur_circular, both('Blur behind', 'পেছন ঝাপসা'), blurBehind, false),
      if (one?.type == 'text')
        (Icons.visibility, both('Readable', 'পড়া-যায়'), autoReadable, false),
      if (one?.type == 'image')
        (Icons.person, both('Pop-out', 'পপ-আউট'), popOut, false),
      (Icons.opacity, 'Fade', fadeSheet, first.fade != 0),
      if (one?.type == 'image' || one?.picture != null)
        (Icons.photo_filter, 'Filter', filterSheet, false),
      if (one?.type == 'image')
        (Icons.sticky_note_2_outlined, 'Sticker', stickerSheet, one!.outline > 0),
    ];
  }

  void pickShape() {
    sheet((c, setSheet) {
      void update(VoidCallback f) {
        setState(f);
        setSheet(() {});
      }

      final sided = tool == 'polygon' || tool == 'star';
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: LayoutBuilder(builder: (context, limits) {
          final wide = (limits.maxWidth / 5).floorToDouble();
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 2),
                child: Text(tr('Shapes'),
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.bold)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Text(tr('Pick a shape, then drag on the page'),
                    style: const TextStyle(
                        fontSize: 11, color: Colors.white54)),
              ),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                    alignment: WrapAlignment.center,
                    runSpacing: 10,
                    children: [
                for (final e in _shapeTools.entries)
                  if (e.key != 'brush')
                    // lines in one colour, closed shapes in the other
                    menuTile(
                        e.value.$1,
                        e.value.$2,
                        groupColour(
                            const ['line', 'arrow'].contains(e.key) ? 1 : 0),
                        tool == e.key,
                        wide, () {
                      choose(e.key);
                      update(() => shapeTool = e.key);
                      // polygon and star stay open to set the sides
                      if (e.key != 'polygon' && e.key != 'star') {
                        Navigator.pop(c);
                      }
                    }),
                for (final (icon, label, name) in const [
                  (Icons.cyclone, 'Spiral', 'spiral'),
                  (Icons.grid_on, 'Grid Lines', 'gridlines'),
                ])
                  menuTile(icon, label, groupColour(1), tool == name, wide, () {
                    Navigator.pop(c);
                    lineToolSheet(name);
                  }),
              ])),
              if (sided) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
                  decoration: BoxDecoration(
                      color: Colors.white10,
                      borderRadius: BorderRadius.circular(14)),
                  child: tool == 'polygon'
                      ? _slider('${tr('Sides')} $sides', sides.toDouble(), 3,
                          12, (v) => update(() => sides = v.round()))
                      : Column(mainAxisSize: MainAxisSize.min, children: [
                          _slider('${tr('Points')} $tips', tips.toDouble(), 3,
                              20, (v) => update(() => tips = v.round())),
                          _slider(
                              '${both('Depth', 'গভীরতা')} ${((1 - starInner) * 100).round()}%',
                              1 - starInner,
                              0.1,
                              0.85,
                              (v) => update(() => starInner = 1 - v)),
                        ]),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                      onPressed: () => Navigator.pop(c),
                      child: Text(tr('Done'))),
                ),
              ],
            ],
          );
        }),
      );
    });
  }

  void repeatSheet() {
    if (picked.isEmpty) return;
    var count = 6, way = 0;
    var gap = 20.0;
    final group = newGroup();
    previewSheet(
      keepPicked: true,
      make: (old, ids) => repeated(old, ids, count, way, group, gap),
      controls: (redo, refresh) => [
        Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
          for (final (i, label) in const ['Circle', 'Row', 'Column'].indexed)
            ChoiceChip(
                label: Text(label),
                selected: way == i,
                onSelected: (_) {
                  way = i;
                  redo();
                }),
        ]),
        _slider('Total $count', count.toDouble(), 2, 24, (v) {
          count = v.round();
          redo();
        }),
        // a circle is spaced by its count; rows and columns by this
        if (way != 0)
          _slider('${both('Gap', 'ফাঁক')} ${gap.round()}', gap, 0, 200, (v) {
            gap = v.roundToDouble();
            redo();
          }),
      ],
    );
  }

  /// way: 0 = around the page centre, 1 = to the right, 2 = downwards
  List<Shape> repeated(
      List<Shape> old, List<int> ids, int count, int way, int group,
      double gap) {
    final chosen = [for (final i in ids) old[i]];
    final r = chosen.map((s) => s.visual).reduce((a, b) => a.expandToInclude(b));
    final centre = Offset(widget.width / 2, widget.height / 2);
    return [
      ...old,
      for (var k = 1; k < count; k++)
        for (final x in chosen)
          (way == 0
                  ? x.spin(centre, k * 2 * math.pi / count)
                  : x.shift(way == 1
                      ? Offset((r.width + gap) * k, 0)
                      : Offset(0, (r.height + gap) * k)))
              .copy(group: x.group == 0 ? 0 : x.group + group * k)
    ];
  }

  /// open: 0 = fill, 1 = border
  /// The colours that the picked shape has to stand apart from.
  Future<Around> aroundPicked() async {
    try {
      return await coloursAround(shapes, picked.isEmpty ? -1 : picked.first,
          Size(widget.width, widget.height));
    } catch (_) {
      return (found: <int>[], onText: false);
    }
  }

  /// The ready colours, and the eyedropper when [dropper] is given.
  Widget swatches(ValueChanged<Color> paint, {VoidCallback? dropper}) =>
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final v in const [
          0x00000000, 0xFF000000, 0xFF4A4A52, 0xFF8E8E96, 0xFFFFFFFF, //
          0xFFE53935, 0xFFE8551B, 0xFFF5A623, 0xFFF4D026, 0xFF46A75A,
          0xFF13A594, 0xFF2B7FFF, 0xFF4A4FCF, 0xFF9B51E0, 0xFFE0449A,
          0xFF8B5E3C, 0xFFF2C8B0,
        ])
          GestureDetector(
            onTap: () => paint(Color(v)),
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                  color: Color(v),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.white24)),
              child: v == 0
                  ? const Icon(Icons.block, size: 18, color: Colors.red)
                  : null,
            ),
          ),
        if (dropper != null)
          IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.colorize),
              onPressed: dropper),
      ]);

  /// Colours that read well here, with what they were matched to.
  Widget suggested(Around around, ValueChanged<Color> paint) {
    final list = suggestColours(around.found);
    if (list.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(both('Suggested colours', 'সাজেস্টেড কালার'),
              style:
                  const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
                around.onText
                    ? both('to match the text', 'লেখার রং দেখে')
                    : both('to match the background', 'পটভূমি দেখে'),
                style: const TextStyle(fontSize: 11, color: Colors.white54)),
          ),
          // the colours that were found
          for (final v in around.found)
            Container(
              width: 12,
              height: 12,
              margin: const EdgeInsets.only(left: 4),
              decoration: BoxDecoration(
                  color: Color(v),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white38)),
            ),
        ]),
        const SizedBox(height: 8),
        Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final v in list) dot(v, paint)]),
      ]),
    );
  }

  /// Opened by tapping a dot of the gradient: changes that end's colour.
  Future<void> stopSheet(int end) async {
    final old = shapes;
    final around = await aroundPicked();
    if (!mounted || !gradOn) return;
    await sheet((c, setSheet) {
      final x = layerOf(shapes[picked.first]);
      final list = x.stopList;
      // the first dot is the first colour (the centre of a round gradient)
      final at = end == 1 ? list.length - 1 : 0;
      void paint(Color v) {
        setState(() {
          final next = [...list]..[at] = (list[at].$1, v);
          map((s) => onLayer(
              s,
              (l) => l.copy(
                  color: next.first.$2,
                  color2: next.last.$2,
                  stops: [
                    for (final e in next) ...[
                      e.$1,
                      e.$2.toARGB32().toDouble()
                    ]
                  ])));
        });
        setSheet(() {});
      }

      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Row(children: [
            Expanded(
                child: Text(both('Gradient colour', 'গ্রেডিয়েন্টের রং'),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold))),
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: _orange, foregroundColor: Colors.black),
                onPressed: () => Navigator.pop(c),
                child: Text(tr('Done'))),
          ]),
          const SizedBox(height: 10),
          swatches(paint, dropper: () {
            setState(() {
              picking = 0;
              dropStop = at;
            });
            Navigator.pop(c);
          }),
          suggested(around, paint),
          const SizedBox(height: 10),
          ColorPicker(list[at].$2, paint, key: ValueKey('end$end')),
        ],
      );
    });
    if (mounted) setState(() => commit(old));
  }

  Future<void> colorSheet([int open = 0, int stop = 0]) async {
    final old = shapes;
    final part = open;
    var tab = 0; // fill: colour, linear, radial; border: colour, options
    var at = stop; // chosen gradient stop
    var page = 0; // gradient pop-up: 0 colours, 1 direction
    var shelf = 0; // Color tab: 0 saved and recent, 1 palettes, 2 more
    if (part == 0 && picked.isNotEmpty) {
      if (!shapes[picked.first].hasOver) gradLayer = 0;
      final x = layerOf(shapes[picked.first]);
      if (x.color2 != null) tab = x.radial ? 2 : 1;
    }
    final around = await aroundPicked();
    if (!mounted) return;
    await sheet((c, setSheet) {
      final s = picked.isEmpty ? null : shapes[picked.first];
      final lineOnly = s?.isLine ?? false;
      void apply(VoidCallback defaults, Shape Function(Shape) action) {
        setState(() {
          defaults();
          map(action);
        });
        setSheet(() {});
      }

      void paint(Color v) => apply(() => paintPart(part, v), (x) => x);

      Widget chips(List<String> names, int now, ValueChanged<int> pick) => Wrap(
            spacing: 6,
            children: [
              for (final (i, name) in names.indexed)
                ChoiceChip(
                    showCheckmark: false,
                    selectedColor: _orange.withValues(alpha: 0.3),
                    label: Text(name),
                    selected: now == i,
                    onSelected: (_) => pick(i)),
            ],
          );

      Widget labelled(String label, Widget child) => Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              SizedBox(
                  width: 56,
                  child: Text(label, style: const TextStyle(fontSize: 12))),
              Expanded(child: child),
            ]),
          );

      final width = s?.width ?? lineWidth;
      final colour = part == 1 || lineOnly
          ? (s?.stroke ?? stroke)
          : (s?.color ?? fill);

      // Fill: how see-through the whole shape is. Border: only the border.
      Widget opacitySlider() => part == 0
          ? _slider('Opacity', s?.opacity ?? opacity, 0, 1,
              (v) => apply(() => opacity = v, (x) => x.copy(opacity: v)))
          : _slider(
              'Opacity',
              (s?.stroke ?? stroke).a,
              0,
              1,
              (v) => apply(
                  () => stroke = stroke.withValues(alpha: v),
                  (x) => x.copy(
                      stroke: x.stroke.withValues(alpha: v),
                      width: x.width == 0 && v > 0
                          ? math.max(6, lineWidth)
                          : x.width)));

      // ready colours first, then the suggested ones, then the colour box
      Widget heading(String text) => Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 6),
            child: Align(
                alignment: Alignment.centerLeft,
                child: Text(text,
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.bold))),
          );

      // the colour box comes first, the rest sits in three tabs
      Widget shelves() => ColorPicker(colour, paint,
              key: const ValueKey('solid'),
              more: shelf == 2,
              middle: [
                const SizedBox(height: 8),
                Row(children: [
                  for (final (i, name) in [
                    both('Saved & recent', 'সেভ ও রিসেন্ট'),
                    both('Palettes', 'প্যালেট'),
                    both('More', 'আরও')
                  ].indexed)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: ChoiceChip(
                            showCheckmark: false,
                            selectedColor: _orange.withValues(alpha: 0.3),
                            label: Center(child: Text(name)),
                            selected: shelf == i,
                            onSelected: (_) => setSheet(() => shelf = i)),
                      ),
                    ),
                ]),
                if (shelf == 0) ...[
                  heading(both('Saved colours', 'সেভ করা রং')),
                  Align(
                      alignment: Alignment.centerLeft,
                      child: Palette(colour, paint)),
                  FutureBuilder<List<int>>(
                    future: recentColours(),
                    builder: (_, got) => Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(spacing: 8, runSpacing: 8, children: [
                        if (got.data?.isNotEmpty ?? false) Text(tr('Recent')),
                        for (final v in got.data ?? <int>[]) dot(v, paint),
                      ]),
                    ),
                  ),
                ],
                if (shelf == 1) ...[
            ExpansionTile(
                title: Text(tr('Ready palettes'),
                    style: const TextStyle(fontSize: 13)),
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                children: [paletteRows(onColour: paint)]),
            suggested(around, paint),
                ],
              ]);

      List<Widget> solid() => [
            swatches(paint, dropper: () {
              setState(() {
                picking = part;
                dropStop = -1;
              });
              Navigator.pop(c);
            }),
            const SizedBox(height: 6),
            opacitySlider(),
            const SizedBox(height: 6),
            shelves(),
          ];

      List<Widget> gradient() {
        if (s == null) return [Text(both('Select a shape first', 'আগে একটি শেপ সিলেক্ট করুন'))];
        final g = layerOf(s);
        final list = g.stopList;
        if (at >= list.length) at = 0;
        void put(List<(double, Color)> next, [int? keep]) {
          final sorted = [...next]..sort((a, b) => a.$1.compareTo(b.$1));
          if (keep != null) at = sorted.indexOf(next[keep]);
          apply(() {}, (x) => onLayer(x, (l) => l.copy(
              color: sorted.first.$2,
              color2: sorted.last.$2,
              radial: tab == 2,
              stops: [
                for (final e in sorted) ...[e.$1, e.$2.toARGB32().toDouble()]
              ])));
        }

        void choose(int layer) {
          gradLayer = layer;
          at = 0;
          if (layer == 1) {
            // a new top layer: white that fades away
            apply(
                () {},
                (x) => x.hasOver || x.color2 == null || x.isLine ||
                        x.type == 'text'
                    ? x
                    : x.copy(over: [
                        0, 45, 0.5, 0.5, 0.7, //
                        0, 0xFFFFFFFF.toDouble(), 0.6, 0x00FFFFFF.toDouble()
                      ]));
          } else {
            setState(() {});
          }
          if (picked.isEmpty) return;
          tab = layerOf(shapes[picked.first]).radial ? 2 : 1;
          setSheet(() {});
        }

        final count = s.uppers.length; // layers above the bottom one
        final chosen = math.min(gradLayer, count);
        final canAdd =
            count < 5 && g.color2 != null && !s.isLine && s.type != 'text';

        void showLayer() {
          at = 0;
          tab = layerOf(shapes[picked.first]).radial ? 2 : 1;
          setSheet(() {});
        }

        void addLayer() {
          gradLayer = count + 1;
          apply(
              () {},
              (x) => x.color2 == null ||
                      x.isLine ||
                      x.type == 'text' ||
                      x.uppers.length >= 5
                  ? x
                  : x.withLayers([
                      ...x.overs,
                      [
                        0, (45 + 90.0 * x.uppers.length) % 360, 0.5, 0.5, 0.7, //
                        0, 0xFFFFFFFF.toDouble(), 0.6, 0x00FFFFFF.toDouble()
                      ]
                    ]));
          showLayer();
        }

        // the chosen layer goes; with the bottom one chosen, the top one goes
        void removeLayer() {
          final gone = chosen == 0 ? count : chosen;
          gradLayer = chosen == 0 ? 0 : chosen - 1;
          apply(
              () {},
              (x) => gone > x.uppers.length
                  ? x
                  : x.withLayers([...x.overs]..removeAt(gone - 1)));
          showLayer();
        }

        void move(int k, double v) => apply(
            () {},
            (x) => onLayer(
                x, (l) => l.copy(hub: [...l.centre]..[k] = v)));

        return [
          Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
            for (final g in gradientSets)
              GestureDetector(
                onTap: () {
                  at = 0;
                  put([(0.0, Color(g[0])), (1.0, Color(g[1]))]);
                },
                child: Container(
                    width: 44,
                    height: 30,
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        gradient: LinearGradient(
                            colors: [Color(g[0]), Color(g[1])]))),
              ),
            IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.colorize),
                onPressed: () {
                  setState(() {
                    picking = 0;
                    dropStop = at;
                  });
                  Navigator.pop(c);
                }),
          ]),
          opacitySlider(),
          if (s.type != 'text')
            Row(children: [
              Expanded(
                child: Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      chips([
                        for (var i = 0; i <= math.max(1, count); i++)
                          both('Layer ${i + 1}',
                              'স্তর ${const ['১', '২', '৩', '৪', '৫', '৬'][i]}')
                      ], chosen, choose),
                      IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add),
                          onPressed: canAdd ? addLayer : null),
                    ]),
              ),
              if (s.hasOver)
                IconButton(
                    icon: const Icon(Icons.delete_outline),
                    onPressed: removeLayer),
            ]),
          const SizedBox(height: 8),
          Container(
              height: 36,
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  gradient: LinearGradient(
                      colors: [for (final e in list) e.$2],
                      stops: [for (final e in list) e.$1]))),
          const SizedBox(height: 8),
          Row(children: [
            for (final (i, name) in [
              both('Colour', 'রং'),
              both('Direction', 'দিক')
            ].indexed)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: ChoiceChip(
                      showCheckmark: false,
                      selectedColor: _orange.withValues(alpha: 0.3),
                      label: Center(child: Text(name)),
                      selected: page == i,
                      onSelected: (_) => setSheet(() => page = i)),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          if (page == 0) ...[
          Row(children: [
            Expanded(
              child: Wrap(spacing: 6, children: [
                for (final (i, e) in list.indexed)
                  ChoiceChip(
                      showCheckmark: false,
                      avatar: CircleAvatar(backgroundColor: e.$2),
                      label: Text('${(e.$1 * 100).round()}%'),
                      selected: at == i,
                      onSelected: (_) => setSheet(() => at = i)),
              ]),
            ),
            IconButton(
                icon: const Icon(Icons.add),
                onPressed: list.length >= 6
                    ? null
                    : () => put(
                        [...list, (0.5, list[at].$2)], list.length)),
            IconButton(
                icon: const Icon(Icons.swap_horiz),
                onPressed: () =>
                    put([for (final e in list) (1 - e.$1, e.$2)])),
            IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: list.length <= 2
                    ? null
                    : () => put([...list]..removeAt(at))),
          ]),
          _slider('Position', list[at].$1, 0, 1,
              (v) => put([...list]..[at] = (v, list[at].$2), at)),
          const SizedBox(height: 8),
          ColorPicker(list[at].$2,
              (v) => put([...list]..[at] = (list[at].$1, v), at),
              key: ValueKey('stop$gradLayer-$at')),
          ],
          if (page == 1) ...[
          if (tab == 2) ...[
            _slider(both('Centre ↔', 'কেন্দ্র ↔'), g.centre[0], -0.5, 1.5,
                (v) => move(0, v)),
            _slider(both('Centre ↕', 'কেন্দ্র ↕'), g.centre[1], -0.5, 1.5,
                (v) => move(1, v)),
            _slider(both('Size', 'মাপ'), g.centre[2], 0.1, 3, (v) => move(2, v)),
          ],
          if (tab == 1) ...[
            _slider('Angle ${g.turnColor.round()}°', g.turnColor, 0, 360,
                (v) => apply(() {},
                    (x) => onLayer(x, (l) => l.copy(turnColor: v)))),
            chips(const ['→', '↘', '↓', '↙', '←', '↑'],
                const [0, 45, 90, 135, 180, 270].indexOf(g.turnColor.round()),
                (i) => apply(
                    () {},
                    (x) => onLayer(
                        x,
                        (l) => l.copy(
                            turnColor: const [0.0, 45.0, 90.0, 135.0, 180.0, 270.0][i])))),
          ],
          ],
        ];
      }

      // stroke choices as pictures with a small name under each
      Widget pictured(String title, int group, List<String> names, int now,
              ValueChanged<int> pick) =>
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              heading(title),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final (i, name) in names.indexed)
                  Semantics(
                    button: true,
                    selected: now == i,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => pick(i),
                      child: Container(
                        width: 52,
                        height: 50,
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                            color: now == i
                                ? _orange.withValues(alpha: 0.3)
                                : null,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: now == i ? _orange : Colors.white24)),
                        child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              CustomPaint(
                                  size: const Size(28, 20),
                                  painter: _StrokeIcon(group, i)),
                              const SizedBox(height: 2),
                              FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(name,
                                      style: const TextStyle(fontSize: 10))),
                            ]),
                      ),
                    ),
                  ),
              ]),
            ]),
          );

      List<Widget> options() => [
            _slider(sizeText(width), width, 0, 60,
                (v) => apply(() => lineWidth = v, (x) => x.copy(width: v))),
            if (s != null)
              pictured('Width', 0, 
                      const [
                        'Even',
                        'Taper both',
                        'Taper start',
                        'Taper end',
                        'Swell',
                        'Custom'
                      ],
                      s.profile >= 100 ? 5 : s.profile,
                      (i) => apply(
                          () {},
                          (x) => x.copy(
                              // 10 at all five places: an even line
                              profile: i < 5
                                  ? i
                                  : (x.profile >= 100
                                      ? x.profile
                                      : packWidths(List.filled(5, 10))),
                              width: x.width == 0 ? 8 : x.width))),
            if (s != null && s.profile >= 100)
              for (final (k, name) in const [
                'Start',
                '25%',
                'Middle',
                '75%',
                'End'
              ].indexed)
                _slider(
                    '$name  ${widthPoints(s.profile)[k] * 10}%',
                    widthPoints(s.profile)[k].toDouble(),
                    0,
                    20,
                    (v) => apply(
                        () {},
                        (x) => x.copy(
                            profile: packWidths(widthPoints(x.profile)
                              ..[k] = v.round())))),
            pictured('Line', 1, 
                    const ['Solid', 'Dash', 'Long', 'Dots', 'Dash-dot'],
                    s?.dash ?? lineStyle,
                    (i) => apply(
                        () => lineStyle = i,
                        (x) => x.copy(
                            dash: i, width: x.width == 0 ? 4 : x.width))),
            pictured('Corner', 2, const ['Round', 'Miter', 'Bevel'], s?.join ?? lineJoin,
                    (i) => apply(() => lineJoin = i, (x) => x.copy(join: i))),
            if (s != null) ...[
              pictured('Cap', 3, const ['Round', 'Butt', 'Square'], s.cap,
                      (i) => apply(() {}, (x) => x.copy(cap: i))),
              if (!lineOnly)
                pictured('Side', 4, const ['Center', 'Inside', 'Outside'], s.side,
                        (i) => apply(() {}, (x) => x.copy(side: i)))
              else ...[
                for (final start in [true, false])
                  labelled(
                      start ? 'Start' : 'End',
                      chips(
                          const ['—', '▶', '●', '■', '◆'],
                          start ? s.headA : s.headB,
                          (i) => apply(
                              () {},
                              (x) => start
                                  ? x.copy(headA: i)
                                  : x.copy(headB: i)))),
                _slider('End ${(s.headSize * 100).round()}%', s.headSize, 0.5, 3,
                    (v) => apply(() {}, (x) => x.copy(headSize: v))),
              ],
            ],
          ];

      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Row(children: [
            Expanded(
                child: Text(part == 0 ? 'Fill' : 'Border',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold))),
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: _orange, foregroundColor: Colors.black),
                onPressed: () => Navigator.pop(c),
                child: Text(tr('Done'))),
          ]),
          if (part == 1 || !lineOnly)
            Align(
                alignment: part == 0 ? Alignment.center : Alignment.centerLeft,
                child: chips(
                part == 0
                    ? const ['Color', 'Linear', 'Radial']
                    : const ['Color', 'Stroke options'],
                tab, (i) {
              tab = i;
              if (part == 0 && s != null) {
                apply(
                    () {},
                    (x) => i == 0
                        ? x.copy(noGradient: true)
                        : onLayer(
                            x,
                            (l) => l.copy(
                                color2: l.color2 ?? Colors.white,
                                stops: l.color2 == null
                                    ? [
                                        0.0,
                                        l.color.toARGB32().toDouble(),
                                        1.0,
                                        0xFFFFFFFF.toDouble()
                                      ]
                                    : l.stops,
                                radial: i == 2)));
              } else {
                setSheet(() {});
              }
            })),
          const SizedBox(height: 10),
          ...(part == 1 ? (tab == 0 ? solid() : options()) : (tab == 0 || lineOnly ? solid() : gradient())),
        ],
      );
    });
    if (!mounted) return;
    addRecent(part == 1
        ? (picked.isEmpty ? stroke : shapes[picked.first].stroke)
        : (picked.isEmpty ? fill : shapes[picked.first].color));
    setState(() => commit(old));
  }

  /// Pick .ttf / .otf files from the phone and keep them in the app.
  Future<void> addFonts() async {
    try {
      final files = await openFiles();
      if (files.isEmpty) return;
      final prefs = await Store.getInstance();
      var added = 0;
      for (final file in files) {
        final bytes = await file.readAsBytes();
        if (!_isFont(bytes) || bytes.length > 6 * 1024 * 1024) continue;
        final family = file.name
            .replaceAll(RegExp(r'\.(ttf|otf|ttc)$', caseSensitive: false), '')
            .replaceAll(RegExp(r'''[<>&"']'''), '');
        if (family.isEmpty || builtInFonts.containsKey(family)) continue;
        final data = base64Encode(bytes);
        try {
          await _register(family, bytes);
        } catch (_) {
          continue;
        }
        await prefs.setString('font_$family', data);
        myFonts[family] = data;
        added++;
      }
      if (mounted) {
        message(added == 0
            ? 'Choose a .ttf or .otf file (up to 6 MB)'
            : '$added font added');
      }
    } catch (_) {
      if (mounted) message('Could not open the file');
    }
  }

  Future<void> removeFont(String family) async {
    final prefs = await Store.getInstance();
    await prefs.remove('font_$family');
    myFonts.remove(family);
  }

  Future<void> fontSheet() async {
    final old = shapes;
    final prefs = await Store.getInstance();
    List<String> saved(String k) => [
          for (final v in (prefs.getString(k) ?? '').split('|'))
            if (v.isNotEmpty) v
        ];
    final stars = saved('fonts_star'), recent = saved('fonts_recent');
    if (!mounted) return;
    await sheet((c, setSheet) {
      final s = shapes[picked.first];
      void apply(Shape Function(Shape) action) {
        setState(() => map((x) => x.type == 'text' ? action(x) : x));
        setSheet(() {});
      }

      void choose(String family) {
        if (family.isNotEmpty) {
          recent.remove(family);
          recent.insert(0, family);
          if (recent.length > 5) recent.removeLast();
          prefs.setString('fonts_recent', recent.join('|'));
        }
        apply((x) => x.copy(font: family));
      }

      void star(String family) {
        if (family.isEmpty) return;
        stars.contains(family) ? stars.remove(family) : stars.add(family);
        prefs.setString('fonts_star', stars.join('|'));
        setSheet(() {});
      }

      // the person's own words, when the font's group can show them
      final words = s.text.split('\n').first.trim();
      final bangla = RegExp('[\u0980-\u09FF]').hasMatch(words);
      String sample(String group) {
        if (group == 'Bangla') return bangla ? words : 'ভেক্টর প্লাস';
        if (group == 'English') {
          return bangla || words.isEmpty ? 'Vector Plus' : words;
        }
        return words.isEmpty ? 'Vector Plus' : words;
      }

      Widget card(String family) {
        final built = builtInFonts[family];
        final mine = myFonts.containsKey(family);
        return Container(
          height: 76,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: s.font == family ? _orange : Colors.white24,
                width: s.font == family ? 2 : 1),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => choose(family),
            onLongPress: () => star(family),
            child: Padding(
              padding: const EdgeInsets.only(left: 10, right: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text(built?.$1 ?? family,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 11, color: Colors.white60))),
                    if (mine)
                      InkResponse(
                        onTap: () async {
                          await removeFont(family);
                          if (c.mounted) setSheet(() {});
                        },
                        child: const Padding(
                            padding: EdgeInsets.all(5),
                            child: Icon(Icons.delete_outline, size: 18)),
                      ),
                    if (family.isNotEmpty)
                      InkResponse(
                        onTap: () => star(family),
                        child: Padding(
                            padding: const EdgeInsets.all(5),
                            child: Icon(
                                stars.contains(family)
                                    ? Icons.star
                                    : Icons.star_border,
                                size: 18)),
                      )
                    else
                      const SizedBox(height: 28),
                  ]),
                  Expanded(
                    child: Text(sample(built?.$2 ?? ''),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.clip,
                        style: TextStyle(
                            fontSize: 21,
                            height: 1.4,
                            fontFamily: family.isEmpty ? null : family)),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      // a heading and its fonts, two in a row
      List<Widget> group(String text, Iterable<String> families) {
        final list = [
          for (final f in families)
            if (builtInFonts.containsKey(f) || myFonts.containsKey(f)) f
        ];
        if (list.isEmpty) return [];
        return [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
            child: Text(text, style: TextStyle(color: _orange)),
          ),
          for (var i = 0; i < list.length; i += 2)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(child: card(list[i])),
                const SizedBox(width: 8),
                Expanded(
                    child: i + 1 < list.length
                        ? card(list[i + 1])
                        : const SizedBox()),
              ]),
            ),
        ];
      }

      Iterable<String> built(String g) => [
            for (final f in builtInFonts.entries)
              if (f.value.$2 == g) f.key
          ];

      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Row(children: [
            FilterChip(
                label: Text(tr('Bold')),
                selected: s.bold,
                onSelected: (v) => apply((x) => x.copy(bold: v))),
            const SizedBox(width: 8),
            FilterChip(
                label: Text(tr('Italic')),
                selected: s.italic,
                onSelected: (v) => apply((x) => x.copy(italic: v))),
            const Spacer(),
            ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(both('Phone font', 'ফোনের ফন্ট')),
                onPressed: () async {
                  await addFonts();
                  if (c.mounted) setSheet(() {});
                }),
          ]),
          ...group(both('Favourite', 'পছন্দের'), stars),
          ...group(both('Recent', 'সাম্প্রতিক'), recent),
          ...group(both('My fonts', 'আমার ফন্ট'), myFonts.keys),
          ...group(both('Bangla', 'বাংলা'), built('Bangla')),
          ...group('English', built('English')),
          ...group(both('Phone', 'ফোন'), built('Phone')),
        ],
      );
    });
    if (mounted) setState(() => commit(old));
  }

  Widget _slider(String label, double value, double min, double max,
          ValueChanged<double> onChanged,
          {ValueChanged<double>? onEnd}) =>
      SizedBox(
        height: 40,
        child: Row(children: [
          SizedBox(
              width: 88,
              child: Text(trNumbered(label),
                  style: const TextStyle(fontSize: 12))),
          Expanded(
              child: Slider(
                  min: min,
                  max: max,
                  value: value.clamp(min, max).toDouble(),
                  onChanged: onChanged,
                  onChangeEnd: onEnd)),
        ]),
      );

  /// Outline, gaps and alignment of text.
  Future<void> textStyleSheet() async {
    final old = shapes;
    await sheet((c, setSheet) {
      final s = shapes[picked.first];
      void apply(Shape Function(Shape) action) {
        setState(() => map((x) => x.type == 'text' ? action(x) : x));
        setSheet(() {});
      }

      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, icon: Icon(Icons.format_align_left)),
              ButtonSegment(value: 1, icon: Icon(Icons.format_align_center)),
              ButtonSegment(value: 2, icon: Icon(Icons.format_align_right)),
              ButtonSegment(value: 3, icon: Icon(Icons.format_align_justify)),
            ],
            selected: {s.textAlign},
            // justify needs a box to fill
            onSelectionChanged: (v) => apply((x) => x.copy(
                textAlign: v.first,
                wrap: v.first == 3 && x.wrap == 0
                    ? math.min(x.textPainter.width, widget.width * 0.9)
                    : x.wrap)),
          ),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            menuTile(Icons.format_underlined, 'Underline', _orange,
                s.underline, 92,
                () => apply((x) => x.copy(underline: !s.underline))),
            menuTile(Icons.format_strikethrough, 'Strikethrough', _orange,
                s.strike, 92, () => apply((x) => x.copy(strike: !s.strike))),
            menuTile(
                Icons.wrap_text,
                'Text box',
                _orange,
                s.wrap > 0,
                92,
                () => apply((x) => x.copy(
                    wrap: s.wrap == 0
                        ? math.min(x.textPainter.width, widget.width * 0.8)
                        : 0,
                    textAlign:
                        s.wrap > 0 && x.textAlign == 3 ? 0 : x.textAlign))),
          ]),
          const SizedBox(height: 8),
          if (s.wrap > 0)
            _slider(both('Box width', 'বাক্সের চওড়া'), s.wrap, 40,
                widget.width * 1.5, (v) => apply((x) => x.copy(wrap: v))),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final color in const [
                Color(0xFF000000),
                Color(0xFFFFFFFF),
                Color(0xFFF44336),
                Color(0xFFFFC83D),
                Color(0xFF4CAF50),
                Color(0xFF2456D6),
                Color(0xFF6C3FD1),
              ])
                GestureDetector(
                  onTap: () => apply((x) => x.copy(
                      stroke: color,
                      outline: x.outline == 0 ? 8 : x.outline)),
                  child: CircleAvatar(
                      radius: 16,
                      backgroundColor: Colors.white54,
                      child:
                          CircleAvatar(radius: 14, backgroundColor: color)),
                ),
            ],
          ),
          const SizedBox(height: 4),
          _slider('Outline', s.outline, 0, 40,
              (v) => apply((x) => x.copy(outline: v))),
          const SizedBox(height: 8),
          _slider('Letters', s.spacing, -10, 60,
              (v) => apply((x) => x.copy(spacing: v))),
          _slider('Lines', s.lineHeight == 0 ? 1.2 : s.lineHeight, 0.7, 2.5,
              (v) => apply((x) => x.copy(lineHeight: v))),
        ],
      );
    });
    if (mounted) setState(() => commit(old));
  }

  /// Room between any two letters.
  Future<void> kerningSheet() async {
    final old = shapes;
    final i = picked.first;
    final letters = lettersOf(shapes[i].text);
    final gaps = [
      for (var g = 0; g + 1 < letters.length; g++)
        if (!letters[g].contains('\n') && !letters[g + 1].contains('\n')) g
    ];
    if (gaps.isEmpty || shapes[i].locked) {
      message(both('This needs unlocked text with two letters',
          'আনলক করা অন্তত দুই অক্ষরের লেখা লাগবে'));
      return;
    }
    var at = gaps.first;
    String seen(String letter) => letter.trim().isEmpty ? '␣' : letter;
    await sheet((c, setSheet) {
      final s = shapes[i];
      final most = math.max(20.0, s.size);
      void set(Map<int, double> kern) {
        setState(() => shapes = [...shapes]
          ..[i] = shapes[i].copy(fx: shapes[i].fx.copy(kern: kern)));
        setSheet(() {});
      }

      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(both('Pick two letters, then move the slider',
              'দুটি অক্ষর বেছে স্লাইডার টানুন')),
          const SizedBox(height: 8),
          Wrap(
              spacing: 6,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              children: [
                for (final g in gaps)
                  ChoiceChip(
                      label:
                          Text('${seen(letters[g])} | ${seen(letters[g + 1])}'),
                      selected: at == g,
                      onSelected: (_) => setSheet(() => at = g)),
              ]),
          _slider(
              '${both('Gap', 'ফাঁক')} ${(s.fx.kern[at] ?? 0).round()}',
              (s.fx.kern[at] ?? 0).clamp(-most / 2, most).toDouble(),
              -most / 2,
              most, (v) {
            final next = {...shapes[i].fx.kern, at: v.roundToDouble()};
            if (v.round() == 0) next.remove(at);
            set(next);
          }),
          Wrap(spacing: 8, children: [
            OutlinedButton(
                onPressed: () => set({...shapes[i].fx.kern}..remove(at)),
                child: Text(both('Reset this', 'এটি আগের মতো'))),
            OutlinedButton(
                onPressed: () => set({}),
                child: Text(both('Reset all', 'সব আগের মতো'))),
          ]),
        ]),
      );
    });
    if (mounted) setState(() => commit(old));
  }

  /// Presets, more outlines, glow and 3D.
  Future<void> textFxSheet() async {
    final old = shapes;
    await sheet((c, setSheet) {
      return TextFxPanel(shapes[picked.first], (action) {
        setState(() => map((x) => x.type == 'text' ? action(x) : x));
        setSheet(() {});
      });
    });
    if (mounted) setState(() => commit(old));
  }

  Future<void> cornerSheet() async {
    final old = shapes;
    final first = shapes[picked.first];
    final polygon = first.type == 'poly';
    final count = first.cornerCount;
    // the corners the slider changes
    var chosen = {for (var i = 0; i < count; i++) i};
    await sheet((c, setSheet) {
      final s = shapes[picked.first];
      final most = math.max(1.0, s.box.shortestSide / 2);
      Widget pick(String label, Set<int> corners) => ChoiceChip(
          label: Text(label),
          selected: chosen.length == corners.length &&
              chosen.containsAll(corners),
          onSelected: (_) => setSheet(() => chosen = {...corners}));
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
            pick(both('All', 'সব'), {for (var i = 0; i < count; i++) i}),
            if (polygon)
              for (var i = 0; i < count; i++)
                pick(both('Corner ${i + 1}', 'কোনা ${i + 1}'), {i})
            else ...[
              pick(both('Top', 'উপরে'), {0, 1}),
              pick(both('Bottom', 'নিচে'), {2, 3}),
              pick(both('Left', 'বামে'), {0, 3}),
              pick(both('Right', 'ডানে'), {1, 2}),
              pick(both('Top left', 'উপরে-বামে'), {0}),
              pick(both('Top right', 'উপরে-ডানে'), {1}),
              pick(both('Bottom left', 'নিচে-বামে'), {3}),
              pick(both('Bottom right', 'নিচে-ডানে'), {2}),
            ],
          ]),
          _slider('Corner', s.cornerRadii[chosen.first], 0, most, (v) {
            setState(() => map((x) => x.withRadii([
                  for (final (i, was) in x.cornerRadii.indexed)
                    chosen.contains(i) ? v : was
                ])));
            setSheet(() {});
          }),
          Text(
              both('On the page: turn on Alt, then drag one dot',
                  'পাতায় এক কোনা: Alt চালু করে ডটটি টানুন'),
              style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ]),
      );
    });
    if (mounted) setState(() => commit(old));
  }

  Future<void> shadowSheet() async {
    final old = shapes;
    await sheet((c, setSheet) {
      final s = shapes[picked.first];
      void apply(Shape Function(Shape) action) {
        setState(() => map(action));
        setSheet(() {});
      }

      Widget slider(String label, double value,
              ValueChanged<double> onChanged, [double max = 80]) =>
          Row(children: [
            SizedBox(width: 72, child: Text(label)),
            Expanded(
                child: Slider(
                    max: max,
                    value: value.clamp(0, max).toDouble(),
                    onChanged: onChanged)),
            SizedBox(
                width: 40,
                child: Text(
                    max == 1
                        ? '${(value * 100).round()}%'
                        : max == 360
                            ? '${value.round()}°'
                            : '${value.round()}',
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontSize: 12))),
          ]);

      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
              title: Text(tr('Shadow')),
              value: s.hasShadow,
              onChanged: (v) => apply(
                  (x) => x.copy(shadow: v ? 16 : 0, blur: v ? 16 : 0))),
          slider('Distance', s.shadow,
              (v) => apply((x) => x.copy(shadow: v))),
          slider('Soft', s.blur, (v) => apply((x) => x.copy(blur: v))),
          slider(both('Direction', 'দিক'), s.shadowAngle,
              (v) => apply((x) => x.copy(shadowAngle: v)), 360),
          slider(both('Darkness', 'গাঢ়'), s.shadowDark,
              (v) => apply((x) => x.copy(shadowDark: v)), 1),
          GridView.count(
              crossAxisCount: 8,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              mainAxisSpacing: 8,
              children: [
            for (final colour in <Color>[
              const Color(0xFF000000),
              const Color(0xFF64748B),
              const Color(0xFFFFFFFF),
              const Color(0xFFDC2626),
              const Color(0xFF2563EB),
              const Color(0xFFF97316), // orange
              const Color(0xFFFACC15), // yellow
              const Color(0xFF16A34A), // green
              const Color(0xFF84CC16), // lime
              const Color(0xFF0D9488), // teal
              const Color(0xFF38BDF8), // sky
              const Color(0xFF1E3A8A), // navy
              const Color(0xFF9333EA), // purple
              const Color(0xFFEC4899), // pink
              const Color(0xFF78350F), // brown
              s.color.withValues(alpha: 1),
            ])
              GestureDetector(
                  onTap: () =>
                      apply((x) => x.copy(shadowColor: colour)),
                  child: Center(
                      child: CircleAvatar(
                          radius: 16,
                          backgroundColor: Colors.grey,
                          child: CircleAvatar(
                              radius: 14, backgroundColor: colour)))),
          ]),
        ],
      );
    });
    if (mounted) setState(() => commit(old));
  }

  /// A coloured edge around a photo, like a sticker.
  Future<void> stickerSheet() async {
    final old = shapes;
    await sheet((c, setSheet) {
      final s = shapes[picked.first];
      void apply(Shape Function(Shape) action) {
        setState(() => map(action));
        setSheet(() {});
      }

      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
              title: Text(tr('Sticker border')),
              subtitle: Text(both('Use Remove BG first for a border around the cut-out', 'আগে Remove BG দিলে আকৃতি ঘিরে বর্ডার হবে')),
              value: s.outline > 0,
              onChanged: (v) => apply((x) => x.copy(
                  outline: v ? widget.width / 60 : 0,
                  stroke: v ? Colors.white : x.stroke))),
          Row(children: [
            SizedBox(width: 72, child: Text(tr('Size'))),
            Expanded(
                child: Slider(
                    max: 80,
                    value: s.outline.clamp(0, 80).toDouble(),
                    onChanged: (v) => apply((x) => x.copy(outline: v)))),
            SizedBox(
                width: 40,
                child: Text('${s.outline.round()}',
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontSize: 12))),
          ]),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final v in const [
                0xFFFFFFFF, 0xFF000000, 0xFFFFD166, 0xFFE53935, //
                0xFF2B7FFF, 0xFF46A75A, 0xFFE0449A,
              ])
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => apply((x) => x.copy(stroke: Color(v))),
                  child: CircleAvatar(radius: 17, backgroundColor: Color(v)),
                ),
            ],
          ),
        ],
      );
    });
    if (mounted) setState(() => commit(old));
  }

  /// Move the selection; locked shapes stay where they are.
  void moveBy(Offset d) {
    if (d == Offset.zero) return;
    edit((x) => x.locked ? x : x.shift(d));
  }

  /// column and row: 0, 1, 2 = a place on the page.
  void anchor(int column, int row) {
    final r = picked
        .map((i) => shapes[i].visual)
        .reduce((a, b) => a.expandToInclude(b));
    moveBy(Offset((widget.width - r.width) * column / 2 - r.left,
        (widget.height - r.height) * row / 2 - r.top));
  }

  /// Move: place on the page, one direction only, nudge, order and turn.
  void moveSheet() {
    // the page as it was when a slider or a held arrow started changing it,
    // so that one whole drag or hold is one step of Undo
    List<Shape>? heldFrom;
    var about = Offset.zero;
    var turnStart = 0.0, sizeStart = 1.0;
    void endHold() {
      final from = heldFrom;
      heldFrom = null;
      if (from != null && mounted) setState(() => commit(from));
    }

    sheet((c, setSheet) {
      void run(VoidCallback f) {
        f();
        setSheet(() {});
      }

      Widget button(IconData icon, String label, VoidCallback f) =>
          action(icon, label, () => run(f), width: 72);

      Widget square(Widget child, String tip, VoidCallback f,
              [double size = 48]) =>
          Padding(
            padding: const EdgeInsets.all(2),
            child: Tooltip(
              message: tip,
              child: Material(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => run(f),
                  child: SizedBox(
                      width: size, height: size, child: Center(child: child)),
                ),
              ),
            ),
          );

      // a small page with the object drawn where it will go
      Widget place(int column, int row) => square(
          Container(
            width: 26,
            height: 26,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
                border: Border.all(color: Colors.white38),
                borderRadius: BorderRadius.circular(3)),
            child: Align(
              alignment: Alignment(column - 1, row - 1),
              child: Container(width: 8, height: 8, color: _orange),
            ),
          ),
          'Place',
          () => anchor(column, row),
          40);

      // a tap moves once; holding keeps moving
      Widget arrow(IconData icon, String tip, double x, double y) => Padding(
            padding: const EdgeInsets.all(2),
            child: Material(
              color: Colors.white10,
              borderRadius: BorderRadius.circular(10),
              child: _HoldStep(
                  icon: icon,
                  size: const Size(40, 40),
                  iconSize: 24,
                  onTap: () => run(
                      () => moveBy(Offset(x, y) * nudgeStep.toDouble())),
                  onStart: () => heldFrom = shapes,
                  onStep: () {
                    final by = Offset(x, y) * nudgeStep.toDouble();
                    run(() => setState(
                        () => map((s) => s.locked ? s : s.shift(by))));
                  },
                  onEnd: endHold),
            ),
          );

      final anchors = Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          Column(mainAxisSize: MainAxisSize.min, children: [
            for (var row = 0; row < 3; row++)
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (var column = 0; column < 3; column++) place(column, row),
              ]),
          ]),
          Column(mainAxisSize: MainAxisSize.min, children: [
            arrow(Icons.keyboard_arrow_up, 'Up', 0, -1),
            Row(mainAxisSize: MainAxisSize.min, children: [
              arrow(Icons.keyboard_arrow_left, 'Left', -1, 0),
              const SizedBox(width: 44),
              arrow(Icons.keyboard_arrow_right, 'Right', 1, 0),
            ]),
            arrow(Icons.keyboard_arrow_down, 'Down', 0, 1),
          ]),
        ]),
        const SizedBox(height: 4),
        Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(tr('Step')),
              for (final n in const [1, 10, 50])
                ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    label: Text('$n px'),
                    selected: nudgeStep == n,
                    onSelected: (_) => run(() => nudgeStep = n)),
            ]),
      ]);

      final oneAxis = Column(children: [
        Wrap(children: [
          button(Icons.align_horizontal_left, 'Left', () => align(0)),
          button(Icons.align_horizontal_center, 'Center', () => align(1)),
          button(Icons.align_horizontal_right, 'Right', () => align(2)),
        ]),
        Wrap(children: [
          button(Icons.align_vertical_top, 'Top', () => align(3)),
          button(Icons.align_vertical_center, 'Middle', () => align(4)),
          button(Icons.align_vertical_bottom, 'Bottom', () => align(5)),
        ]),
        if (units.length >= 3)
          Wrap(children: [
            button(Icons.horizontal_distribute, 'Space ↔',
                () => distribute(true)),
            button(Icons.vertical_distribute, 'Space ↕',
                () => distribute(false)),
          ])
        else
          Text(both('Pick 3 or more items for equal gaps', 'সমান ফাঁকের জন্য ৩টি বা বেশি জিনিস বাছুন')),
      ]);

      final angle = picked.isEmpty
          ? 0.0
          : (shapes[picked.first].angle * 180 / math.pi) % 360;
      void turnTo(double degrees) {
        if (picked.isEmpty) return;
        if (heldFrom == null) {
          heldFrom = shapes;
          about = frame.$1.center;
          turnStart = shapes[picked.first].angle;
        }
        // holds at the upright places
        final near = (degrees / 90).round() * 90.0;
        final to = (degrees - near).abs() < 3 ? near : degrees.roundToDouble();
        final by = to * math.pi / 180 - turnStart;
        final from = heldFrom!;
        setState(() {
          final next = [...from];
          for (final i in picked) {
            if (!from[i].locked) next[i] = from[i].spin(about, by);
          }
          shapes = next;
        });
        setSheet(() {});
      }

      final turner = _slider('${both('Turn', 'ঘোরান')} ${angle.round()}°',
          angle, 0, 360, turnTo, onEnd: (_) => endHold());

      // the longer side of what is picked, for shapes, photos and text alike
      final long = picked.isEmpty ? 8.0 : frame.$1.longestSide;
      void sizeTo(double wanted) {
        if (picked.isEmpty) return;
        if (heldFrom == null) {
          heldFrom = shapes;
          about = frame.$1.center;
          sizeStart = math.max(1.0, frame.$1.longestSide);
        }
        final k = wanted / sizeStart;
        final from = heldFrom!;
        setState(() {
          final next = [...from];
          for (final i in picked) {
            final s = from[i];
            if (s.locked) continue;
            // one thing keeps its border; several grow as one picture
            next[i] = picked.length == 1
                ? s.stretch(s.box.center, k, k)
                : scaled(s, k, about, about);
          }
          shapes = next;
        });
        setSheet(() {});
      }

      final sizer = _slider(
          '${both('Size', 'মাপ')} ${long.round()}',
          long,
          8,
          math.max(long, math.max(widget.width, widget.height) * 1.5),
          sizeTo,
          onEnd: (_) => endHold());

      final arrange = Wrap(alignment: WrapAlignment.center, children: [
        button(Icons.flip_to_front, 'To front', () => order(2)),
        button(Icons.arrow_upward, 'Forward', () => order(1)),
        button(Icons.arrow_downward, 'Backward', () => order(-1)),
        button(Icons.flip_to_back, 'To back', () => order(-2)),
        button(Icons.flip, 'Flip ↔', () => flip(true)),
        button(Icons.swap_vert, 'Flip ↕', () => flip(false)),
        button(Icons.rotate_90_degrees_cw, 'Turn 90°', () {
          final center = frame.$1.center;
          edit((s) => s.spin(center, math.pi / 2));
        }),
        if (picked.length > 1)
          button(isGroup ? Icons.link_off : Icons.link,
              isGroup ? 'Ungroup' : 'Group', toggleGroup),
      ]);

      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        children: [
          Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
            for (final (i, name)
                in const ['Anchors', 'One axis', 'Arrange'].indexed)
              ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  label: Text(name),
                  selected: moveTab == i,
                  onSelected: (_) => run(() => moveTab = i)),
          ]),
          const SizedBox(height: 4),
          [anchors, oneAxis, arrange][moveTab],
          if (moveTab == 2) ...[sizer, turner],
        ],
      );
    }).then((_) => endHold());
  }

  /// Holding a layer: change its name or delete it.
  Future<void> layerOptions(int i, String shown) async {
    final layer = shapes[i];
    var name = shown;
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Layer')),
        content: TextFormField(
          initialValue: shown,
          maxLines: 1,
          decoration: InputDecoration(labelText: both('Name', 'নাম')),
          onChanged: (v) => name = v,
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pop(c, 'delete'),
            icon: const Icon(Icons.delete_outline),
            label: Text(tr('Delete')),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(c, 'rename'),
            icon: const Icon(Icons.edit_outlined),
            label: Text(tr('Save name')),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    // the list may have changed while the box was open
    final at = shapes.indexOf(layer);
    if (at < 0) return;
    if (choice == 'delete') {
      setState(() {
        picked = {};
        nodeMode = false;
      });
      change([...shapes]..removeAt(at));
    } else if (name.trim() != shown) {
      change([...shapes]..[at] = layer.copy(name: name.trim()));
    }
  }

  String layerName(int i) {
    final s = shapes[i];
    if (s.name == photoSlot) return inEnglish(s.name);
    if (s.name.isNotEmpty) return s.name;
    if (s.type == 'text') return s.text;
    final kind = switch (s.type) {
      'combo' => 'shape',
      'clip' => 'mask',
      _ => s.type,
    };
    return '$kind ${i + 1}${s.group != 0 ? '  (group)' : ''}';
  }

  /// Moves some layers, kept together, to a new place in the list. [top] is
  /// the list from the front; they land before [before], or at the back.
  List<Shape> _moved(List<int> block, int? before) {
    final top = [
      for (var i = shapes.length - 1; i >= 0; i--)
        if (!block.contains(i)) i
    ];
    top.insertAll(before == null ? top.length : top.indexOf(before), block);
    return [for (final i in top.reversed) shapes[i]];
  }

  void showLayers() {
    final open = <int>{}; // groups shown with all their layers
    sheet((c, setSheet) {
      void refresh(VoidCallback run) {
        run();
        setSheet(() {});
      }

      if (shapes.isEmpty) {
        return ListTile(title: Text(tr('No layers yet')));
      }
      // one row for every group; its layers follow when it is opened
      final members = <int, List<int>>{};
      for (var i = shapes.length - 1; i >= 0; i--) {
        if (shapes[i].group != 0) (members[shapes[i].group] ??= []).add(i);
      }
      bool shown(int g) => open.contains(g) || g == inside;
      final rows = <(int, List<int>)>[]; // group row (or 0) and its layers
      final done = <int>{};
      for (var i = shapes.length - 1; i >= 0; i--) {
        final g = shapes[i].group;
        final all = members[g];
        if (all == null || all.length < 2) {
          rows.add((0, [i]));
        } else if (done.add(g)) {
          rows.add((g, all));
          if (shown(g)) {
            for (final j in all) {
              rows.add((0, [j]));
            }
          }
        }
      }

      /// Puts the row [at] in front of the row that is at place [to].
      void move(int at, int to) {
        final (g, block) = rows[at];
        final others = [...rows]..removeAt(at);
        final before = others
            .skip(to)
            .expand((r) => r.$2)
            .cast<int?>()
            .firstWhere((j) => !block.contains(j), orElse: () => null);
        picked = {};
        change(_moved(block, before));
      }

      /// The next row in that direction which is not part of this one.
      int? neighbour(int at, int step) {
        final block = rows[at].$2;
        for (var k = at - step; k >= 0 && k < rows.length; k -= step) {
          if (!rows[k].$2.any(block.contains)) return k;
        }
        return null;
      }

      void stepRow(int at, int step) {
        final (g, block) = rows[at];
        final other = rows[neighbour(at, step)!].$2;
        final rest = [
          for (var i = shapes.length - 1; i >= 0; i--)
            if (!block.contains(i)) i
        ];
        int? before;
        if (step > 0) {
          before = other.first;
        } else {
          final after = rest.indexOf(other.last) + 1;
          before = after < rest.length ? rest[after] : null;
        }
        picked = {};
        change(_moved(block, before));
      }

      void setAll(List<int> block, Shape Function(Shape s) edit) {
        final next = [...shapes];
        for (final j in block) {
          next[j] = edit(next[j]);
        }
        change(next);
      }

      Widget groupRow(int at) {
        final (g, block) = rows[at];
        final given = block
            .map((j) => shapes[j].groupName)
            .firstWhere((n) => n.isNotEmpty, orElse: () => '');
        final hidden = block.every((j) => shapes[j].hidden);
        final locked = block.every((j) => shapes[j].locked);
        return ListTile(
          key: ValueKey('group $g'),
          selected: block.every(picked.contains),
          selectedColor: _orange,
          contentPadding: const EdgeInsets.only(left: 12, right: 4),
          horizontalTitleGap: 4,
          leading: Row(mainAxisSize: MainAxisSize.min, children: [
            ReorderableDragStartListener(
                index: at, child: const Icon(Icons.drag_handle)),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(shown(g) ? Icons.expand_more : Icons.chevron_right),
              onPressed: () => refresh(() {
                if (!open.remove(g)) open.add(g);
              }),
            ),
            SizedBox(
                width: 32,
                height: 32,
                child: CustomPaint(
                    painter: _ThumbPainter(shapes[block.first],
                        [for (final j in block.reversed) shapes[j]]))),
          ]),
          // hold the row to give the group a name
          onLongPress: () async {
            final name =
                await askName(context, both('Group name', 'গ্রুপের নাম'), given);
            if (name == null || !mounted) return;
            // the list may have changed while the box was open
            final now = [
              for (var j = 0; j < shapes.length; j++)
                if (shapes[j].group == g) j
            ];
            setAll(now, (s) => s.copy(groupName: name.trim()));
            if (c.mounted) setSheet(() {});
          },
          title: Text(
            '${given.isEmpty ? both('Group', 'গ্রুপ') : given} (${block.length})',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => refresh(() => setState(() {
                tool = 'select';
                picked = block.toSet();
                penIndex = -1;
                nodeMode = false;
              })),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final (icon, step) in const [
              (Icons.keyboard_arrow_up, 1),
              (Icons.keyboard_arrow_down, -1),
            ])
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(icon),
                onPressed: neighbour(at, step) == null
                    ? null
                    : () => refresh(() => stepRow(at, step)),
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(hidden ? Icons.visibility_off : Icons.visibility),
              onPressed: () => refresh(() {
                picked = {};
                setAll(block, (s) => s.copy(hidden: !hidden));
              }),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: Icon(locked ? Icons.lock : Icons.lock_open),
              onPressed: () =>
                  refresh(() => setAll(block, (s) => s.copy(locked: !locked))),
            ),
          ]),
        );
      }

      Widget layerRow(int at, int i) => ListTile(
              key: ValueKey(i),
              selected: picked.contains(i),
              selectedColor: _orange,
              // layers of an opened group stand a little to the right
              contentPadding: EdgeInsets.only(
                  left: members[shapes[i].group] != null &&
                          members[shapes[i].group]!.length > 1
                      ? 36
                      : 12,
                  right: 4),
              horizontalTitleGap: 8,
              leading: Row(mainAxisSize: MainAxisSize.min, children: [
                ReorderableDragStartListener(
                    index: at,
                    child: const Icon(Icons.drag_handle)),
                const SizedBox(width: 4),
                SizedBox(
                    width: 32,
                    height: 32,
                    child: CustomPaint(painter: _ThumbPainter(shapes[i]))),
              ]),
              title: Text(
                layerName(i),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onLongPress: () async {
                await layerOptions(i, layerName(i));
                if (c.mounted) setSheet(() {});
              },
              onTap: () => refresh(() => setState(() {
                    tool = 'select';
                    // inside an opened group a tap picks just that layer
                    picked = members[shapes[i].group] != null &&
                            members[shapes[i].group]!.length > 1
                        ? {i}
                        : groupOf(i);
                    penIndex = -1;
                    nodeMode = false;
                  })),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (icon, step) in const [
                    (Icons.keyboard_arrow_up, 1),
                    (Icons.keyboard_arrow_down, -1),
                  ])
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(icon),
                      onPressed: i + step < 0 || i + step >= shapes.length
                          ? null
                          : () => refresh(() {
                                final next = [...shapes];
                                next.insert(i + step, next.removeAt(i));
                                picked = {i + step};
                                change(next);
                              }),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(shapes[i].hidden
                        ? Icons.visibility_off
                        : Icons.visibility),
                    onPressed: () => refresh(() {
                      final next = [...shapes];
                      next[i] = next[i].copy(hidden: !next[i].hidden);
                      picked = {};
                      change(next);
                    }),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                        shapes[i].locked ? Icons.lock : Icons.lock_open),
                    onPressed: () => refresh(() {
                      final next = [...shapes];
                      next[i] = next[i].copy(locked: !next[i].locked);
                      change(next);
                    }),
                  ),
                ],
              ),
            );

      return ReorderableListView(
        shrinkWrap: true,
        buildDefaultDragHandles: false,
        onReorderItem: (from, to) => refresh(() => move(from, to)),
        children: [
          for (var at = 0; at < rows.length; at++)
            rows[at].$1 != 0 ? groupRow(at) : layerRow(at, rows[at].$2.first),
        ],
      );
    });
  }

  // ---------------- screen ----------------

  /// One line of the top menu: icon, name and a tick when it is on.
  Doc get docNow =>
      Doc(id, widget.width, widget.height, 0, [...shapes], clear: clear);

  /// Print colours on or off; the same switch as in Settings.
  Future<void> toggleProof() async {
    final on = !(look.proof && !viewRgb);
    setState(() => viewRgb = false);
    await changeLook(() => look.proof = on);
    if (on) await Proof.load();
    if (mounted) setState(() {});
  }

  /// The three-dots menu of the top bar.
  void topMenu() => menu(both('Menu', 'মেনু'), topItems());

  List<(IconData, String, VoidCallback, bool)> topItems() => [
        (Icons.straighten, both('Ruler', 'রুলার'),
            () => setState(() => ruler = !ruler), ruler),
        (Icons.grid_4x4, both('Grid + Snap', 'গ্রিড + স্ন্যাপ'),
            () => setState(() => grid = !grid), grid),
        (Icons.flip, both('Mirror', 'আয়না'),
            () => setState(() => mirror = !mirror), mirror),
        (Icons.filter_vintage_outlined, both('Radial', 'রেডিয়াল'), radialMenu,
            spokes != 0),
        (Icons.smart_display_outlined, both('Safe area', 'সেফ এরিয়া'),
            () => setState(() => safeArea = !safeArea), safeArea),
        (Icons.photo_size_select_small, both('Preview', 'ছোট প্রিভিউ'),
            () => smallPreview(context, docNow), false),
        (Icons.checkroom, both('Mockup', 'লোগো মকআপ'),
            () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => MockupScreen(docNow))),
            false),
        (Icons.dashboard_outlined, both('Artboard', 'আর্টবোর্ড'), pagesSheet,
            false),
        (Icons.aspect_ratio, both('Resize', 'মাপ বদল'), resizeSheet, false),
        (Icons.crop, both('Bleed marks', 'কাটার দাগ'), toggleMarks, look.marks),
        (Icons.bookmark_add_outlined, both('Template', 'টেমপ্লেট সেভ'),
            saveAsTemplate, false),
        (Icons.history, both('Versions', 'আগের ভার্সন'), versionSheet, false),
        (Icons.search, both('Find a tool', 'টুল খুঁজুন'), toolSearch, false),
        (Icons.print_outlined, both('CMYK preview', 'CMYK প্রিভিউ'), toggleProof,
            look.proof && !viewRgb),
        (Icons.fit_screen, '${both('Fit', 'ফিট')} ${(zoom * 100).round()}%',
            () => setState(() => fit(viewSize!)), false),
      ];

  void radialMenu() => menu(both('Radial', 'রেডিয়াল'), [
        for (final (count, label) in [
          (0, both('Off', 'বন্ধ')),
          (6, '×6'),
          (8, '×8'),
        ])
          (Icons.filter_vintage, label,
              () => setState(() => spokes = count), spokes == count),
        (Icons.tune, both('Choose', 'নিজে ঠিক করুন'), radialSheet,
            spokes != 0 && spokes != 6 && spokes != 8),
      ], back: topMenu);

  /// Any number of copies around the middle.
  void radialSheet() {
    sheet((c, setSheet) {
      final now = spokes == 0 ? 6 : spokes;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _slider(
              spokes == 0
                  ? both('Off', 'বন্ধ')
                  : '${both('Copies', 'কপি')} $spokes',
              now.toDouble(),
              2,
              24, (v) {
            setState(() => spokes = v.round());
            setSheet(() {});
          }),
          TextButton(
              onPressed: () {
                setState(() => spokes = 0);
                setSheet(() {});
              },
              child: Text(both('Turn off', 'বন্ধ করুন'))),
        ]),
      );
    });
  }

  void toggleMarks() {
    changeLook(() => look.marks = !look.marks);
    setState(() {});
    message(look.marks
        ? both('PDF will have bleed and crop marks',
            'PDF-এ bleed ও কাটার দাগ থাকবে')
        : both('PDF without bleed and crop marks',
            'PDF-এ bleed ও কাটার দাগ থাকবে না'));
  }

  void choose(String name) {
    final drawn = shapes;
    endPath();
    commit(drawn);
    penMode = 'draw';
    joinFrom = null;
    setState(() {
      picking = -1;
      tool = name;
      penIndex = -1;
      nodeMode = false;
      many = false;
      if (name != 'select') picked = {};
    });
  }

  Widget action(IconData icon, String label, VoidCallback onTap,
      {bool active = false, double width = 58}) {
    final color = active ? _orange : Colors.white;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: width,
        height: 52,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(tr(label),
                maxLines: 1,
                overflow: TextOverflow.clip,
                style: TextStyle(color: color, fontSize: 11)),
          ],
        ),
      ),
    );
  }

  Future<void> photoFill() async {
    final i = picked.first;
    final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85);
    if (file == null) return;
    final picture = await Picture.load(base64Encode(await file.readAsBytes()));
    if (!mounted) return;
    if (picture.image == null) return message('This photo could not be opened');
    picked = {i};
    edit((s) => s.copy(
        picture: picture, crop: const Rect.fromLTRB(0, 0, 1, 1)));
  }

  /// Zoom and move the photo that is inside a shape.
  Future<void> adjustPhotoSheet() async {
    final old = shapes;
    await sheet((c, setSheet) {
      final s = shapes[picked.first];
      final zoom = 1 / s.crop.width.clamp(0.25, 1);
      final x = (s.crop.center.dx - 0.5) * 2;
      final y = (s.crop.center.dy - 0.5) * 2;
      void place(double zoom, double x, double y) {
        setState(() => map((v) => v.copy(
            crop: Rect.fromCenter(
                center: Offset(0.5 + x / 2, 0.5 + y / 2),
                width: 1 / zoom,
                height: 1 / zoom))));
        setSheet(() {});
      }

      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _slider(tr('Zoom'), zoom, 1, 4, (v) => place(v, x, y)),
          _slider(tr('Left / Right'), x, -1, 1, (v) => place(zoom, v, y)),
          _slider(tr('Up / Down'), y, -1, 1, (v) => place(zoom, x, v)),
        ]),
      );
    });
    if (mounted) setState(() => commit(old));
  }

  Future<void> blurSheet() async {
    final old = shapes;
    await sheet((c, setSheet) {
      return BlurPanel(shapes[picked.first], (action) {
        setState(() => map(action));
        setSheet(() {});
      });
    });
    if (mounted) setState(() => commit(old));
  }

  /// The biggest photo on the page, or -1.
  int bigPhoto({bool lockedToo = false}) {
    var best = -1;
    var most = 0.0;
    for (var i = 0; i < shapes.length; i++) {
      final s = shapes[i];
      if (s.type != 'image' || s.hidden || (s.locked && !lockedToo)) continue;
      final area = s.box.width * s.box.height;
      if (area > most) {
        best = i;
        most = area;
      }
    }
    return best;
  }

  void layoutMenu() {
    final names = [
      both('Text left', 'লেখা বামে'),
      both('Text right', 'লেখা ডানে'),
      both('Top and bottom', 'উপরে-নিচে'),
      both('Text on top', 'লেখা উপরে'),
      both('Text below', 'লেখা নিচে'),
    ];
    menu(both('Magic layout', 'ম্যাজিক লেআউট'), [
      for (var i = 0; i < names.length; i++)
        (Icons.dashboard, names[i], () => magicLayout(i), false),
    ], back: picked.isEmpty ? null : effectMenu);
  }

  /// Arranges the biggest photo, title and second text. One undo step.
  void magicLayout(int kind) {
    // page fractions (left, top, width, height): photo, title, second text
    const plans = [
      [.52, .04, .46, .92, .04, .18, .46, .34, .04, .58, .42, .18],
      [.02, .04, .46, .92, .50, .18, .46, .34, .54, .58, .42, .18],
      [.15, .24, .70, .52, .05, .03, .90, .19, .10, .79, .80, .16],
      [.08, .36, .84, .62, .05, .04, .90, .22, .15, .27, .70, .09],
      [.08, .02, .84, .62, .05, .66, .90, .20, .15, .87, .70, .10],
    ];
    final p = plans[kind];
    Rect place(int n) => Rect.fromLTWH(p[n] * widget.width,
        p[n + 1] * widget.height, p[n + 2] * widget.width,
        p[n + 3] * widget.height);
    final texts = [
      for (final s in shapes)
        if (s.type == 'text' && !s.hidden && !s.locked) s
    ]..sort((a, b) => b.size.compareTo(a.size));
    final photo = bigPhoto();
    if (photo < 0 && texts.isEmpty) {
      message(both('Add a photo or text first', 'আগে ছবি বা লেখা দিন'));
      return;
    }
    final next = [...shapes];
    if (photo >= 0) {
      final s = next[photo];
      final to = place(0);
      final f = math.min(to.width / s.box.width, to.height / s.box.height);
      next[photo] = s.copy(points: [
        for (final q in s.points) to.center + (q - s.box.center) * f
      ]);
    }
    for (var i = 0; i < texts.length && i < 2; i++) {
      final s = texts[i];
      final to = place(4 + i * 4);
      final f = math.min(to.width / s.box.width, to.height / s.box.height);
      final big = s.copy(size: s.size * f);
      final moved = big.copy(points: [
        for (final q in big.points) q + (to.center - big.box.center)
      ]);
      next.remove(s); // texts go above the photo
      next.add(moved);
    }
    setState(() => picked = {});
    change(next);
  }

  /// Text colours that stand out against the colours of the photo.
  Future<void> colorMatch() async {
    final photo = bigPhoto(lockedToo: true);
    final image = photo < 0 ? null : shapes[photo].picture?.image;
    if (image == null) {
      message(both('Add a photo first', 'আগে একটা ছবি দিন'));
      return;
    }
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null || !mounted) return;
    final weight = List<double>.filled(12, 0);
    final step = math.max(1, image.width * image.height ~/ 4000) * 4;
    for (var i = 0; i + 3 < data.lengthInBytes; i += step) {
      if (data.getUint8(i + 3) < 128) continue;
      final c = HSVColor.fromColor(Color.fromARGB(255, data.getUint8(i),
          data.getUint8(i + 1), data.getUint8(i + 2)));
      weight[(c.hue ~/ 30) % 12] += c.saturation * c.value;
    }
    final most = weight.reduce(math.max);
    final accent = most < 1
        ? const Color(0xFFFFD166) // a grey photo: warm yellow
        : HSVColor.fromAHSV(
                1, (weight.indexOf(most) * 30 + 195) % 360, .85, 1)
            .toColor();
    var title = 0.0;
    for (final s in shapes) {
      if (s.type == 'text' && !s.locked) title = math.max(title, s.size);
    }
    if (title == 0) {
      message(both('Add text first', 'আগে লেখা দিন'));
      return;
    }
    change([
      for (final s in shapes)
        s.type == 'text' && !s.locked && !s.hidden
            ? s.copy(
                color: s.size == title ? accent : Colors.white,
                noGradient: true,
                stroke: const Color(0xFF101014),
                outline: s.size * 0.06)
            : s
    ]);
  }

  Future<void> blurBehind() async {
    final old = shapes[picked.first];
    await removeBackground();
    if (!mounted || picked.isEmpty) return;
    if (shapes[picked.first].picture == old.picture) return;
    await bake('focus', source: old);
  }

  /// Once a week, asks the person to back up their designs.
  Future<void> remindBackup() async {
    final prefs = await Store.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = int.tryParse(prefs.getString('backup_reminded') ?? '') ?? 0;
    if (!mounted || now - last < 7 * 86400000) return;
    await prefs.setString('backup_reminded', '$now');
    if (mounted) {
      message(both('Remember to back up: Settings → Back up all',
          'ব্যাকআপ নিন: Settings → সব ব্যাকআপ নিন'));
    }
  }

  void moreFx() {
    final list = [
      ('long', Icons.wb_shade, both('Long shadow', 'লম্বা ছায়া')),
      ('mirror', Icons.flip, both('Reflection', 'প্রতিফলন')),
      ('dots', Icons.grain, both('Halftone', 'ডট প্রিন্ট')),
      ('glitch', Icons.broken_image, both('Glitch', 'গ্লিচ')),
      ('burst', Icons.sunny, both('Sunburst', 'সূর্যরশ্মি')),
      ('speed', Icons.speed, both('Speed lines', 'স্পিড লাইন')),
    ];
    menu(both('More FX', 'আরও ইফেক্ট'), [
      for (final (kind, icon, name) in list)
        (icon, name, () => bake(kind), false),
    ], back: picked.isEmpty ? null : effectMenu);
  }

  /// Draws an effect of the selected item as a new picture on the page.
  /// Sliders of one effect: name and starting place (0..1).
  List<(String, double)> fxKnobs(String kind) {
    final strength = both('Opacity', 'গাঢ়তা');
    final angle = both('Angle', 'কোণ');
    final hue = both('Colour', 'রং');
    return switch (kind) {
      'long' => [
          (both('Length', 'দৈর্ঘ্য'), .5),
          (angle, .125),
          (strength, 1)
        ],
      'mirror' => [
          (strength, .5),
          (both('Gap', 'ফাঁক'), .05),
          (both('Length', 'দৈর্ঘ্য'), .8)
        ],
      'dots' => [
          (both('Spacing', 'দূরত্ব'), .5),
          (both('Dot size', 'ডট মাপ'), .5)
        ],
      'glitch' => [(both('Shift', 'সরণ'), .4), (angle, 0)],
      'burst' => [
          (both('Rays', 'রশ্মি'), .3),
          (both('Thickness', 'মোটা'), .5),
          (strength, .4),
          (hue, .12)
        ],
      'speed' => [
          (both('Lines', 'দাগ'), .5),
          (both('Clear centre', 'মাঝে ফাঁকা'), .4),
          (both('Thickness', 'মোটা'), .3),
          (strength, .8)
        ],
      'enhance' => [
          (both('Light', 'আলো'), .6),
          (both('Contrast', 'কনট্রাস্ট'), .4),
          (hue, .5)
        ],
      _ => [(both('Blur', 'ঝাপসা'), .5), (both('Darken', 'অন্ধকার'), 0)],
    };
  }

  /// A small panel of sliders. The page shows the result on letting go.
  Future<void> bake(String kind, {Shape? source}) async {
    if (picked.isEmpty) return;
    final old = shapes;
    final at = picked.first;
    final s = old[at];
    final knobs = fxKnobs(kind);
    final p = [for (final k in knobs) k.$2];
    var turn = 0;
    var done = false;
    Future<List<Shape>?> draw() => render(kind, old, at, s, source, [...p]);
    Future<void> preview() async {
      final mine = ++turn;
      final next = await draw();
      if (mounted && !done && mine == turn && next != null) {
        setState(() => shapes = next);
      }
    }

    _beforePreview = old;
    preview();
    var apply = false;
    await sheet((c, setSheet) => ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (var i = 0; i < knobs.length; i++)
              _slider(knobs[i].$1, p[i], 0, 1, (v) => setSheet(() => p[i] = v),
                  onEnd: (_) => preview()),
            FilledButton(
                onPressed: () {
                  apply = true;
                  Navigator.pop(c);
                },
                child: Text(both('Apply', 'দিন'))),
          ],
        ));
    done = true;
    final List<Shape>? next;
    try {
      next = apply ? await draw() : null;
    } finally {
      _beforePreview = null;
    }
    if (!mounted) return;
    setState(() {
      shapes = old; // the preview is not an undo step
      if (next != null) picked = {};
    });
    if (next != null) change(next);
  }

  Future<List<Shape>?> render(String kind, List<Shape> from, int at, Shape s,
      Shape? source, List<double> p) async {
    final back = kind == 'burst' || kind == 'speed';
    final long = s.visual.longestSide * 0.6 * p[0];
    final area = back
        ? Rect.fromLTWH(0, 0, widget.width, widget.height)
        : s.visual.inflate(s.visual.longestSide * 0.08);
    final out = kind == 'long' ? area.inflate(long) : area;
    final k = math.min(2.0, 1400 / out.longestSide);
    ui.Picture record(void Function(Canvas) draw) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)
        ..scale(k)
        ..translate(-out.left, -out.top);
      draw(canvas);
      return recorder.endRecording();
    }

    final w = (out.width * k).ceil(), h = (out.height * k).ceil();
    final art = record((c) => ArtPainter([source ?? s], -1, background: false)
        .paint(c, Size(widget.width, widget.height)));
    final flat = await art.toImage(w, h);
    void stamp(Canvas c, Offset d, [Paint? paint]) => c.drawImageRect(
        flat,
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        Rect.fromLTWH(out.left + d.dx, out.top + d.dy, w / k, h / k),
        paint ?? Paint());
    final pixels = kind == 'dots'
        ? await flat.toByteData(format: ui.ImageByteFormat.rawRgba)
        : null;
    final made = record((c) {
      if (kind == 'long') {
        final dark = Paint()
          ..colorFilter =
              const ColorFilter.mode(Color(0xFF15151A), BlendMode.srcIn);
        c.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, p[2]));
        for (var i = 60; i > 0; i--) {
          final a = p[1] * math.pi * 2;
          stamp(c, Offset(math.cos(a), math.sin(a)) * (long * i / 60), dark);
        }
        c.restore();
      } else if (kind == 'mirror') {
        final r = s.visual;
        c.translate(0, -r.height); // drawn below, placed over the item
        c.saveLayer(null, Paint());
        c.save();
        c.translate(0, r.bottom * 2);
        c.scale(1, -1);
        stamp(c, Offset.zero);
        c.restore();
        final below = r.shift(Offset(0, r.height));
        c.drawRect(
            out.expandToInclude(below),
            Paint()
              ..blendMode = BlendMode.dstIn
              ..shader = ui.Gradient.linear(below.topCenter,
                  Offset(below.center.dx,
                      below.top + below.height * math.max(.05, p[2])), [Color.fromRGBO(0, 0, 0, p[0]), const Color(0)]));
        c.restore();
      } else if (pixels != null) {
        final step = math.max(4, math.max(w, h) ~/ (160 - 130 * p[0]).round());
        for (var y = step ~/ 2; y < h; y += step) {
          for (var x = step ~/ 2; x < w; x += step) {
            final i = (y * w + x) * 4;
            final a = pixels.getUint8(i + 3);
            if (a < 40) continue;
            final colour = Color.fromARGB(a, pixels.getUint8(i),
                pixels.getUint8(i + 1), pixels.getUint8(i + 2));
            c.drawCircle(out.topLeft + Offset(x / k, y / k), step * (0.2 + 0.7 * p[1]) / k,
                Paint()..color = colour);
          }
        }
      } else if (kind == 'focus') {
        stamp(
            c,
            Offset.zero,
            Paint()
              ..imageFilter = ui.ImageFilter.blur(
                  sigmaX: 40 * p[0] * k,
                  sigmaY: 40 * p[0] * k,
                  tileMode: TileMode.decal)
              ..colorFilter = ColorFilter.mode(
                  Color.fromRGBO(0, 0, 0, p[1] * 0.7), BlendMode.srcATop));
      } else if (kind == 'enhance') {
        final a = 1 + 0.6 * p[1]; // contrast
        final b = -110 * (a - 1) + 100 * (p[0] - 0.5); // and light
        final sat = 2 * p[2];
        final r = 0.213 * (1 - sat), g = 0.715 * (1 - sat);
        final bl = 0.072 * (1 - sat);
        c.saveLayer(
            null,
            Paint()
              ..colorFilter = ColorFilter.matrix(<double>[
                r + sat, g, bl, 0, 0, //
                r, g + sat, bl, 0, 0, //
                r, g, bl + sat, 0, 0, //
                0, 0, 0, 1, 0,
              ]));
        stamp(
            c,
            Offset.zero,
            Paint()
              ..colorFilter = ColorFilter.matrix(<double>[
                a, 0, 0, 0, b, //
                0, a, 0, 0, b, //
                0, 0, a, 0, b, //
                0, 0, 0, 1, 0,
              ]));
        c.restore();
      } else if (kind == 'glitch') {
        Paint only(Color colour) => Paint()
          ..blendMode = BlendMode.plus
          ..colorFilter = ColorFilter.mode(colour, BlendMode.modulate);
        final d = Offset(math.cos(p[1] * math.pi * 2),
                math.sin(p[1] * math.pi * 2)) *
            (out.width * 0.06 * p[0]);
        c.saveLayer(null, Paint());
        stamp(c, -d, only(const Color(0xFFFF0000)));
        stamp(c, Offset.zero, only(const Color(0xFF00FF00)));
        stamp(c, d, only(const Color(0xFF0000FF)));
        c.restore();
      } else {
        final mid = s.visual.center;
        final far = out.longestSide * 2;
        Offset ray(double a, double r) =>
            mid + Offset(math.cos(a), math.sin(a)) * r;
        final paint = Paint()
          ..color = kind == 'burst'
              ? HSVColor.fromAHSV(p[2], p[3] * 360, 0.65, 1).toColor()
              : Color.fromRGBO(21, 21, 26, p[3]);
        final count = kind == 'burst'
            ? (8 + 40 * p[0]).round()
            : (30 + 150 * p[0]).round();
        for (var i = 0; i < count; i++) {
          final a = i * math.pi * 2 / count;
          final from = kind == 'burst'
              ? 0.0
              : out.shortestSide * (0.15 + 0.5 * p[1] + (i * 37 % 11) / 50);
          final half = math.pi / count * (kind == 'burst' ? 0.1 + 0.8 * p[1] : 0.05 + 0.5 * p[2]);
          c.drawPath(
              Path()
                ..addPolygon([
                  ray(a, from),
                  ray(a - half, far),
                  ray(a + half, far)
                ], true),
              paint);
        }
      }
    });
    final place = kind == 'mirror'
        ? out.shift(Offset(0, s.visual.height * (1 + p[1])))
        : out;
    final image = await made.toImage(w, h);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) return null;
    final picture = await Picture.load(base64Encode(png.buffer.asUint8List()));
    if (!mounted) return null;
    final layer = Shape(
        'image', [place.topLeft, place.bottomRight], Colors.white,
        width: 0, picture: picture);
    final next = [...from];
    if (const ['dots', 'glitch', 'enhance'].contains(kind)) {
      next[at] = layer; // Undo brings the original back
    } else {
      next.insert(at, layer);
    }
    return next;
  }

  void logoTools() =>
      menu(both('Logo tools', 'লোগো টুল'), logoItems(), back: addMenu);

  List<(IconData, String, VoidCallback, bool)> logoItems() => [
        (Icons.lightbulb, both('Logo ideas', 'লোগো আইডিয়া'), logoIdeas, false),
        (Icons.folder_zip, both('Logo package', 'লোগো প্যাকেজ'), logoPackage,
            false),
      ];

  Future<void> logoIdeas() async {
    var name = '';
    final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
              title: Text(both('Brand name', 'ব্র্যান্ডের নাম')),
              content: TextField(autofocus: true, onChanged: (v) => name = v),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(both('Next', 'পরবর্তী'))),
              ],
            ));
    name = name.trim();
    if (ok != true || !mounted || name.isEmpty) return;
    final names = [
      both('Round badge', 'গোল ব্যাজ'),
      both('Square letter', 'চারকোনা অক্ষর'),
      both('Underline', 'নিচে দাগ'),
      both('Hexagon', 'ষড়ভুজ'),
      both('Diamond', 'ডায়মন্ড'),
    ];
    menu(both('Logo ideas', 'লোগো আইডিয়া'), [
      for (var i = 0; i < names.length; i++)
        (Icons.auto_awesome, names[i], () => addLogo(name, i), false),
    ], back: logoTools);
  }

  /// Adds a simple mark and the name, in the middle of the page.
  void addLogo(String name, int style) {
    final u = math.min(widget.width, widget.height) / 100;
    final mid = Offset(widget.width / 2, widget.height / 2);
    final top = mid - Offset(0, 10 * u);
    Shape words(String text, Offset centre, double size, Color colour) {
      final s = Shape('text', [centre], colour,
          width: 0, text: text, size: size, bold: true);
      // shrink long names, then centre
      final fit = math.min(1.0, widget.width * 0.9 / s.box.width);
      final small = s.copy(size: size * fit);
      return small.copy(points: [centre + (centre - small.box.center)]);
    }

    Shape mark(int corners, double turn, Color colour) => Shape(
        'poly',
        [
          for (var i = 0; i < corners; i++)
            top +
                Offset(math.cos(turn + i * 2 * math.pi / corners),
                        math.sin(turn + i * 2 * math.pi / corners)) *
                    (20 * u)
        ],
        colour,
        width: 0);

    const ink = Color(0xFF14213D);
    final first = name.characters.first.toUpperCase();
    final under = mid + Offset(0, 20 * u);
    final made = switch (style) {
      0 => [
          mark(64, 0, ink),
          words(first, top, 22 * u, Colors.white),
          words(name, under, 10 * u, ink),
        ],
      1 => [
          mark(4, math.pi / 4, const Color(0xFFE63946)),
          words(first, top, 18 * u, Colors.white),
          words(name, under, 10 * u, ink),
        ],
      2 => [
          words(name, mid, 15 * u, ink),
          Shape(
              'poly',
              [
                mid + Offset(-28 * u, 11 * u),
                mid + Offset(28 * u, 11 * u),
                mid + Offset(28 * u, 14 * u),
                mid + Offset(-28 * u, 14 * u)
              ],
              const Color(0xFFFCA311),
              width: 0),
        ],
      3 => [
          mark(6, 0, const Color(0xFF2A9D8F)),
          words(first, top, 20 * u, Colors.white),
          words(name, under, 10 * u, ink),
        ],
      _ => [
          mark(4, 0, const Color(0xFF7209B7)),
          words(first, top, 16 * u, Colors.white),
          words(name, under, 10 * u, ink),
        ],
    };
    setState(() => picked = {});
    change([...shapes, ...made]);
  }

  /// Saves colour, white and black PNGs without a background.
  Future<void> logoPackage() async {
    final list = picked.isEmpty
        ? shapes.where((s) => !s.hidden).toList()
        : [for (final i in picked.toList()..sort()) shapes[i]];
    if (list.isEmpty) return;
    try {
      if (!await Gal.hasAccess()) await Gal.requestAccess();
      final k = 2048 / math.max(widget.width, widget.height);
      for (final (label, tint) in const [
        ('color', null),
        ('white', Colors.white),
        ('black', Colors.black)
      ]) {
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..scale(k);
        canvas.saveLayer(
            null,
            Paint()
              ..colorFilter = tint == null
                  ? null
                  : ColorFilter.mode(tint, BlendMode.srcIn));
        ArtPainter(list, -1, background: false)
            .paint(canvas, Size(widget.width, widget.height));
        canvas.restore();
        final image = await recorder.endRecording().toImage(
            (widget.width * k).round(), (widget.height * k).round());
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        final bytes = png!.buffer.asUint8List();
        final name = await exportName(id, 'png', extra: 'logo_$label');
        await Gal.putImageBytes(bytes,
            name: name.substring(0, name.lastIndexOf('.')));
        await keepFile(bytes, name);
      }
      if (mounted) {
        message(both('3 files saved to Gallery', 'গ্যালারিতে ৩টি ফাইল সেভ হয়েছে'));
      }
    } catch (_) {
      if (mounted) {
        message(both('Could not save', 'সেভ করা যায়নি'));
      }
    }
  }

  /// Tools that work only on a suitable selection. They can be found even
  /// when nothing is selected.
  static const selectionTools = [
    ('Edit text', 'লেখা বদল'), ('Font', 'ফন্ট'), ('Text Style', 'লেখার স্টাইল'),
    ('Kerning', 'অক্ষরের ফাঁক'), ('Text FX', 'লেখার ইফেক্ট'),
    ('Curve', 'বাঁকানো'), ('Highlight', 'হাইলাইট'), ('On path', 'পাথে লেখা'),
    ('To Outline', 'আউটলাইন করুন'), ('Readable', 'পড়া-যায়'),
    ('Photo fill', 'ছবি ভরুন'), ('Adjust photo', 'ছবি ঠিক করুন'),
    ('No photo', 'ছবি সরান'), ('Change photo', 'ছবি বদল'), ('Crop', 'ক্রপ'),
    ('Remove BG', 'ব্যাকগ্রাউন্ড মোছা'), ('Eraser', 'ইরেজার'),
    ('Multi Trace', 'Multi Trace'), ('Enhance', 'উজ্জ্বল'),
    ('Blur behind', 'পেছন ঝাপসা'), ('Pop-out', 'পপ-আউট'),
    ('Filter', 'ফিল্টার'), ('Sticker', 'স্টিকার'), ('Size', 'মাপ'),
    ('Gradient', 'গ্রেডিয়েন্ট'), ('Border', 'বর্ডার'),
    ('Copy style', 'স্টাইল কপি'), ('Paste style', 'স্টাইল বসান'),
    ('Split', 'ভাগ করুন'), ('Offset Path', 'অফসেট পাথ (পেছনে বর্ডার)'),
    ('Join', 'জোড়া'), ('Smooth', 'মসৃণ'), ('Shear', 'হেলানো'),
    ('Again', 'আবার'), ('Border to Shape', 'বর্ডার থেকে শেপ'),
    ('Distort', 'বিকৃত'), ('Isolate', 'আলাদা করে কাজ'),
    ('Repeat', 'পুনরাবৃত্তি'), ('Corner', 'কোনা'), ('Points', 'পয়েন্ট'),
    ('Shadow', 'ছায়া'), ('Blend mode', 'রং মিশ্রণ'), ('Blur', 'ঝাপসা'),
    ('Warp/Pattern', 'ওয়ার্প প্যাটার্ন'), ('Recolor', 'রং বদল'),
    ('More FX', 'আরও ইফেক্ট'), ('Fade', 'ফেড'),
  ];

  List<(IconData, String, VoidCallback, bool)> allItems() => [
        if (picked.isNotEmpty) ...[
          ...editItems(),
          ...effectItems(),
          (Icons.copy, 'Copy', duplicate, false),
          (Icons.delete_outline, 'Delete', deletePicked, false),
          (Icons.open_with, 'Move', moveSheet, false),
        ],
        (Icons.join_full, both('Combine', 'জোড়া লাগান'),
            () => picked.isEmpty
                ? message(both('Select something first', 'আগে কিছু সিলেক্ট করুন'))
                : combineMenu(),
            false),
        (Icons.near_me, both('Select', 'সিলেক্ট'), selectMenu, false),
        (Icons.category_outlined, both('Shapes', 'আকৃতি'), pickShape, false),
        (Icons.cyclone, both('Spiral', 'প্যাঁচ'),
            () => lineToolSheet('spiral'), false),
        (Icons.grid_on, both('Grid Lines', 'গ্রিড লাইন'),
            () => lineToolSheet('gridlines'), false),
        (Icons.title, both('Text', 'লেখা'), () => choose('text'), false),
        ...drawItems(),
        ...addItems(),
        ...logoItems(),
        (Icons.dashboard_customize, both('Magic layout', 'ম্যাজিক লেআউট'),
            layoutMenu, false),
        (Icons.colorize, both('Colour match', 'রং মেলানো'), colorMatch, false),
        (Icons.ios_share, both('Export', 'বের করুন'), exportSheet, false),
        // the search itself is not listed
        ...topItems().where((e) => e.$3 != toolSearch),
      ];

  void toolSearch() {
    // the same list in both languages, so either one can be typed
    final shown = allItems();
    final bangla = look.bangla;
    look.bangla = !bangla;
    final other = allItems();
    look.bangla = bangla;
    // (name shown, words searched, what it does)
    final tools = <(String, String, VoidCallback)>[];
    final have = <String>{};
    for (var k = 0; k < shown.length; k++) {
      final (_, label, run, _) = shown[k];
      final second = other[k].$2;
      have.add(bangla ? second : label);
      final name = tr(label);
      if (tools.any((t) => t.$1 == name)) continue;
      look.bangla = !bangla;
      final otherName = tr(second);
      look.bangla = bangla;
      tools.add((name, '$name $label $otherName $second', run));
    }
    for (final (english, inBangla) in [
      ...selectionTools,
      ('Edge Light', 'Edge Light'),
      ('Auto Shade', 'Auto Shade'),
      ('Shape Fill', 'Shape Fill'),
      ('Wave Lines', 'Wave Lines'),
      ('Fan Rays', 'Fan Rays'),
      if (look.lab) ('Fold', 'ভাঁজ'),
    ]) {
      if (have.contains(english)) continue;
      tools.add((
        both(english, inBangla),
        '$english $inBangla',
        () => message(both('Select a suitable object first',
            'আগে উপযুক্ত কোনো জিনিস সিলেক্ট করুন'))
      ));
    }
    var query = '';
    showDialog<void>(
        context: context,
        builder: (c) => StatefulBuilder(
            builder: (c, setBox) => AlertDialog(
                  title: TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                          hintText: both('Find a tool', 'টুল খুঁজুন')),
                      onChanged: (v) =>
                          setBox(() => query = v.trim().toLowerCase())),
                  content: SizedBox(
                    width: 300,
                    height: 300,
                    child: ListView(children: [
                      for (final (name, words, run) in tools)
                        if (words.toLowerCase().contains(query))
                          ListTile(
                              title: Text(name),
                              onTap: () {
                                Navigator.pop(c);
                                run();
                              }),
                    ]),
                  ),
                )));
  }

  /// Dark edge for light letters, light edge for dark ones, and a shadow.
  void autoReadable() => edit((s) => s.copy(
      outline: s.size * 0.06,
      stroke: s.color.computeLuminance() > 0.35 ? Colors.black : Colors.white,
      shadow: s.size * 0.05,
      blur: s.size * 0.08));

  /// Remove BG, then a white edge and a shadow. Nothing changes on cancel.
  Future<void> popOut() async {
    final old = shapes[picked.first].picture;
    await removeBackground();
    if (!mounted || picked.isEmpty || shapes[picked.first].picture == old) {
      return;
    }
    edit((s) => s.copy(
        outline: widget.width / 80,
        stroke: Colors.white,
        shadow: widget.width / 90,
        blur: widget.width / 60));
  }

  Future<void> removeBackground() async {
    final image = shapes[picked.first].picture?.image;
    if (image == null) return;
    final data = await Navigator.push<String>(
        context, MaterialPageRoute(builder: (_) => CutScreen(image)));
    if (data == null) return;
    final picture = await Picture.load(data);
    final cut = picture.image;
    if (cut != null &&
        cut.width == image.width &&
        cut.height == image.height) {
      _beforeCut[cut] = _beforeCut[image] ?? image;
    }
    if (mounted) edit((s) => s.copy(picture: picture));
  }

  /// Cut-out photo -> the photo it came from, while the app stays open.
  static final _beforeCut = Expando<ui.Image>();

  Future<void> erasePhoto() async {
    final image = shapes[picked.first].picture?.image;
    if (image == null) return;
    final data = await Navigator.push<String>(
        context, MaterialPageRoute(
            builder: (_) =>
                EraseScreen(image, original: _beforeCut[image])));
    if (data == null) return;
    final picture = await Picture.load(data);
    final was = _beforeCut[image], done = picture.image;
    if (was != null && done != null) _beforeCut[done] = was;
    if (mounted) edit((s) => s.copy(picture: picture));
  }

  void textOnPath() {
    final a = picked.firstWhere((i) => shapes[i].type == 'text');
    final b = picked.firstWhere((i) => i != a);
    final line = shapes[b];
    if (line.type == 'text' || line.type == 'image') {
      return message('Pick one text and one line or shape');
    }
    final metrics = line.worldPath.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final m = metrics.first;
    final text = shapes[a];
    final at = line.box.center - text.textPainter.size.center(Offset.zero);
    final next = [...shapes];
    next[a] = text.copy(points: [
      at
    ], angle: 0, curve: 0, slide: line.type == 'oval' ? 0.25 : 0, guide: [
      for (var i = 0; i <= 200; i++)
        m.getTangentForOffset(m.length * i / 200)!.position - at
    ]);
    next[b] = line.copy(hidden: true);
    change(next);
    setState(() => picked = {a});
  }

  Future<void> curveSheet() async {
    final old = shapes;
    await sheet((c, setSheet) {
      final s = shapes[picked.first];
      void apply(Shape Function(Shape) action) {
        setState(() => map(action));
        setSheet(() {});
      }

      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (s.guide.isEmpty)
            _slider('Curve', s.curve, -360, 360,
                (v) => apply((x) => x.copy(curve: v.abs() < 8 ? 0 : v)))
          else
            _slider('Move', s.slide, -0.5, 0.5,
                (v) => apply((x) => x.copy(slide: v))),
          TextButton(
              onPressed: () =>
                  apply((x) => x.copy(curve: 0, slide: 0, guide: const [])),
              child: Text(tr('Straight'))),
        ]),
      );
    });
    if (mounted) setState(() => commit(old));
  }

  Future<void> filterSheet() async {
    final old = shapes;
    await sheet((c, setSheet) {
      final s = shapes[picked.first];
      void apply(Shape Function(Shape) action) {
        setState(() => map(action));
        setSheet(() {});
      }

      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(spacing: 8, children: [
            ActionChip(
                avatar: const Icon(Icons.auto_fix_high, size: 18),
                label: Text(both('Brighten photo', 'ছবি উজ্জ্বল করুন')),
                onPressed: () => apply((x) =>
                    x.copy(bright: 0.05, contrast: 0.15, satur: 0.2))),
            ActionChip(
                avatar: const Icon(Icons.refresh, size: 18),
                label: Text(both('Reset', 'আগের মতো')),
                onPressed: () => apply((x) =>
                    x.copy(
                    filter: 0,
                    bright: 0,
                    contrast: 0,
                    satur: 0,
                    exposure: 0,
                    warmth: 0,
                    tint: 0,
                    hue: 0,
                    washed: 0,
                    vignette: 0))),
            for (var i = 0; i < filterNames.length; i++)
              ChoiceChip(
                  label: Text(filterNames[i]),
                  selected: s.filter == i,
                  onSelected: (_) => apply((x) => x.copy(filter: i))),
          ]),
          _slider(both('Exposure', 'এক্সপোজার'), s.exposure, -1, 1,
              (v) => apply((x) => x.copy(exposure: v))),
          _slider('Bright', s.bright, -1, 1,
              (v) => apply((x) => x.copy(bright: v))),
          _slider('Contrast', s.contrast, -0.8, 1,
              (v) => apply((x) => x.copy(contrast: v))),
          _slider(both('Saturation', 'রঙের ঘনত্ব'), s.satur, -1, 1,
              (v) => apply((x) => x.copy(satur: v))),
          _slider(both('Warmth', 'উষ্ণতা'), s.warmth, -1, 1,
              (v) => apply((x) => x.copy(warmth: v))),
          _slider(both('Tint', 'আভা'), s.tint, -1, 1,
              (v) => apply((x) => x.copy(tint: v))),
          _slider(both('Hue', 'রং ঘোরানো'), s.hue, -180, 180,
              (v) => apply((x) => x.copy(hue: v))),
          _slider(both('Faded', 'ম্লান'), s.washed, 0, 1,
              (v) => apply((x) => x.copy(washed: v))),
          _slider(both('Vignette', 'কোণা অন্ধকার'), s.vignette, 0, 1,
              (v) => apply((x) => x.copy(vignette: v))),
        ],
      );
    });
    if (mounted) setState(() => commit(old));
  }

  Future<void> decoSheet() async {
    final old = shapes;
    await sheet((c, setSheet) {
      return DecoPanel(shapes[picked.first], (action) {
        setState(() => map(action));
        setSheet(() {});
      });
    });
    if (mounted) setState(() => commit(old));
  }

  /// Give everything selected the colours of a ready palette.
  Future<void> recolorSheet() async {
    final old = shapes;
    await sheet((c, setSheet) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: paletteRows(onSet: (colours) {
          // always from the colours before the panel was opened
          final used = <int>[
            for (final i in picked) ...[
              if (!old[i].isLine && old[i].type != 'image')
                old[i].color.toARGB32(),
              if (old[i].color2 != null) old[i].color2!.toARGB32(),
              for (final o in old[i].overs)
                for (var n = 6; n < o.length; n += 2) o[n].toInt(),
              if (old[i].type == 'text'
                  ? old[i].outline > 0
                  : old[i].isLine || old[i].width > 0)
                old[i].stroke.toARGB32(),
            ]
          ];
          final to = recolorMap(used, colours);
          Color swap(Color v) => Color(to[v.toARGB32()] ?? v.toARGB32());
          setState(() {
            final next = [...shapes];
            for (final i in picked) {
              final x = old[i];
              next[i] = x.copy(
                  color: swap(x.color),
                  color2: x.color2 == null ? null : swap(x.color2!),
                  over: [
                    for (final (k, o) in x.overs.indexed) ...[
                      if (k > 0) Shape.layerBreak,
                      for (var n = 0; n < o.length; n++)
                        n >= 6 && n.isEven
                            ? swap(Color(o[n].toInt())).toARGB32().toDouble()
                            : o[n]
                    ]
                  ],
                  stroke: swap(x.stroke),
                  stops: [
                    for (var n = 0; n < x.stops.length; n += 2) ...[
                      x.stops[n],
                      swap(Color(x.stops[n + 1].toInt()))
                          .toARGB32()
                          .toDouble()
                    ]
                  ]);
            }
            shapes = next;
          });
        }),
      );
    });
    if (mounted) setState(() => commit(old));
  }

  Future<void> effectSheet() async {
    final old = shapes;
    await sheet((c, setSheet) {
      final s = shapes[picked.first];
      void apply(Shape Function(Shape) action) {
        setState(() => map(action));
        setSheet(() {});
      }

      return ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(16),
        children: [
          for (var row = 0; row < blendModes.length; row += 3)
            Row(children: [
              for (var i = row; i < row + 3; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: i >= blendModes.length
                        ? const SizedBox()
                        : ChoiceChip(
                            label: SizedBox(
                                width: double.infinity,
                                child: Text(blendModes[i].$1,
                                    maxLines: 1,
                                    textAlign: TextAlign.center)),
                            showCheckmark: false,
                            selected: s.blend == i,
                            onSelected: (_) =>
                                apply((x) => x.copy(blend: i))),
                  ),
                ),
            ]),
        ],
      );
    });
    if (mounted) setState(() => commit(old));
  }

  /// The six things to do with a selection.
  Widget selectionBar() {
    return Material(
      color: _panel,
      shape: RoundedRectangleBorder(
          side: BorderSide(color: _orange.withValues(alpha: 0.55)),
          borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        for (final (icon, label, run) in <(IconData, String, VoidCallback)>[
          (Icons.copy, 'Copy', duplicate),
          (Icons.delete_outline, 'Delete', deletePicked),
          (Icons.join_full, 'Combine', combineMenu),
          (Icons.open_with, 'Move', moveSheet),
          (Icons.tune, 'Edit', editMenu),
          (Icons.auto_awesome, 'Effect', effectMenu),
        ])
          Expanded(child: action(icon, label, run)),
      ]),
    );
  }

  Widget toolBar() {
    final shape = _shapeTools[shapeTool]!;
    final drawing = const ['pencil', 'pen', 'brush'].contains(tool);
    final lineShape = const ['spiral', 'gridlines'].contains(tool);
    return Row(
      children: [
        for (final (icon, label, run, on)
            in <(IconData, String, VoidCallback, bool)>[
          (
            direct ? Icons.near_me_outlined : Icons.near_me,
            direct ? 'Direct' : 'Select',
            selectMenu,
            tool == 'select'
          ),
          (
            shape.$1,
            'Shape',
            pickShape,
            (_shapeTools.containsKey(tool) && !drawing) || lineShape
          ),
          (Icons.edit, 'Draw', drawMenu, drawing),
          (Icons.title, 'Text', () => choose('text'), tool == 'text'),
          (Icons.add_circle_outline, 'Add', addMenu, false),
        ])
          Expanded(child: action(icon, label, run, active: on)),
      ],
    );
  }

  /// Fill, border and border size, always visible at the top.
  // ---------------- the three shortcuts of the top bar ----------------

  static const quickNames = {
    'eye': ('Hide / show', 'লুকানো / দেখানো', Icons.visibility),
    'lock': ('Lock / unlock', 'লক / আনলক', Icons.lock_open),
    'opacity': ('Opacity', 'স্বচ্ছতা (Opacity)', Icons.opacity),
    'nofill': ('No fill', 'ফিল ছাড়া', Icons.format_color_reset),
    'size': ('Size', 'মাপ', Icons.straighten),
    'center': ('Center on page', 'পেজের মাঝখানে', Icons.center_focus_strong),
    'copy': ('Duplicate', 'কপি', Icons.copy_all_outlined),
    'delete': ('Delete', 'মুছুন', Icons.delete_outline),
    'front': ('Bring to front', 'সবার সামনে', Icons.flip_to_front),
    'back': ('Send to back', 'সবার পেছনে', Icons.flip_to_back),
    'group': ('Group / Ungroup', 'গ্রুপ / আনগ্রুপ', Icons.link),
    'merge': ('Merge / Unmerge', 'মার্জ / আলাদা', Icons.layers),
    'edit': ('Edit text', 'লেখা এডিট', Icons.edit_note),
    'dropper': ('Eyedropper', 'আইড্রপার', Icons.colorize),
  };

  Widget quickButton(int slot) {
    final id =
        quickNames.containsKey(look.quick[slot]) ? look.quick[slot] : 'eye';
    final chosen = [for (final i in picked) shapes[i]];
    var icon = quickNames[id]!.$3;
    var on = false;
    if (id == 'eye' && chosen.isNotEmpty && chosen.every((x) => x.hidden)) {
      icon = Icons.visibility_off;
      on = true;
    }
    if (id == 'nofill' &&
        (chosen.isEmpty ? fill.a == 0 : chosen.every((x) => x.color.a == 0))) {
      on = true;
    }
    if (id == 'lock' && chosen.any((x) => x.locked)) {
      icon = Icons.lock;
      on = true;
    }
    if (id == 'group' && isGroup) {
      icon = Icons.link_off;
      on = true;
    }
    if (id == 'merge' && isMerged) {
      icon = Icons.layers_clear;
      on = true;
    }
    return InkResponse(
      radius: 22,
      onTap: () => quickRun(id),
      onLongPress: () => quickChoose(slot),
      child: SizedBox(
          width: 40,
          height: 44,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 20, color: on ? _orange : Colors.white),
            const SizedBox(height: 2),
            SizedBox(
              height: 13,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(quickLabel(id, on),
                    style: TextStyle(
                        fontSize: 10,
                        color: on ? _orange : Colors.white70)),
              ),
            ),
          ])),
    );
  }

  /// The short word under a shortcut: what a tap will do.
  String quickLabel(String id, bool on) => switch (id) {
        'eye' => on ? both('Show', 'দেখান') : both('Hide', 'লুকান'),
        'lock' => on ? both('Unlock', 'আনলক') : both('Lock', 'লক'),
        'opacity' => both('Opacity', 'স্বচ্ছতা'),
        'nofill' => both('No fill', 'ফিল ছাড়া'),
        'size' => both('Size', 'মাপ'),
        'center' => both('Center', 'মাঝে'),
        'copy' => both('Copy', 'কপি'),
        'delete' => both('Delete', 'মুছুন'),
        'front' => both('Front', 'সামনে'),
        'back' => both('Back', 'পেছনে'),
        'group' => on ? both('Ungroup', 'আনগ্রুপ') : both('Group', 'গ্রুপ'),
        'edit' => both('Edit', 'এডিট'),
        'dropper' => both('Dropper', 'ড্রপার'),
        _ => on ? both('Unmerge', 'আলাদা') : both('Merge', 'মার্জ'),
      };

  /// What is selected and how big it is, shown over the canvas.
  String selectionInfo() {
    final first = shapes[picked.first];
    String name;
    if (picked.length > 1) {
      name = first.group != 0 &&
              picked.every((i) => shapes[i].group == first.group)
          ? both('Group', 'গ্রুপ')
          : '${picked.length} ${both('items', 'টি জিনিস')}';
    } else if (first.name.isNotEmpty || first.type == 'text') {
      name = layerName(picked.first).split('\n').first;
    } else {
      name = switch (first.type) {
        'rect' => both('Box', 'বাক্স'),
        'oval' => both('Circle', 'বৃত্ত'),
        'line' => both('Line', 'রেখা'),
        'arrow' => both('Arrow', 'তীর'),
        'pen' || 'pencil' || 'brush' => both('Path', 'পাথ'),
        'image' => both('Photo', 'ছবি'),
        'clip' => both('Mask', 'মাস্ক'),
        _ => both('Shape', 'আকৃতি'),
      };
    }
    if (name.characters.length > 16) {
      name = '${name.characters.take(16)}…';
    }
    final r = frame.$1;
    return '$name · ${unitNumber(r.width)} × ${unitNumber(r.height)} $unitName';
  }

  void quickRun(String id) {
    if (id == 'opacity') {
      opacitySheet();
      return;
    }
    if (id == 'nofill') {
      noFill();
      return;
    }
    // the next tap on the page gives its colour to Fill
    if (id == 'dropper') {
      if (picked.any((i) => shapes[i].locked)) {
        return message('This shape is locked');
      }
      setState(() {
        picking = 0;
        dropStop = -1;
      });
      return;
    }
    // the photo being traced is left alone
    bool mine(Shape x) => x.name != 'Reference';
    if (picked.isEmpty) {
      // hidden and locked things cannot be tapped, so bring them back here
      if (id == 'eye' && shapes.any((x) => mine(x) && x.hidden)) {
        change([
          for (final x in shapes) mine(x) ? x.copy(hidden: false) : x
        ]);
        message(both('All layers are shown', 'সব লেয়ার দেখানো হলো'));
      } else if (id == 'lock' && shapes.any((x) => mine(x) && x.locked)) {
        change([
          for (final x in shapes) mine(x) ? x.copy(locked: false) : x
        ]);
        message(both('All layers are unlocked', 'সব লেয়ার আনলক হলো'));
      } else {
        message(both('Select something first', 'আগে কিছু সিলেক্ট করুন'));
      }
      return;
    }
    if (id == 'eye') {
      final hide = picked.any((i) => !shapes[i].hidden);
      edit((x) => x.copy(hidden: hide));
    } else if (id == 'lock') {
      final lock = !picked.any((i) => shapes[i].locked);
      edit((x) => x.copy(locked: lock));
    } else if (picked.any((i) => shapes[i].locked)) {
      message('This shape is locked');
    } else if (id == 'edit') {
      if (picked.length == 1 && shapes[picked.first].type == 'text') {
        editText();
      } else {
        message(both('Select one text first', 'আগে একটি লেখা সিলেক্ট করুন'));
      }
    } else if (id == 'group') {
      if (picked.length < 2) {
        message(both('Select two or more shapes (press Multi)',
            'দুই বা বেশি শেপ বাছুন (Multi চেপে)'));
      } else {
        toggleGroup();
      }
    } else if (id == 'merge') {
      mergeLayers();
    } else if (id == 'size') {
      sizeInput();
    } else if (id == 'center') {
      final all = frame.$1;
      final move = Offset(widget.width / 2, widget.height / 2) - all.center;
      edit((x) => x.shift(move));
    } else if (id == 'copy') {
      duplicate();
    } else if (id == 'delete') {
      deletePicked();
    } else {
      order(id == 'front' ? 2 : -2);
    }
  }

  /// One tap empties the fill, the next one fills it again.
  void noFill() {
    const none = Color(0x00000000);
    if (picked.isEmpty) {
      setState(() {
        if (fill.a == 0) {
          fill = const Color(0xFF2196F3);
        } else {
          fill = none;
          fill2 = null;
        }
      });
      return;
    }
    if (picked.any((i) => shapes[i].locked)) {
      return message('This shape is locked');
    }
    // photos and open lines have no fill
    bool can(Shape x) => !x.isLine && x.type != 'image';
    final empty = picked.every((i) => !can(shapes[i]) || shapes[i].color.a == 0);
    final back = fill.a == 0 ? const Color(0xFF2196F3) : fill;
    edit((x) => !can(x)
        ? x
        : x.copy(color: empty ? back : none, noGradient: true));
  }

  Future<void> opacitySheet() async {
    final old = shapes;
    await sheet((c, setSheet) {
      final now = picked.isEmpty ? opacity : shapes[picked.first].opacity;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _slider('Opacity', now, 0, 1, (v) {
            setState(() {
              opacity = v;
              map((x) => x.copy(opacity: v));
            });
            setSheet(() {});
          }),
        ]),
      );
    });
    if (mounted) commit(old);
  }

  /// Long press on a shortcut: pick what it should do.
  Future<void> quickChoose(int slot) async {
    await sheet((c, setSheet) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: LayoutBuilder(builder: (context, limits) {
            final wide = (limits.maxWidth / 5).floorToDouble();
            return SizedBox(
              width: limits.maxWidth,
              child: Wrap(
                  alignment: WrapAlignment.center,
                  runSpacing: 10,
                  children: [
                    for (final e in quickNames.entries)
                      menuTile(e.value.$3, both(e.value.$1, e.value.$2),
                          _orange, look.quick[slot] == e.key, wide, () {
                        final next = [...look.quick];
                        // two buttons never do the same thing
                        final other = next.indexOf(e.key);
                        if (other >= 0 && other != slot) {
                          next[other] = next[slot];
                        }
                        next[slot] = e.key;
                        changeLook(() => look.quick = next);
                        Navigator.pop(c);
                      }),
                  ]),
            );
          }),
        ));
    if (mounted) setState(() {});
  }

  /// The drawing as it was when - or + was first held.
  List<Shape>? holdFrom;

  Widget styleBar() {
    final s = picked.isEmpty ? null : shapes[picked.first];
    final width = s?.width ?? lineWidth;

    void setWidth(double v) {
      final next = v.clamp(0, 60).toDouble();
      setState(() => lineWidth = next);
      edit((x) => x.copy(width: next));
    }

    Color faded(Color c) =>
        c.withValues(alpha: c.a * (s?.opacity ?? opacity));

    Widget swatch(String label, Color color, bool ring, int part) => InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => colorSheet(part),
          child: SizedBox(
            width: 44,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // the squares behind show how see-through the colour is
              ClipOval(
                child: CustomPaint(
                  painter: _Checker(),
                  child: Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(
                      color: ring ? null : faded(color),
                      shape: BoxShape.circle,
                      border: Border.all(
                          color: ring ? faded(color) : Colors.white38,
                          width: ring ? 6 : 1),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(label,
                  style: const TextStyle(fontSize: 10, color: Colors.white70)),
            ]),
          ),
        );

    Widget step(IconData icon, double by) => _HoldStep(
        icon: icon,
        onStep: () => setWidth(width + by),
        onStart: () => holdFrom = picked.isEmpty ? null : shapes,
        onEnd: () {
          // keep only the step from before the hold
          final from = holdFrom;
          holdFrom = null;
          if (from == null) return;
          final i = undoList.lastIndexOf(from);
          if (i >= 0) undoList.removeRange(i + 1, undoList.length);
        });

    final boxed = BoxDecoration(
        color: _panel,
        border: Border.all(color: Colors.white12),
        borderRadius: BorderRadius.circular(18));
    // left: how the shape looks
    final looks = <Widget>[
          swatch('Fill', s?.color ?? fill, false, 0),
          swatch('Border', s?.stroke ?? stroke, true, 1),
          const SizedBox(width: 4),
          Container(
            height: 36,
            decoration: BoxDecoration(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              step(Icons.remove, -1),
              SizedBox(
                width: 40,
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(sizeText(width),
                        style: const TextStyle(fontSize: 12))),
              ),
              step(Icons.add, 1),
            ]),
          ),
    ];
    // right: the three shortcuts
    final shortcuts = FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(children: [for (var i = 0; i < 3; i++) quickButton(i)]),
    );

    // one-hand mode: two boxes near the bottom, without a divider
    if (look.oneHand) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
        child: SizedBox(
          height: 56,
          child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: boxed,
                  child: Row(mainAxisSize: MainAxisSize.min, children: looks),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    alignment: Alignment.center,
                    decoration: boxed,
                    child: shortcuts,
                  ),
                ),
              ]),
        ),
      );
    }
    return Container(
      height: 52,
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: boxed,
      child: Row(
        children: [
          ...looks,
          Container(
              width: 1,
              height: 28,
              margin: const EdgeInsets.symmetric(horizontal: 6),
              color: Colors.white24),
          Expanded(child: shortcuts),
        ],
      ),
    );
  }

  Widget floating(List<Widget> children) => Material(
        color: _panel,
        shape: const StadiumBorder(side: BorderSide(color: Colors.white12)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
            height: 36,
            child: Row(mainAxisSize: MainAxisSize.min, children: children)),
      );

  Widget key(String label, bool on, VoidCallback toggle) => Material(
        color: on ? _orange : _panel,
        shape: const StadiumBorder(side: BorderSide(color: Colors.white12)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(toggle),
          child: SizedBox(
            width: 52,
            height: 36,
            child: Center(
              child: Text(label,
                  style: TextStyle(
                      fontSize: 12,
                      color: on ? Colors.black : Colors.white)),
            ),
          ),
        ),
      );

  /// The Done (or cancel) button of the tool in use, if it has one.
  Widget? doneChip() {
    if (tool == 'knife' || tool == 'scissors' || tool == 'builder') {
      return FilledButton(
          onPressed: () => choose('select'), child: Text(tr('Done')));
    }
    if (picking != -1) {
      return FilledButton.icon(
          onPressed: () => setState(() => picking = -1),
          icon: const Icon(Icons.close),
          label: Text(tr('Tap a colour on the page')));
    }
    if (gradOn) {
      return FilledButton(
          onPressed: () => setState(() => gradAt = -1),
          child: Text(tr('Done')));
    }
    return null;
  }

  Widget exitChip() => FilledButton.icon(
      onPressed: () => setState(() {
            isolated = 0;
            picked = {};
          }),
      icon: const Icon(Icons.close),
      label: Text(both('Exit group', 'গ্রুপ থেকে বের হন')));

  Widget proofChip() => ActionChip(
      label: Text(viewRgb ? 'RGB' : 'CMYK'),
      onPressed: () => setState(() => viewRgb = !viewRgb));

  /// The same buttons, one over another, for one-hand mode.
  List<Widget> thumbChips() => [
        for (final chip in [
          if (look.proof) proofChip(),
          if (inside != 0) exitChip(),
          if (doneChip() case final done?) done,
        ])
          Padding(padding: const EdgeInsets.only(bottom: 6), child: chip),
      ];

  bool get pointsShown =>
      nodeMode && picked.length == 1 && penIndex == -1 && tool != 'pen';

  /// In one-hand mode the top buttons come down; the pen has its own row
  /// of them above the pen bar.
  bool get lowButtons => look.oneHand && tool != 'pen';

  /// One-hand mode: Back, Layers, Export and Menu stay hidden until asked.
  bool thumbOpen = false;

  Widget thumbToggle() => smallButton(thumbOpen ? Icons.close : Icons.apps,
      () => setState(() => thumbOpen = !thumbOpen));

  /// Choosing one of them hides them all again.
  List<Widget> thumbMenu() => [
        for (final (icon, run) in <(IconData, VoidCallback)>[
          (Icons.arrow_back, () => Navigator.maybePop(context)),
          (Icons.layers_outlined, showLayers),
          (Icons.ios_share, exportSheet),
          (Icons.more_vert, topMenu),
        ])
          smallButton(icon, () {
            setState(() => thumbOpen = false);
            run();
          }),
      ];

  Widget smallButton(IconData icon, VoidCallback onTap, {Color? color}) =>
      IconButton(
          padding: EdgeInsets.zero,
          iconSize: 22,
          constraints: const BoxConstraints.tightFor(width: 44, height: 40),
          icon: Icon(icon, color: color),
          onPressed: onTap);

  /// Shift and Alt on the left, Done and Multi on the right. In one-hand
  /// mode Multi sits beside Alt, with Layers, Export and Menu above them.
  Widget floatingButtons() {
    final canMany =
        picked.isNotEmpty || (tool == 'select' && shapes.isNotEmpty);
    Widget done() => smallButton(
        Icons.check,
        () => setState(() {
              picked = {};
              nodeMode = false;
              many = false;
            }),
        color: Colors.greenAccent);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (lowButtons)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: _panel,
                    shape: const StadiumBorder(
                        side: BorderSide(color: Colors.white12)),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      // the icon stays at the bottom, the rest open above it
                      if (thumbOpen) ...thumbMenu(),
                      thumbToggle(),
                    ]),
                  ),
                ),
              Row(mainAxisSize: MainAxisSize.min, children: [
                key('Shift', shift, () => shift = !shift),
                const SizedBox(width: 6),
                key('Alt', alt, () => alt = !alt),
                if (look.oneHand && canMany) ...[
                  const SizedBox(width: 6),
                  key(tr('Multi'), many, () => many = !many),
                ],
                // the tick stays with Multi
                if (look.oneHand && picked.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  floating([done()]),
                ],
              ]),
            ]),
        const Spacer(),
        Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (look.oneHand) ...[
                if (lowButtons)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: floating([
                      smallButton(
                          Icons.undo, () => history(undoList, redoList)),
                      smallButton(
                          Icons.redo, () => history(redoList, undoList)),
                    ]),
                  ),
              ] else if (canMany)
                floating([
                  if (picked.isNotEmpty) done(),
                  TextButton.icon(
                      style: TextButton.styleFrom(
                          foregroundColor: many ? _orange : Colors.white,
                          textStyle: const TextStyle(fontSize: 12)),
                      onPressed: () => setState(() => many = !many),
                      icon: const Icon(Icons.library_add_check_outlined,
                          size: 18),
                      label: Text(tr('Multi'))),
                ]),
            ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    picked.removeWhere((i) => i >= shapes.length);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      // one-hand mode has no top bar: the canvas gets that room, and
      // Back, Layers, Export and Menu sit near the thumb
      appBar: look.oneHand
          ? null
          : AppBar(
              actions: [
                IconButton(
                    icon: const Icon(Icons.undo),
                    onPressed: () => history(undoList, redoList)),
                IconButton(
                    icon: const Icon(Icons.redo),
                    onPressed: () => history(redoList, undoList)),
                IconButton(
                    icon: const Icon(Icons.layers_outlined),
                    onPressed: showLayers),
                IconButton(
                    icon: const Icon(Icons.ios_share), onPressed: exportSheet),
                IconButton(
                    icon: const Icon(Icons.more_vert), onPressed: topMenu),
              ],
            ),
      body: SafeArea(
          top: look.oneHand,
          bottom: false,
          left: false,
          right: false,
          child: Column(children: [
        if (!look.oneHand) styleBar(),
        if (!look.oneHand && pages.isNotEmpty) pageTabs(),
        Expanded(
            child: LayoutBuilder(builder: (context, limits) {
        final size = limits.biggest;
        if (viewSize == null) {
          viewSize = size;
          fit(size);
        }
        viewSize = size;
        return Stack(
          children: [
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: down,
                onPointerMove: move,
                onPointerUp: up,
                onPointerCancel: up,
                child: ClipRect(
                  child: CustomPaint(painter: _EditorPainter(this)),
                ),
              ),
            ),
            if (!look.oneHand && doneChip() != null)
              Positioned(top: 8, left: 8, child: doneChip()!),
            Positioned(
                left: 8,
                right: 8,
                bottom: picked.isEmpty || look.oneHand ? 6 : 66,
                child: floatingButtons()),
            if (!look.oneHand && inside != 0)
              Positioned(right: 8, top: 26, child: exitChip()),
            if (tool == 'pen')
              Positioned(
                  left: 6,
                  right: 6,
                  bottom: 6,
                  child: !look.oneHand
                      ? penBar()
                      // one-hand mode: undo / redo sit just above the pen bar
                      : Column(mainAxisSize: MainAxisSize.min, children: [
                          ...thumbChips(),
                          Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                            Material(
                              color: _panel,
                              shape: const StadiumBorder(
                                  side: BorderSide(color: Colors.white12)),
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (thumbOpen) ...thumbMenu(),
                                    thumbToggle(),
                                  ]),
                            ),
                            const Spacer(),
                            floating([
                              smallButton(Icons.undo,
                                  () => history(undoList, redoList)),
                              smallButton(Icons.redo,
                                  () => history(redoList, undoList)),
                            ]),
                          ]),
                          const SizedBox(height: 6),
                          penBar(),
                        ])),
            // one-hand mode: Done, Exit group and CMYK come down here
            if (look.oneHand && tool != 'pen')
              Positioned(
                  left: 0,
                  right: 0,
                  bottom: 48,
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: thumbChips())),
            if (tool == 'pencil')
              Positioned(
                  right: 8,
                  // above undo / redo in one-hand mode
                  bottom: look.oneHand ? 52 : 8,
                  child: penChip('Auto join', Icons.link,
                      () => setState(() => autoJoin = !autoJoin), autoJoin)),
            // what is selected; touches go through to the canvas
            if (picked.isNotEmpty &&
                !nodeMode &&
                !gradOn &&
                picking == -1 &&
                !const ['pen', 'knife', 'scissors', 'builder'].contains(tool))
              Positioned(
                  left: 0,
                  right: 0,
                  // below "Exit group" when it is shown up here
                  top: inside != 0 && !look.oneHand ? 72 : 8,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 200),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 5),
                        decoration: BoxDecoration(
                            color: _panel,
                            border: Border.all(color: Colors.white12),
                            borderRadius: BorderRadius.circular(16)),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(selectionInfo(),
                              style: const TextStyle(fontSize: 12)),
                        ),
                      ),
                    ),
                  )),
            // says which colours are shown; a tap compares the two
            if (look.proof && !look.oneHand)
              Positioned(
                  right: 8,
                  // below the point bar or "Exit group" when they are shown
                  top: nodeMode &&
                          picked.length == 1 &&
                          penIndex == -1 &&
                          tool != 'pen'
                      ? 72
                      : inside != 0
                          ? 80
                          : 8,
                  child: proofChip()),
            if (loupe != null && tool == 'pen')
              Positioned(
                  top: 26,
                  // on the side away from the finger
                  left: loupe!.dx > limits.maxWidth / 2 ? 26 : null,
                  right: loupe!.dx > limits.maxWidth / 2 ? null : 8,
                  child: IgnorePointer(
                    child: RawMagnifier(
                      size: const Size(120, 120),
                      magnificationScale: 2,
                      focalPointOffset: loupe! -
                          Offset(
                              loupe!.dx > limits.maxWidth / 2
                                  ? 86
                                  : limits.maxWidth - 68,
                              86),
                      decoration: MagnifierDecoration(
                          shape: CircleBorder(
                              side: BorderSide(color: _orange, width: 2))),
                      child: Center(
                          child: Icon(Icons.add, size: 18, color: _orange)),
                    ),
                  )),
            if (!look.oneHand && pointsShown)
              Positioned(left: 6, right: 6, top: 6, child: pointBar()),
            if (look.floats.isNotEmpty &&
                picked.isNotEmpty &&
                picking == -1 &&
                !const ['pen', 'knife', 'scissors', 'builder'].contains(tool))
              Positioned.fill(
                  // stays clear of the bar at the bottom
                  bottom: look.oneHand ? 6 : 66,
                  child: _FloatingTools(
                      floatingTools(), _panel, _orange, toggleFloat)),
            // lies over the canvas, so the canvas never changes size
            if (!look.oneHand && picked.isNotEmpty && tool != 'pen')
              Positioned(
                  left: 6, right: 6, bottom: 6, child: selectionBar()),
          ],
        );
      })),
        // one-hand mode: these sit under the canvas instead of over it
        if (look.oneHand && pointsShown)
          Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              child: pointBar()),
        if (look.oneHand && picked.isNotEmpty && tool != 'pen')
          Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              child: selectionBar()),
        if (look.oneHand) styleBar(),
        if (look.oneHand && pages.isNotEmpty) pageTabs(),
      ])),
      bottomNavigationBar: ColoredBox(
        color: _panel,
        child: SafeArea(child: toolBar()),
      ),
    );
  }
}

/// - or + : a tap makes one step, holding it keeps stepping.
/// Icons of the Combine menu: the coloured part is what stays.
class _CombineIcon extends CustomPainter {
  const _CombineIcon(this.name, this.fill, this.ink);
  final String name;
  final Color fill, ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48);
    final on = Paint()..color = fill;
    final line = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;
    Path box(double l, double t, double w, [double? h]) =>
        Path()..addRect(Rect.fromLTWH(l, t, w, h ?? w));
    Path poly(List<double> v) => Path()
      ..addPolygon(
          [for (var i = 0; i < v.length; i += 2) Offset(v[i], v[i + 1])], true);
    void solid(Path q) => canvas.drawPath(q, on);
    void edge(Path q) => canvas.drawPath(q, line);
    // a dashed outline is the part that goes away
    void gone(Path q) {
      for (final m in q.computeMetrics()) {
        for (var d = 0.0; d < m.length; d += 7) {
          canvas.drawPath(m.extractPath(d, d + 4), line);
        }
      }
    }

    final a = box(6, 6, 24), b = box(18, 18, 24);
    final both = Path.combine(PathOperation.union, a, b);
    final front = Path.combine(PathOperation.difference, a, b);
    switch (name) {
      case 'Unite':
        solid(both);
        edge(both);
      case 'Minus Front':
        solid(front);
        gone(b);
      case 'Overlap':
        gone(a);
        gone(b);
        solid(box(18, 18, 12));
      case 'Exclude':
        solid(Path.combine(PathOperation.xor, a, b));
        edge(a);
        edge(b);
      case 'Divide':
        solid(poly([3, 3, 27, 3, 27, 13, 13, 13, 13, 27, 3, 27]));
        solid(box(19, 19, 8));
        solid(poly([35, 19, 45, 19, 45, 45, 19, 45, 19, 35, 35, 35]));
      case 'Builder':
        edge(both);
        solid(front);
        canvas.drawCircle(const Offset(34, 34), 11, on);
        final plus = Paint()
          ..color = Colors.white
          ..strokeWidth = 3;
        canvas.drawLine(const Offset(28, 34), const Offset(40, 34), plus);
        canvas.drawLine(const Offset(34, 28), const Offset(34, 40), plus);
      case 'Blend Steps':
        edge(box(4, 18, 10));
        canvas.drawRect(const Rect.fromLTWH(18, 16, 12, 14),
            Paint()..color = fill.withValues(alpha: 0.6));
        canvas.drawCircle(const Offset(38, 23), 8, on);
      case 'Mask':
        canvas.drawCircle(const Offset(24, 24), 17, line);
        solid(box(9, 16, 30, 6));
        solid(box(9, 27, 30, 6));
      default: // Separate
        solid(box(4, 4, 17));
        solid(box(27, 27, 17));
        edge(Path()
          ..moveTo(27, 21)
          ..lineTo(39, 9)
          ..moveTo(31, 9)
          ..lineTo(39, 9)
          ..lineTo(39, 17)
          ..moveTo(21, 27)
          ..lineTo(9, 39)
          ..moveTo(9, 31)
          ..lineTo(9, 39)
          ..lineTo(17, 39));
    }
  }

  @override
  bool shouldRepaint(_CombineIcon o) =>
      o.name != name || o.fill != fill || o.ink != ink;
}

class _HoldStep extends StatefulWidget {
  const _HoldStep(
      {required this.icon,
      required this.onStep,
      required this.onStart,
      required this.onEnd,
      this.onTap,
      this.size = const Size(30, 36),
      this.iconSize = 18});
  final IconData icon;
  final VoidCallback onStep, onStart, onEnd;
  final VoidCallback? onTap; // null: a tap is one step
  final Size size;
  final double iconSize;

  @override
  State<_HoldStep> createState() => _HoldStepState();
}

class _HoldStepState extends State<_HoldStep> {
  Timer? timer;

  void start() {
    widget.onStart();
    widget.onStep();
    timer?.cancel();
    timer = Timer.periodic(
        const Duration(milliseconds: 90), (_) => widget.onStep());
  }

  void stop() {
    if (timer == null) return;
    timer!.cancel();
    timer = null;
    widget.onEnd();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerUp: (_) => stop(),
        onPointerCancel: (_) => stop(),
        child: InkResponse(
            radius: 20,
            onTap: widget.onTap ?? widget.onStep,
            onLongPress: start,
            child: SizedBox(
                width: widget.size.width,
                height: widget.size.height,
                child: Icon(widget.icon, size: widget.iconSize))),
      );
}

/// Draws the page plus selection box, points and guide lines.
class _EditorPainter extends CustomPainter {
  _EditorPainter(this.state);
  final _CanvasScreenState state;

  @override
  void paint(Canvas canvas, Size size) {
    final z = state.zoom;
    final page = Size(state.widget.width, state.widget.height);
    // the drawing itself; in CMYK preview its colours are changed
    void art(Canvas canvas) {
      canvas.save();
      canvas.translate(state.pan.dx, state.pan.dy);
      canvas.scale(z);
      canvas.save();
      if (state.clear) {
        // squares show where the page is see-through; only those on screen
        final seen = Rect.fromLTWH(0, 0, page.width, page.height).intersect(
            Rect.fromLTWH(-state.pan.dx / z, -state.pan.dy / z, size.width / z,
                size.height / z));
        canvas.drawRect(seen, Paint()..color = Colors.white);
        final cell = 10 / z;
        final grey = Paint()..color = const Color(0xFFD0D0D4);
        for (var i = (seen.left / cell).floor(); i * cell < seen.right; i++) {
          for (var j = (seen.top / cell).floor(); j * cell < seen.bottom; j++) {
            if ((i + j).isOdd) {
              canvas.drawRect(
                  Rect.fromLTWH(i * cell, j * cell, cell, cell).intersect(seen),
                  grey);
            }
          }
        }
      }
      if (look.marks) paintBleedPaper(canvas, page);
      ArtPainter(state.shapes, -1, background: !state.clear,
              kept: state.kept,
              clip: !look.outside)
          .paint(canvas, page);
      canvas.restore();
      if (state.inside != 0) {
        canvas.drawRect(
            Offset.zero & page, Paint()..color = const Color(0xAA000000));
        ArtPainter([
          for (final s in state.shapes)
            if (s.group == state.inside) s
        ], -1, background: false, kept: state.kept)
            .paint(canvas, page);
      }
      canvas.restore();
    }

    if (look.proof && !state.viewRgb) {
      Proof.paint(canvas, size, art);
    } else {
      art(canvas);
    }
    // marks, handles and guides keep their own colours
    canvas.save();
    canvas.translate(state.pan.dx, state.pan.dy);
    canvas.scale(z);
    if (look.marks) paintBleedMarks(canvas, page, z);
    if (state.safeArea) paintSafeArea(canvas, page, z);
    for (final s in state.shapes) {
      if (s.name != photoSlot || s.hidden) continue;
      final hint = TextPainter(
        text: TextSpan(
            text: both('＋ Add photo', '＋ ছবি দিন'),
            style: TextStyle(
                color: Colors.white,
                fontFamily: 'HindSiliguri',
                fontSize: s.box.shortestSide / 9)),
        textDirection: TextDirection.ltr,
      )..layout();
      hint.paint(
          canvas, s.box.center - Offset(hint.width / 2, hint.height / 2));
    }
    // forget drawings of shapes that are gone, to save memory
    if (state.kept.isNotEmpty) {
      final alive = state.shapes.toSet();
      state.kept.removeWhere((shape, drawing) {
        if (alive.contains(shape)) return false;
        drawing.$2.dispose();
        return true;
      });
    }

    if (state.tool == 'pen' || (state.tool == 'pencil' && state.autoJoin)) {
      final rim = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 / z
        ..color = const Color(0xFF00B0FF);
      final white = Paint()..color = Colors.white;
      for (final s in state.shapes) {
        if (!state.openLine(s)) continue;
        final (a, b) = state.endsOf(s);
        for (final at in [a, b]) {
          final r = Rect.fromCircle(center: at, radius: 4.5 / z);
          canvas.drawRect(r, white);
          canvas.drawRect(r, rim);
        }
      }
      final first = state.joinFrom;
      if (first != null && state.shapes.contains(first.$1)) {
        final (a, b) = state.endsOf(first.$1);
        canvas.drawCircle(first.$2 ? b : a, 12 / z, rim);
      }
    }

    if (state.tool == 'builder') {
      for (final x in state.touched) {
        canvas.drawPath(x.worldPath, Paint()..color = const Color(0x66FF7A3D));
      }
      if (state.trail.length > 1) {
        canvas.drawPath(
            Path()..addPolygon(state.trail, false),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3 / z
              ..color = state.alt ? Colors.red : Colors.black);
      }
    }

    if (state.tool == 'knife' && state.trail.length > 1) {
      canvas.drawPath(
          Path()..addPolygon(state.trail, false),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2 / z
            ..color = Colors.red);
    }

    if (state.drag == 'box') {
      final area = Rect.fromPoints(state.start, state.boxTo);
      canvas.drawRect(area, Paint()..color = _orange.withValues(alpha: 0.13));
      canvas.drawRect(
          area,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1 / z
            ..color = _orange);
    }

    final faint = Paint()
      ..color = const Color(0x332196F3)
      ..strokeWidth = 1 / z;
    if (state.grid) {
      for (var v = state.cell; v < page.width; v += state.cell) {
        canvas.drawLine(Offset(v, 0), Offset(v, page.height), faint);
      }
      for (var v = state.cell; v < page.height; v += state.cell) {
        canvas.drawLine(Offset(0, v), Offset(page.width, v), faint);
      }
    }
    if (state.spokes > 0) {
      final middle = Offset(page.width / 2, page.height / 2);
      final ray = Paint()
        ..color = Colors.pink.withValues(alpha: 0.5)
        ..strokeWidth = 1 / z;
      for (var k = 0; k < state.spokes; k++) {
        canvas.drawLine(
            middle,
            middle +
                Offset.fromDirection(
                    2 * math.pi * k / state.spokes - math.pi / 2,
                    page.longestSide / 2),
            ray);
      }
      // the other copies are seen while the first is being drawn
      if (state.drag == 'draw' && state.shapes.length > state.before.length) {
        for (var k = 1; k < state.spokes; k++) {
          ArtPainter(const [], -1)
              .drawShape(canvas, state.spoke(state.shapes.last, k));
        }
      }
    }
    if (state.mirror) {
      canvas.drawLine(Offset(page.width / 2, 0),
          Offset(page.width / 2, page.height), faint..color = Colors.pink);
    }

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = _orange
      ..strokeWidth = 1.5 / z;
    final solid = Paint()..color = _orange;
    final white = Paint()..color = Colors.white;

    final guide = Paint()
      ..color = Colors.cyan
      ..strokeWidth = 1 / z;
    for (final x in [if (state.ruler) ...state.vGuides]) {
      canvas.drawLine(Offset(x, 0), Offset(x, page.height), guide);
    }
    for (final y in [if (state.ruler) ...state.hGuides]) {
      canvas.drawLine(Offset(0, y), Offset(page.width, y), guide);
    }
    final gx = state.guideX, gy = state.guideY;
    if (gx != null) {
      canvas.drawLine(Offset(gx, 0), Offset(gx, page.height), line);
    }
    if (gy != null) {
      canvas.drawLine(Offset(0, gy), Offset(page.width, gy), line);
    }

    void label(String text, Offset at) {
      final t = TextPainter(
        text: TextSpan(
            text: text,
            style: TextStyle(color: Colors.white, fontSize: 11 / z)),
        textDirection: TextDirection.ltr,
      )..layout();
      final box = Rect.fromCenter(
          center: at, width: t.width + 8 / z, height: t.height + 2 / z);
      canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(4 / z)),
          Paint()..color = const Color(0xFFD81B60));
      t.paint(canvas, at - Offset(t.width / 2, t.height / 2));
    }

    final pink = Paint()
      ..color = const Color(0xFFD81B60)
      ..strokeWidth = 1.2 / z;
    for (final (a, b) in state.gaps) {
      final flat = (a.dy - b.dy).abs() < 0.01;
      final end = flat ? Offset(0, 4 / z) : Offset(4 / z, 0);
      canvas.drawLine(a, b, pink);
      canvas.drawLine(a - end, a + end, pink);
      canvas.drawLine(b - end, b + end, pink);
      label(sizeText((b - a).distance), (a + b) / 2);
    }
    final tilt = state.turnShown;
    if (tilt != null && state.picked.isNotEmpty) {
      final c = state.frame.$1.center;
      final far = Offset.fromDirection(tilt, 90 / z);
      canvas.drawLine(c - far, c + far, pink);
      var deg = (tilt * 180 / math.pi).round() % 360;
      if (deg > 180) deg -= 360;
      label('$deg°', c + far);
    }

    void dot(Offset p) {
      canvas.drawCircle(p, 7 / z, white);
      canvas.drawCircle(p, 7 / z, line);
    }

    void points(Shape s) {
      final c = s.box.center;
      Offset at(int i) => turn(s.points[i], c, s.angle);
      // outlined letters have many points: smaller dots, and handles
      // only on the point that was touched
      final many = s.breaks.isNotEmpty;
      for (var i = 0; i < s.points.length; i++) {
        if (many) {
          if (i % 3 != 0 && i ~/ 3 != state.chosenPoint) continue;
          if (i % 3 == 0) {
            canvas.drawCircle(at(i), 5 / z, white);
            canvas.drawCircle(at(i), 5 / z, line);
            continue;
          }
        }
        if (s.type == 'pen' && i % 3 != 0) {
          if (state.tool == 'pen') {
            final shown = state.penIndex != -1
                ? s.points.length ~/ 3 - 1
                : state.chosenPoint;
            if (i ~/ 3 != shown) continue;
          }
          final anchor = i - i % 3;
          if (s.points[i] == s.points[anchor]) continue;
          canvas.drawLine(at(anchor), at(i), line);
          canvas.drawCircle(at(i), 6 / z, solid);
        } else {
          dot(at(i));
        }
      }
    }

    if (state.penIndex != -1 && state.penIndex < state.shapes.length) {
      points(state.shapes[state.penIndex]);
    } else if (state.picked.isNotEmpty) {
      if (state.nodeMode) {
        final x = state.shapes[state.picked.first];
        points(x);
        final at = state.chosenPoint * (x.type == 'pen' ? 3 : 1);
        if (at >= 0 && at < x.points.length) {
          canvas.drawCircle(
              turn(x.points[at], x.box.center, x.angle), 7 / z, solid);
        }
      } else {
        final h = state.handles;
        canvas.drawPath(Path()..addPolygon(h.sublist(0, 4), true), line);
        if (state.gradOn) {
          final ends = state.gradientDots;
          final colours =
              state.layerOf(state.shapes[state.gradAt]).stopList;
          final from = ends.length == 2
              ? ends.first
              : state.shapes[state.gradAt].box.center;
          canvas.drawLine(from, ends.last, line);
          for (var i = 0; i < ends.length; i++) {
            final colour = ends.length == 2 && i == 0
                ? colours.first.$2
                : colours.last.$2;
            canvas.drawCircle(ends[i], 12 / z, white);
            canvas.drawCircle(ends[i], 9 / z, Paint()..color = colour);
            canvas.drawCircle(ends[i], 12 / z, line);
          }
        } else if (!state.picked.any((i) => state.shapes[i].locked)) {
          canvas.drawLine((h[0] + h[1]) / 2, h[4], line);
          for (final p in h) {
            dot(p);
          }
          for (final (_, p) in state.sideSpots) {
            canvas.drawCircle(p, 5 / z, white);
            canvas.drawCircle(p, 5 / z, line);
          }
          for (final p in state.cornerDots) {
            canvas.drawCircle(p, 6 / z, white);
            canvas.drawCircle(p, 6 / z, line);
            canvas.drawCircle(p, 2 / z, solid);
          }
        }
      }
    }
    canvas.restore();
    if (state.ruler) {
      paintRuler(canvas, size, z, state.pan,
          state.picked.isEmpty ? null : state.frame.$1);
    }
  }

  /// What the PDF will have outside the page: white paper, and boxes that
  /// fill the whole page go on into it.
  void paintBleedPaper(Canvas canvas, Size page) {
    final outer = (Offset.zero & page).inflate(bleedPx);
    canvas.drawRect(outer, Paint()..color = Colors.white);
    for (final s in state.shapes) {
      if (s.hidden || s.type != 'rect' || s.angle != 0) continue;
      final r = s.box;
      if (r.left <= 0.5 &&
          r.top <= 0.5 &&
          r.right >= page.width - 0.5 &&
          r.bottom >= page.height - 0.5) {
        canvas.drawRect(outer, Paint()..color = s.color);
      }
    }
  }

  /// Red: will be cut away. Green dashes: keep words inside this.
  void paintBleedMarks(Canvas canvas, Size page, double z) {
    final trim = Offset.zero & page;
    final outer = trim.inflate(bleedPx);
    canvas.drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(outer)
          ..addRect(trim),
        Paint()..color = const Color(0x66FF1744));
    final cut = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / z
      ..color = const Color(0xFFFF1744);
    canvas.drawRect(trim, cut);
    final safe = trim.deflate(math.min(bleedPx, page.shortestSide / 4));
    final green = Paint()
      ..strokeWidth = 1 / z
      ..color = const Color(0xFF00C853);
    final dash = 6 / z;
    for (var v = safe.left; v < safe.right; v += dash * 2) {
      final to = math.min(v + dash, safe.right);
      for (final y in [safe.top, safe.bottom]) {
        canvas.drawLine(Offset(v, y), Offset(to, y), green);
      }
    }
    for (var v = safe.top; v < safe.bottom; v += dash * 2) {
      final to = math.min(v + dash, safe.bottom);
      for (final x in [safe.left, safe.right]) {
        canvas.drawLine(Offset(x, v), Offset(x, to), green);
      }
    }
    // the crop marks, as they will be printed
    final mark = Paint()
      ..strokeWidth = 1 / z
      ..color = Colors.white;
    final long = bleedPx * 18 / (3 * 72 / 25.4);
    for (final x in [trim.left, trim.right]) {
      for (final y in [trim.top, trim.bottom]) {
        final dx = x == trim.left ? -1.0 : 1.0;
        final dy = y == trim.top ? -1.0 : 1.0;
        canvas.drawLine(Offset(x + dx * bleedPx, y),
            Offset(x + dx * (bleedPx + long), y), mark);
        canvas.drawLine(Offset(x, y + dy * bleedPx),
            Offset(x, y + dy * (bleedPx + long)), mark);
      }
    }
    final note = TextPainter(
      text: TextSpan(
          text: both('Red = cut off (3 mm)   Green = keep words inside',
              'লাল = কাটা পড়বে (৩ মিমি)   সবুজ = লেখা ভেতরে রাখুন'),
          style: TextStyle(
              color: Colors.white70,
              fontFamily: 'HindSiliguri',
              fontSize: 11 / z)),
      textDirection: TextDirection.ltr,
    )..layout();
    note.paint(canvas, Offset(0, outer.bottom + long));
  }

  @override
  bool shouldRepaint(_EditorPainter old) => true;
}

/// One layer, made to fit a small square.
/// Keep words inside the dashed line. The red parts are what YouTube covers.
void paintSafeArea(Canvas canvas, Size page, double zoom) {
  final cover = Paint()..color = const Color(0x77FF1744);
  final line = Paint()
    ..color = const Color(0xFF00E676)
    ..strokeWidth = 1.5 / zoom;
  final w = page.width, h = page.height;
  // the time label, and the watched bar along the bottom
  canvas.drawRect(Rect.fromLTRB(w * 0.83, h * 0.83, w * 0.98, h * 0.95), cover);
  canvas.drawRect(Rect.fromLTRB(0, h * 0.975, w, h), cover);
  final r = Rect.fromLTRB(w * 0.05, h * 0.05, w * 0.95, h * 0.95);
  void dashes(Offset a, Offset b) {
    for (var i = 0; i < 30; i += 2) {
      canvas.drawLine(
          Offset.lerp(a, b, i / 30)!, Offset.lerp(a, b, (i + 1) / 30)!, line);
    }
  }

  dashes(r.topLeft, r.topRight);
  dashes(r.topRight, r.bottomRight);
  dashes(r.bottomLeft, r.bottomRight);
  dashes(r.topLeft, r.bottomLeft);
}

class _ThumbPainter extends CustomPainter {
  _ThumbPainter(this.shape, [this.all]);
  final Shape shape;
  final List<Shape>? all; // a whole group, back to front

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRRect(RRect.fromRectAndRadius(
        Offset.zero & size, const Radius.circular(6)));
    canvas.drawRect(
        Offset.zero & size, Paint()..color = const Color(0xFFBDBDBD));
    final list = all ?? [shape];
    var r = list.first.visual.inflate(list.first.width + list.first.outline + 1);
    for (final s in list.skip(1)) {
      r = r.expandToInclude(s.visual.inflate(s.width + s.outline + 1));
    }
    if (r.longestSide <= 0) return;
    final k = (size.shortestSide - 4) / r.longestSide;
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(k);
    canvas.translate(-r.center.dx, -r.center.dy);
    final painter = ArtPainter(const [], -1);
    for (final s in list) {
      if (all == null || !s.hidden) painter.drawShape(canvas, s);
    }
  }

  @override
  bool shouldRepaint(_ThumbPainter old) =>
      old.shape != shape || all != null;
}

/// Draws only the artwork. Used by thumbnails and PNG export too.
class ArtPainter extends CustomPainter {
  ArtPainter(this.shapes, this.selected,
      {this.background = true, this.kept, this.clip = true});

  /// False only in the editor, when items may show beyond the page.
  final bool clip;

  /// Editor only: finished drawings of heavy shapes, so that they are not
  /// built again on every finger movement. A changed shape is a new object.
  final Map<Shape, (double, ui.Picture)>? kept;
  final List<Shape> shapes;
  final int selected;
  final bool background;

  @override
  void paint(Canvas canvas, Size size) {
    if (clip) canvas.clipRect(Offset.zero & size);
    if (background) {
      canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    }
    for (var i = 0; i < shapes.length; i++) {
      final s = shapes[i];
      if (s.frosted && !s.hidden) {
        paintFrosted(canvas, size, shapes.sublist(0, i), s);
      } else {
        drawWithShadow(canvas, s);
      }
    }
  }

  /// Glass: inside [s] the things [behind] it are seen through it. Frosted
  /// blurs them; liquid bends them at the edge and catches the light.
  void paintFrosted(
      Canvas canvas, Size size, List<Shape> behind, Shape s) {
    // copies are made on every drawing, so they are not kept
    final plain = ArtPainter(const [], -1);
    final liquid = s.blurStyle == 9;
    final amount = (s.blurAmount / 100).clamp(0.0, 1.0).toDouble();
    final short = s.box.shortestSide.clamp(20.0, 2000.0).toDouble();
    final window = s.copy(opacity: 1);
    final sigma = liquid ? frostSigma(s) * 0.2 : frostSigma(s);

    void page() {
      if (background) {
        canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
      }
      for (final b in behind) {
        // another glass behind is only its coat, so the work stays small
        if (b.frosted) {
          if (!b.hidden) {
            plain.drawSharp(canvas, b.copy(opacity: b.opacity * 0.25));
          }
        } else {
          drawWithShadow(canvas, b);
        }
      }
    }

    void blurred() {
      canvas.saveLayer(
          null,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
                sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp));
      page();
      canvas.restore();
    }

    if (s.blend != 0) {
      canvas.saveLayer(null, Paint()..blendMode = blendModes[s.blend].$3);
    }
    if (s.hasShadow) drawShadow(canvas, s);
    // the shape is the window...
    canvas.saveLayer(null, Paint());
    plain.drawSharp(canvas, window);
    // ...and only inside it the page behind shows
    canvas.saveLayer(null, Paint()..blendMode = BlendMode.srcIn);
    if (!liquid) {
      blurred();
    } else {
      // clear glass with a little more colour
      canvas.saveLayer(
          null,
          Paint()
            ..colorFilter = const ColorFilter.matrix([
              1.2756, -0.2503, -0.0253, 0, 0, //
              -0.0744, 1.0997, -0.0253, 0, 0, //
              -0.0744, -0.2503, 1.3247, 0, 0, //
              0, 0, 0, 1, 0,
            ]));
      blurred();
      canvas.restore();

      // the lens: near the edge the page is seen larger
      final c = s.box.center;
      final k = 1.08 + amount * 0.22;
      final edge = short * (0.03 + amount * 0.07);
      canvas.saveLayer(null, Paint());
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.scale(k);
      canvas.translate(-c.dx, -c.dy);
      blurred();
      canvas.restore();
      // keep it only along the edge: a soft copy of what is outside
      canvas.saveLayer(
          null,
          Paint()
            ..blendMode = BlendMode.dstIn
            ..colorFilter = const ColorFilter.matrix([
              1, 0, 0, 0, 0, //
              0, 1, 0, 0, 0, //
              0, 0, 1, 0, 0, //
              0, 0, 0, 2, 0,
            ]));
      canvas.saveLayer(
          null,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(
                sigmaX: edge, sigmaY: edge, tileMode: TileMode.clamp));
      canvas.drawPaint(Paint()..color = const Color(0xFF000000));
      canvas.saveLayer(null, Paint()..blendMode = BlendMode.dstOut);
      plain.drawSharp(canvas, window);
      canvas.restore();
      canvas.restore();
      canvas.restore();
      canvas.restore();
    }
    canvas.restore();
    canvas.restore();

    // a thin coat of its own colour
    plain.drawSharp(
        canvas, s.copy(opacity: s.opacity * (liquid ? 0.12 : 0.25)));

    if (liquid) {
      final d = (short * 0.015).clamp(1.5, 10.0).toDouble();
      // light on the edge: the shape minus itself moved a little
      void rim(Offset move, Color light) {
        canvas.saveLayer(null,
            Paint()..colorFilter = ColorFilter.mode(light, BlendMode.srcIn));
        plain.drawSharp(canvas, window);
        canvas.saveLayer(null, Paint()..blendMode = BlendMode.dstOut);
        canvas.translate(move.dx, move.dy);
        plain.drawSharp(canvas, window);
        canvas.restore();
        canvas.restore();
      }

      rim(Offset(d, d), Color.fromRGBO(255, 255, 255, 0.85 * s.opacity));
      rim(Offset(-d, -d), Color.fromRGBO(255, 255, 255, 0.45 * s.opacity));
    }
    if (s.blend != 0) canvas.restore();
  }

  void drawWithShadow(Canvas canvas, Shape s) {
    if (s.hidden) return;
    if (s.blend != 0) {
      canvas.saveLayer(null, Paint()..blendMode = blendModes[s.blend].$3);
    }
    if (s.hasShadow) drawShadow(canvas, s);
    drawShape(canvas, s);
    if (s.blend != 0) canvas.restore();
  }

  void drawShadow(Canvas canvas, Shape s) {
    final sigma = s.blur / 2;
    canvas.save();
    canvas.saveLayer(
        null,
        Paint()
          ..colorFilter =
              ColorFilter.mode(s.shadowInk, BlendMode.srcIn)
          ..imageFilter = ui.ImageFilter.blur(
              sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal));
    canvas.translate(s.shadowOffset.dx, s.shadowOffset.dy);
    drawShape(canvas, s);
    canvas.restore();
    canvas.restore();
  }

  void drawShape(Canvas canvas, Shape s) {
    // frosted glass keeps a sharp edge; its blur is made in paintFrosted
    if (s.blurStyle == 0 || s.blurStyle >= 8 || s.blurAmount <= 0) {
      return drawSharp(canvas, s);
    }
    paintBlurred(canvas, s, (c) => drawSharp(c, s));
  }

  void drawSharp(Canvas canvas, Shape s) {
      final c = s.box.center;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(s.angle);
      canvas.translate(-c.dx, -c.dy);
      if (s.opacity < 1) {
        canvas.saveLayer(null,
            Paint()..color = Color.fromRGBO(0, 0, 0, s.opacity));
      }
      final heavy = s.type == 'text' ||
          (s.type == 'image' && s.outline > 0) ||
          s.deco.warp != 0 ||
          (s.type != 'clip' && (s.profile > 0 || s.dash > 0));
      final store = kept;
      if (s.fade != 0) canvas.saveLayer(null, Paint());
      final shaded =
          s.vignette > 0 && (s.type == 'image' || s.picture != null);
      if (shaded) canvas.saveLayer(null, Paint());
      if (store == null || !heavy) {
        drawBody(canvas, s);
      } else {
        // sharp enough for this zoom; redone only when zoomed much further
        final m = canvas.getTransform();
        final now = math.max(0.05, math.sqrt(m[0] * m[0] + m[1] * m[1]));
        final level = math
            .pow(1.5, (math.log(now) / math.log(1.5)).ceil())
            .toDouble();
        var have = store[s];
        if (have == null || have.$1 != level) {
          have?.$2.dispose();
          final recorder = ui.PictureRecorder();
          drawBody(Canvas(recorder)..scale(level), s);
          have = store[s] = (level, recorder.endRecording());
        }
        canvas.save();
        canvas.scale(1 / have.$1);
        canvas.drawPicture(have.$2);
        canvas.restore();
      }
      if (shaded) {
        paintVignette(canvas, s);
        canvas.restore();
      }
      if (s.fade != 0) {
        paintFade(canvas, s);
        canvas.restore();
      }
      if (s.opacity < 1) canvas.restore();
      canvas.restore();
  }

  /// Darkens the corners of a photo.
  void paintVignette(Canvas canvas, Shape s) {
    final r = s.box;
    final c = r.center;
    final shade = ui.Gradient.radial(
        Offset.zero,
        1,
        [
          const Color(0x00000000),
          Color.fromRGBO(0, 0, 0, s.vignette.clamp(0.0, 1.0).toDouble())
        ],
        [0.45, 1],
        TileMode.clamp,
        Float64List.fromList([
          math.max(r.width, 1.0) / 2 * math.sqrt2, 0, 0, 0, //
          0, math.max(r.height, 1.0) / 2 * math.sqrt2, 0, 0, //
          0, 0, 1, 0, c.dx, c.dy, 0, 1
        ]));
    // only where the photo already is
    canvas.drawRect(
        r.inflate(s.outline + s.width + 2),
        Paint()
          ..shader = shade
          ..blendMode = BlendMode.srcATop);
  }

  /// Keeps of the shape only as much as the fade allows.
  void paintFade(Canvas canvas, Shape s) {
    final r = s.box;
    final c = r.center;
    final w = math.max(r.width, 1.0), h = math.max(r.height, 1.0);
    final from = s.fadeFrom.clamp(0.0, 0.99).toDouble();
    final to = s.fadeTo.clamp(from + 0.01, 1.0).toDouble();
    const solid = Color(0xFF000000), clear = Color(0x00000000);
    final flip = s.fadeFlip && s.fade != 1;
    final colours = flip ? [clear, solid] : [solid, clear];
    final ui.Gradient shade;
    if (s.fade == 1) {
      final a = s.fadeAngle * math.pi / 180;
      final way = Offset(math.cos(a), math.sin(a));
      final half = way * ((w * way.dx.abs() + h * way.dy.abs()) / 2);
      shade = ui.Gradient.linear(c - half, c + half, colours, [from, to]);
    } else {
      // a circle of size 1, stretched to the box's oval or kept round
      final round = math.sqrt(w * w + h * h) / 2;
      final sx = s.fade == 3 ? round : w / 2 * math.sqrt2;
      final sy = s.fade == 3 ? round : h / 2 * math.sqrt2;
      shade = ui.Gradient.radial(
          Offset.zero,
          1,
          colours,
          [from, to],
          TileMode.clamp,
          Float64List.fromList(
              [sx, 0, 0, 0, 0, sy, 0, 0, 0, 0, 1, 0, c.dx, c.dy, 0, 1]));
    }
    // wide enough for borders, glow and arrow heads too
    final pad = r.longestSide + s.width * 6 + s.outline + s.fx.spread +
        s.size + 200;
    canvas.drawRect(
        r.inflate(pad),
        Paint()
          ..shader = shade
          ..blendMode = BlendMode.dstIn);
  }

  void drawBody(Canvas canvas, Shape s) {
    if (s.deco.warp == 0) return drawContent(canvas, s);
    final pad = s.width * 2 +
        s.outline +
        s.fx.spread +
        (s.type == 'text' ? s.size * 0.2 : 2) +
        (s.isLine ? math.max(s.width, 2) * 5 * s.headSize : 0);
    // on the editor's screen the picture needs the phone's fine dots, or it
    // is stretched and looks blurred; an export already has its full size
    paintWarped(canvas, s.deco, s.box, s.box.inflate(pad),
        (c) => drawContent(c, s),
        sharp: kept == null
            ? 1
            : ui.PlatformDispatcher.instance.views.first.devicePixelRatio);
  }

  void drawContent(Canvas canvas, Shape s) {
      if (s.type == 'clip') {
        canvas.save();
        canvas.transform(s.mapping);
        canvas.clipPath(s.kids.last.worldPath);
        for (var i = 0; i < s.kids.length - 1; i++) {
          drawWithShadow(canvas, s.kids[i]);
        }
        canvas.restore();
        if (s.width > 0) {
          canvas.drawPath(
              s.path,
              Paint()
                ..style = PaintingStyle.stroke
                ..color = s.stroke
                ..strokeWidth = s.width);
        }
      } else if (s.type == 'image') {
        drawPhoto(canvas, s);
      } else if (s.type == 'text') {
        if (s.bent) {
          paintBent(canvas, s);
        } else {
          paintText(canvas, s, s.points[0], s.box);
        }
      } else {
        if (!s.isLine) {
          final paint = Paint()..color = s.color;
          if (s.color2 != null) {
            paint
              ..color = Colors.black
              ..shader = s.shader;
          }
          canvas.drawPath(s.path, paint);
          for (final u in s.uppers) {
            canvas.drawPath(
                s.path,
                Paint()
                  ..color = Colors.black
                  ..shader = u.shader);
          }
          if (s.picture != null) paintShapePhoto(canvas, s, photoFilter(s));
          if (s.deco.pattern != 0) {
            canvas.drawPath(s.path, patternPaint(s.deco));
          }
        }
        if (s.isLine || s.width > 0) {
          final w = s.isLine ? math.max(s.width, 2).toDouble() : s.width;
          final shifted = !s.isLine && s.side != 0 && s.profile == 0;
          if (shifted) {
            // draw twice as wide and keep only one half
            canvas.save();
            canvas.clipPath(s.side == 1
                ? s.path
                : Path.combine(PathOperation.difference,
                    Path()..addRect(s.box.inflate(w * 4)), s.path));
          }
          for (final part in s.profile > 0 ? profileShapes(s) : const <List<Offset>>[]) {
            canvas.drawPath(
                Path()..addPolygon(part, true), Paint()..color = s.stroke);
          }
          if (s.profile == 0) canvas.drawPath(
              s.dash > 0
                  ? _dashed(s.path, math.max(s.width, 2), s.dash)
                  : s.path,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeCap = s.cap == 0 || s.dash >= 3
                    ? StrokeCap.round
                    : (s.cap == 1 ? StrokeCap.butt : StrokeCap.square)
                ..strokeJoin = StrokeJoin.values[[1, 0, 2][s.join]]
                ..color = s.stroke
                ..strokeWidth = shifted ? w * 2 : w);
          if (shifted) canvas.restore();
          for (final head in lineHeads(s)) {
            canvas.drawPath(head, Paint()..color = s.stroke);
          }
        }
      }
  }

  void drawPhoto(Canvas canvas, Shape s) {
    final r = s.box;
    final image = s.picture?.image;
    if (image == null) {
      canvas.drawRect(r, Paint()..color = Colors.black12);
      return;
    }
    canvas.save();
    // flipped photos have their corner points swapped
    canvas.translate(r.center.dx, r.center.dy);
    canvas.scale(s.points[1].dx < s.points[0].dx ? -1 : 1,
        s.points[1].dy < s.points[0].dy ? -1 : 1);
    canvas.translate(-r.center.dx, -r.center.dy);
    // inside the mirrored canvas the corners are swapped back
    final rounded = s.rounded(r,
        mirrorX: s.points[1].dx < s.points[0].dx,
        mirrorY: s.points[1].dy < s.points[0].dy);
    final from = Rect.fromLTRB(
        s.crop.left * image.width,
        s.crop.top * image.height,
        s.crop.right * image.width,
        s.crop.bottom * image.height);
    if (s.outline > 0) {
      // the photo's shape in one colour, moved a little to every side
      final edge = Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = ColorFilter.mode(s.stroke, BlendMode.srcIn);
      for (final far in [s.outline, s.outline / 2]) {
        for (var i = 0; i < 32; i++) {
          final d = Offset.fromDirection(i * math.pi / 16, far);
          canvas.save();
          canvas.clipRRect(rounded.shift(d));
          canvas.drawImageRect(image, from, r.shift(d), edge);
          canvas.restore();
        }
      }
    }
    canvas.save();
    canvas.clipRRect(rounded);
    canvas.drawImageRect(
        image,
        from,
        r,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = photoFilter(s));
    canvas.restore();
    canvas.restore();
    if (s.width > 0) {
      canvas.drawRRect(
          s.rounded(r),
          Paint()
            ..style = PaintingStyle.stroke
            ..color = s.stroke
            ..strokeWidth = s.width);
    }
  }

  @override
  bool shouldRepaint(ArtPainter old) => true;
}

/// Full screen crop. Returns the part to keep, as fractions 0..1.
class _CropScreen extends StatefulWidget {
  const _CropScreen(this.image, this.start);
  final ui.Image image;
  final Rect start;

  @override
  State<_CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<_CropScreen> {
  late Rect area = widget.start;
  double? ratio; // width / height, null = free
  int corner = -1; // -1 = move the whole box

  /// The same ratio measured in fractions of the photo.
  double? get shape => ratio == null
      ? null
      : ratio! * widget.image.height / widget.image.width;

  void choose(double? value) {
    setState(() {
      ratio = value;
      final k = shape;
      if (k == null) return;
      // the biggest box of this ratio, in the middle
      final w = math.min(1.0, k);
      final h = w / k;
      area = Rect.fromCenter(
          center: const Offset(0.5, 0.5), width: w, height: h);
    });
  }

  void drag(Offset d) {
    setState(() {
      if (corner == -1) {
        area = area.shift(Offset(
            d.dx.clamp(-area.left, 1 - area.right).toDouble(),
            d.dy.clamp(-area.top, 1 - area.bottom).toDouble()));
        return;
      }
      final anchor = _corners(area)[(corner + 2) % 4];
      final right = corner == 1 || corner == 2;
      final down = corner >= 2;
      final moved = _corners(area)[corner] + d;
      final roomX = right ? 1 - anchor.dx : anchor.dx;
      final roomY = down ? 1 - anchor.dy : anchor.dy;
      var w = (right ? moved.dx - anchor.dx : anchor.dx - moved.dx)
          .clamp(0.05, math.max(0.05, roomX))
          .toDouble();
      var h = (down ? moved.dy - anchor.dy : anchor.dy - moved.dy)
          .clamp(0.05, math.max(0.05, roomY))
          .toDouble();
      final k = shape;
      if (k != null) {
        w = math.min(w, roomY * k);
        h = w / k;
      }
      area = Rect.fromPoints(
          anchor, anchor + Offset(right ? w : -w, down ? h : -h));
    });
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.image;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Crop')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, area),
              child: Text(tr('Done'))),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: AspectRatio(
            aspectRatio: image.width / image.height,
            child: LayoutBuilder(builder: (context, limits) {
              final size = limits.biggest;
              Offset screen(Offset f) =>
                  Offset(f.dx * size.width, f.dy * size.height);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanDown: (e) {
                  final c = _corners(area);
                  corner = -1;
                  var best = 40.0;
                  for (var i = 0; i < 4; i++) {
                    final far = (screen(c[i]) - e.localPosition).distance;
                    if (far < best) {
                      best = far;
                      corner = i;
                    }
                  }
                },
                onPanUpdate: (e) => drag(Offset(
                    e.delta.dx / size.width, e.delta.dy / size.height)),
                child: CustomPaint(
                    size: size, painter: _CropPainter(image, area)),
              );
            }),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            for (final (name, value) in const [
              ('Free', null),
              ('1:1', 1.0),
              ('16:9', 16 / 9),
              ('4:5', 4 / 5),
              ('9:16', 9 / 16),
            ])
              ChoiceChip(
                  label: Text(name),
                  selected: ratio == value,
                  onSelected: (_) => choose(value)),
          ],
        ),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter(this.image, this.area);
  final ui.Image image;
  final Rect area;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        all,
        Paint());
    final keep = Rect.fromLTRB(area.left * size.width, area.top * size.height,
        area.right * size.width, area.bottom * size.height);
    canvas.drawPath(
        Path.combine(PathOperation.difference, Path()..addRect(all),
            Path()..addRect(keep)),
        Paint()..color = Colors.black54);
    canvas.drawRect(
        keep,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = _orange);
    for (final p in _corners(keep)) {
      canvas.drawCircle(p, 10, Paint()..color = _orange);
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) => old.area != area;
}

/// Grey and white squares.
class _Checker extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const cell = 6.5;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final grey = Paint()..color = const Color(0xFF9E9E9E);
    for (var x = 0; x * cell < size.width; x++) {
      for (var y = x % 2; y * cell < size.height; y += 2) {
        canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell, cell), grey);
      }
    }
  }

  @override
  bool shouldRepaint(_Checker old) => false;
}

/// Small tool buttons over the page. Dragging one redraws only this layer.
class _FloatingTools extends StatefulWidget {
  const _FloatingTools(this.tools, this.panel, this.accent, this.remove);
  final List<(String, IconData, String, VoidCallback, bool)> tools;
  final Color panel, accent;
  final void Function(String) remove;

  @override
  State<_FloatingTools> createState() => _FloatingToolsState();
}

class _FloatingToolsState extends State<_FloatingTools> {
  String? dragged; // name of the button under the finger
  var place = Offset.zero; // its place, 0..1 of the free room

  Offset saved(String name) {
    final parts = look.floats
        .firstWhere((f) => f.split('|').first == name, orElse: () => '')
        .split('|');
    if (parts.length != 3) return const Offset(1, 0.05);
    return Offset((double.tryParse(parts[1]) ?? 1).clamp(0.0, 1.0),
        (double.tryParse(parts[2]) ?? 0).clamp(0.0, 1.0));
  }

  void drop() {
    final name = dragged;
    if (name == null) return;
    final next = [
      for (final f in look.floats)
        f.split('|').first == name
            ? '$name|${place.dx.toStringAsFixed(3)}|${place.dy.toStringAsFixed(3)}'
            : f
    ];
    changeLook(() => look.floats = next);
    setState(() => dragged = null);
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, limits) {
        const side = 56.0;
        final wide = math.max(1.0, limits.maxWidth - side - 12);
        final tall = math.max(1.0, limits.maxHeight - side - 12);
        return Stack(children: [
          for (final (name, icon, label, run, on) in widget.tools)
            Positioned(
              key: ValueKey(name),
              left: 6 + (dragged == name ? place : saved(name)).dx * wide,
              top: 6 + (dragged == name ? place : saved(name)).dy * tall,
              width: side,
              height: side,
              child: GestureDetector(
                onTap: run,
                onLongPress: () => widget.remove(name),
                onPanStart: (_) => setState(() {
                  place = saved(name);
                  dragged = name;
                }),
                onPanUpdate: (d) => setState(() => place = Offset(
                    (place.dx + d.delta.dx / wide).clamp(0.0, 1.0),
                    (place.dy + d.delta.dy / tall).clamp(0.0, 1.0))),
                onPanEnd: (_) => drop(),
                onPanCancel: drop,
                child: Container(
                  decoration: BoxDecoration(
                      color: on ? widget.accent : widget.panel,
                      border: Border.all(color: widget.accent),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: const [
                        BoxShadow(color: Colors.black45, blurRadius: 8)
                      ]),
                  padding: const EdgeInsets.all(4),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon,
                            size: 22,
                            color: on ? Colors.black : widget.accent),
                        SizedBox(
                          height: 16,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(tr(label),
                                style: TextStyle(
                                    fontSize: 10,
                                    color: on ? Colors.black : Colors.white)),
                          ),
                        ),
                      ]),
                ),
              ),
            ),
        ]);
      });
}

/// The small picture on a stroke button: [group] is Width, Line, Corner, Cap
/// or Side, and [kind] is the choice inside it.
class _StrokeIcon extends CustomPainter {
  const _StrokeIcon(this.group, this.kind);
  final int group, kind;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    final solid = Paint()..color = Colors.white;
    void seg(double a, double b, [double y = 10]) =>
        canvas.drawLine(Offset(a, y), Offset(b, y), line);
    switch (group) {
      case 0: // width along the line
        final p = Path();
        if (kind == 0) {
          seg(3, 25);
        } else if (kind == 1) {
          p
            ..moveTo(2, 10)
            ..quadraticBezierTo(14, 3, 26, 10)
            ..quadraticBezierTo(14, 17, 2, 10);
        } else if (kind == 2) {
          p.addPolygon(
              const [Offset(2, 10), Offset(26, 5), Offset(26, 15)], true);
        } else if (kind == 3) {
          p.addPolygon(
              const [Offset(26, 10), Offset(2, 5), Offset(2, 15)], true);
        } else if (kind == 4) {
          p
            ..moveTo(2, 8)
            ..quadraticBezierTo(14, 0, 26, 8)
            ..lineTo(26, 12)
            ..quadraticBezierTo(14, 20, 2, 12)
            ..close();
        } else {
          seg(3, 25, 6);
          seg(3, 25, 14);
          canvas.drawCircle(const Offset(9, 6), 3, solid);
          canvas.drawCircle(const Offset(19, 14), 3, solid);
        }
        canvas.drawPath(p, solid);
      case 1: // dashes: length, gap, length, gap...
        final parts = const [
          [22.0, 0.0],
          [5.0, 3.0],
          [10.0, 4.0],
          [2.5, 3.0],
          [7.0, 3.0, 2.0, 3.0]
        ][kind];
        var x = 3.0;
        for (var i = 0; x < 25; i += 2) {
          final long = parts[i % parts.length];
          seg(x, math.min(25, x + long));
          x += long + parts[(i + 1) % parts.length];
        }
      case 2: // corner
        final p = Path()..moveTo(6, 18);
        if (kind == 0) {
          p
            ..lineTo(6, 10)
            ..quadraticBezierTo(6, 3, 13, 3);
        } else if (kind == 1) {
          p.lineTo(6, 3);
        } else {
          p
            ..lineTo(6, 9)
            ..lineTo(12, 3);
        }
        canvas.drawPath(p..lineTo(24, 3), line);
      case 3: // cap: the thin marks show where the line really ends
        canvas.drawLine(
            const Offset(7, 10),
            const Offset(21, 10),
            line
              ..strokeWidth = 8
              ..strokeCap = const [
                StrokeCap.round,
                StrokeCap.butt,
                StrokeCap.square
              ][kind]);
        final mark = Paint()
          ..color = Colors.orange
          ..strokeWidth = 1;
        for (final x in const [7.0, 21.0]) {
          canvas.drawLine(Offset(x, 3), Offset(x, 17), mark);
        }
      default: // side: thin = the shape's edge, thick = the border
        const edge = Rect.fromLTWH(7, 3, 14, 14);
        canvas.drawRect(
            edge.inflate(const [0.0, -2.0, 2.0][kind]), line..strokeWidth = 2);
        canvas.drawRect(
            edge,
            Paint()
              ..color = Colors.orange
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1);
    }
  }

  @override
  bool shouldRepaint(_StrokeIcon old) =>
      old.group != group || old.kind != kind;
}
