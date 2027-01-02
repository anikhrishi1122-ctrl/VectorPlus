// EXPORT FILE V31
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:gal/gal.dart';
import 'package:image/image.dart' as img;
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:share_plus/share_plus.dart';
import 'editor.dart';
import 'blur.dart';
import 'brand.dart' show askName;
import 'combo.dart';
import 'files.dart';
import 'store.dart';
import 'paint.dart';
import 'pdf.dart';
import 'outline.dart';
import 'lang.dart';
import 'look.dart';

/// Notes what happens during an export, so that a problem can be reported.
/// The note is saved before the work starts: if the app is closed in the
/// middle, it is still there the next time.
class ExportWatch {
  static const key = 'export_log';
  static const slow = 4; // seconds without answering the screen
  static String _info = '';
  static Timer? _timer;
  static final _clock = Stopwatch();
  static int _last = 0, _longest = 0;
  static bool _keep = false; // there is something to report

  static Future<void> _save(String result) async {
    final prefs = await Store.getInstance();
    await prefs.setString(key, '$_info\nRESULT: $result');
  }

  static void _tick() {
    final now = _clock.elapsedMilliseconds;
    _longest = math.max(_longest, now - _last);
    _last = now;
  }

  static Future<void> start(String info) async {
    _timer?.cancel();
    _info = info;
    _keep = false;
    await _save('not finished: the app was closed while exporting');
    _clock
      ..reset()
      ..start();
    _last = _longest = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _tick());
  }

  /// The file is ready; what follows is only sharing or saving it.
  static Future<void> made() async {
    if (_timer == null) return;
    _tick();
    _timer!.cancel();
    _timer = null;
    final total = _clock.elapsedMilliseconds / 1000;
    final stuck = _longest / 1000;
    if (stuck >= slow) {
      _keep = true;
      await _save('slow: file made in ${total.toStringAsFixed(1)} s, '
          'screen stuck for ${stuck.toStringAsFixed(1)} s');
    } else {
      await (await Store.getInstance()).remove(key);
    }
  }

  static Future<void> failed(Object error, StackTrace stack) async {
    _timer?.cancel();
    _timer = null;
    _keep = true;
    final text = 'failed\n$error\n$stack';
    await _save(text.length > 2500 ? text.substring(0, 2500) : text);
  }

  /// The export is over. Nothing is kept when all went well.
  static Future<void> end() async {
    _timer?.cancel();
    _timer = null;
    if (!_keep) await (await Store.getInstance()).remove(key);
  }
}

/// What the design is made of: numbers only, no names, text or photos.
String describeExport(Doc d, String kind, String options) {
  final types = <String, int>{};
  var points = 0, joined = 0, photos = 0, effects = 0;
  void count(List<Shape> list, bool inJoined) {
    for (final s in list) {
      types[s.type] = (types[s.type] ?? 0) + 1;
      points += s.points.length;
      if (inJoined) joined += s.points.length;
      if (s.picture != null) photos++;
      if (s.hasShadow || s.frosted) effects++;
      count(s.kids, inJoined || s.type == 'combo' || s.type == 'clip');
    }
  }

  count(d.shapes, false);
  return 'VectorPlus 56, export report\n'
      'file: $kind ($options)\n'
      'page: ${d.w.toInt()} x ${d.h.toInt()}\n'
      'shapes: $types\n'
      'points: $points (inside combined or clipped: $joined)\n'
      'photos: $photos, shadow/blur/glass: $effects';
}

/// Shows a saved export report, if there is one, with a way to copy it.
Future<void> showExportReport(BuildContext context) async {
  final prefs = await Store.getInstance();
  final report = prefs.getString(ExportWatch.key);
  if (report == null || !context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: Text(both('Export problem report', 'Export সমস্যার রিপোর্ট')),
      content: SingleChildScrollView(
          child: Text(report, style: const TextStyle(fontSize: 12))),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(both('Close', 'বন্ধ'))),
        TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: report));
              if (c.mounted) Navigator.pop(c);
            },
            child: Text(both('Copy', 'কপি'))),
      ],
    ),
  );
  await prefs.remove(ExportWatch.key);
}

Future<void> _share(Uint8List bytes, String name, String mime) async {
  await ExportWatch.made();
  await SharePlus.instance.share(ShareParams(
    files: [XFile.fromData(bytes, mimeType: mime)],
    fileNameOverrides: [name],
  ));
}

/// [save]: into the app's own folder (or, if the phone does not allow that,
/// the "Save to" window); otherwise the share sheet.
Future<String> _deliver(
    Uint8List bytes, String name, String mime, bool save) async {
  await ExportWatch.made();
  if (!save) {
    await _share(bytes, name, mime);
    return '';
  }
  final kept = await keepFile(bytes, name);
  if (kept != null) return '${both('Saved', 'সেভ হয়েছে')}: $kept';
  final path = await FlutterFileDialog.saveFile(
      params: SaveFileDialogParams(data: bytes, fileName: name));
  return path == null ? '' : both('File saved', 'ফাইল সেভ হয়েছে');
}

Future<ui.Image> _render(Doc d, double scale, bool transparent) {
  // very large pictures can crash a phone, so stop at 8192 px
  final k = math.min(scale, 8192 / math.max(d.w, d.h));
  final recorder = ui.PictureRecorder();
  ArtPainter(d.shapes, -1, background: !transparent)
      .paint(ui.Canvas(recorder)..scale(k), ui.Size(d.w, d.h));
  return recorder
      .endRecording()
      .toImage(math.max(1, (d.w * k).round()), math.max(1, (d.h * k).round()));
}

Future<Uint8List> _png(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Uint8List _encodeJpg((ByteData, int, int, int) job) =>
    img.encodeJpg(
        img.Image.fromBytes(
            width: job.$2,
            height: job.$3,
            bytes: job.$1.buffer,
            numChannels: 4),
        quality: job.$4);

Future<Uint8List> _jpg(ui.Image image, [int quality = 92]) async {
  final data = await image.toByteData();
  return compute(_encodeJpg, (data!, image.width, image.height, quality));
}

Future<void> exportPng(Doc d,
    {bool transparent = false, double scale = 1}) async {
  final bytes = await _png(await _render(d, scale, transparent));
  await _share(bytes, await exportName(d.id, 'png'), 'image/png');
}

Future<void> exportJpg(Doc d, {double scale = 1, int quality = 92}) async {
  final bytes = await _jpg(await _render(d, scale, false), quality);
  await _share(bytes, await exportName(d.id, 'jpg'), 'image/jpeg');
}

/// A one page PDF. [vector]: real curves (RGB or CMYK); otherwise the whole
/// design as one sharp JPG, as before.
Future<String> exportPdf(Doc d,
    {bool vector = true,
    bool cmyk = false,
    bool marks = false,
    bool save = false,
    double times = 1,
    List<Doc>? pages}) async {
  if (vector) {
    return _deliver(
        await vectorPdf(d,
            cmyk: cmyk, marks: marks, times: times, pages: pages),
        await exportName(d.id, 'pdf'), 'application/pdf', save);
  }
  final image = await _render(d, 2, false);
  final jpg = await _jpg(image);
  final w = d.w * 72 / 300, h = d.h * 72 / 300;
  final out = <int>[...'%PDF-1.4\n'.codeUnits];
  final starts = <int>[];
  void object(String head, [List<int>? stream]) {
    starts.add(out.length);
    out.addAll('${starts.length} 0 obj\n$head\n'.codeUnits);
    if (stream != null) {
      out.addAll('stream\n'.codeUnits);
      out.addAll(stream);
      out.addAll('\nendstream\n'.codeUnits);
    }
    out.addAll('endobj\n'.codeUnits);
  }

  object('<< /Type /Catalog /Pages 2 0 R >>');
  object('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  // the link boxes are objects 6 and up
  final links = linkNotes(d, 72 / 300, 0);
  final refs = [for (var i = 0; i < links.length; i++) '${6 + i} 0 R'];
  object('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $w $h] '
      '${links.isEmpty ? '' : '/Annots [${refs.join(' ')}] '}'
      '/Resources << /XObject << /P 4 0 R >> >> /Contents 5 0 R >>');
  object(
      '<< /Type /XObject /Subtype /Image /Width ${image.width} '
      '/Height ${image.height} /ColorSpace /DeviceRGB /BitsPerComponent 8 '
      '/Filter /DCTDecode /Length ${jpg.length} >>',
      jpg);
  final draw = 'q $w 0 0 $h 0 0 cm /P Do Q'.codeUnits;
  object('<< /Length ${draw.length} >>', draw);
  for (final note in links) {
    object(note);
  }
  final table = out.length;
  out.addAll('xref\n0 ${starts.length + 1}\n0000000000 65535 f \n'.codeUnits);
  for (final at in starts) {
    out.addAll('${'$at'.padLeft(10, '0')} 00000 n \n'.codeUnits);
  }
  out.addAll('trailer\n<< /Size ${starts.length + 1} /Root 1 0 R >>\n'
          'startxref\n$table\n%%EOF'
      .codeUnits);
  return _deliver(Uint8List.fromList(out), await exportName(d.id, 'pdf'),
      'application/pdf', save);
}

Future<String> saveToGallery(Doc d,
    {double scale = 1,
    bool transparent = false,
    bool jpg = false,
    int quality = 92}) async {
  try {
    if (!await Gal.hasAccess()) await Gal.requestAccess();
    final image = await _render(d, scale, transparent && !jpg);
    final bytes = jpg ? await _jpg(image, quality) : await _png(image);
    final name = await exportName(d.id, jpg ? 'jpg' : 'png');
    await ExportWatch.made();
    await Gal.putImageBytes(bytes,
        name: name.substring(0, name.lastIndexOf('.')));
    await keepFile(bytes, name); // a copy in the app's own folder
    return 'Saved to Gallery';
  } catch (error, stack) {
    await ExportWatch.failed(error, stack);
    return 'Could not save. Use Share instead.';
  }
}

/// Only the chosen shapes, on a page just big enough for them
/// (with room for borders, outlines, glow and shadow).
Doc onlyShapes(Doc d, List<Shape> chosen) {
  final r = chosen
      .map((s) => s.visual.inflate(
          s.width * 2 +
          s.outline +
          s.fx.spread +
          s.shadow +
          s.blur * 2 +
          blurReach(s) +
          (s.deco.warp == 0 ? 0 : s.visual.longestSide * 0.7)))
      .reduce((a, b) => a.expandToInclude(b));
  return Doc(
      d.id,
      math.max(1.0, r.width.ceilToDouble()),
      math.max(1.0, r.height.ceilToDouble()),
      0,
      [for (final s in chosen) s.shift(-r.topLeft)],
      clear: d.clear);
}

/// Four PNG files at once: as it is, see-through, all white and all black.
Future<void> exportVersions(Doc d, double scale) async {
  final k = math.min(scale, 8192 / math.max(d.w, d.h));
  final alone = [
    for (final s in d.shapes)
      if (s.name != 'Background') s
  ];
  Future<Uint8List> make(List<Shape> shapes, bool page, Color? one) async {
    final record = ui.PictureRecorder();
    final canvas = ui.Canvas(record)..scale(k);
    if (one != null) {
      canvas.saveLayer(
          null, Paint()..colorFilter = ColorFilter.mode(one, BlendMode.srcIn));
    }
    ArtPainter(shapes, -1, background: page)
        .paint(canvas, ui.Size(d.w, d.h));
    if (one != null) canvas.restore();
    return _png(await record.endRecording().toImage(
        math.max(1, (d.w * k).round()), math.max(1, (d.h * k).round())));
  }

  final files = [
    await make(d.shapes, !d.clear, null),
    await make(alone, false, null),
    await make(alone, false, const Color(0xFFFFFFFF)),
    await make(alone, false, const Color(0xFF000000)),
  ];
  final names = [
    for (final n in const ['colour', 'transparent', 'white', 'black'])
      await exportName(d.id, 'png', extra: n)
  ];
  await ExportWatch.made();
  await SharePlus.instance.share(ShareParams(
    files: [for (final f in files) XFile.fromData(f, mimeType: 'image/png')],
    fileNameOverrides: names,
  ));
}

/// The export panel: kind of file, size and what to include.
/// An Illustrator file. Like Illustrator's own "PDF compatible" files it holds
/// the drawing as PDF, so the curves stay editable there.
Future<String> exportAi(Doc d,
        {bool cmyk = false, bool editable = false, bool save = false}) async =>
    _deliver(await vectorPdf(d, cmyk: cmyk, editable: editable),
        await exportName(d.id, 'ai'), 'application/illustrator', save);

Future<String> exportEps(Doc d,
        {bool cmyk = false, bool background = true, bool save = false}) async =>
    _deliver(await vectorEps(d, cmyk: cmyk, background: background),
        await exportName(d.id, 'eps'), 'application/postscript', save);

class ExportPanel extends StatefulWidget {
  const ExportPanel(this.doc, this.chosen, this.done,
      {this.start = 'PNG', super.key});
  final String start; // the kind of file chosen when the panel opens
  final Doc doc;
  final List<Shape> chosen;
  final void Function(String note) done;

  @override
  State<ExportPanel> createState() => _ExportPanelState();
}

class _ExportPanelState extends State<ExportPanel> {
  late String kind = widget.start;
  double times = 1;
  String width = ''; // own width in pixels
  double quality = 92;
  int fresh = 0; // empties the width box when 1x, 2x, 4x is tapped
  late bool clear = widget.doc.clear;
  bool only = false, busy = false;
  bool vector = true, cmyk = false; // for PDF
  bool editable = false; // for AI: texts stay texts
  bool allPages = false, tenTimes = false;

  String fileName = ''; // the name the files will get, without the ending

  @override
  void initState() {
    super.initState();
    showName();
  }

  Future<void> showName() async {
    final name = await exportName(widget.doc.id, 'x');
    if (mounted) {
      setState(() => fileName = name.substring(0, name.length - 2));
    }
  }

  /// The new name is also the design's name in My Document. An empty name
  /// brings back the date and time.
  Future<void> rename() async {
    final name = await askName(context, both('File name', 'ফাইলের নাম'),
        await designName(widget.doc.id));
    if (name == null) return;
    final prefs = await Store.getInstance();
    name.isEmpty
        ? await prefs.remove('name_${widget.doc.id}')
        : await prefs.setString('name_${widget.doc.id}', name);
    await showName();
  }

  /// All kinds of file side by side in one row.
  Widget kinds() => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [
          for (final name in const ['PNG', 'JPG', 'PDF', 'SVG', 'EPS', 'AI'])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: ChoiceChip(
                  showCheckmark: false,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  labelPadding: EdgeInsets.zero,
                  label: SizedBox(
                    width: double.infinity,
                    child: Text(name,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        softWrap: false),
                  ),
                  selected: kind == name,
                  onSelected: (_) => setState(() => kind = name),
                ),
              ),
            ),
        ]),
      );

  /// Every page of this design in order; the open page as it is now.
  Future<List<Doc>> pagesOfDesign() async {
    final root = whole.id.split('_p').first;
    final mine = RegExp('^${RegExp.escape(root)}(_p\\d+)?\$');
    int number(Doc x) => x.id == root ? 1 : int.parse(x.id.split('_p').last);
    final found = [
      for (final x in await loadDocs())
        if (mine.hasMatch(x.id) && x.id != whole.id)
          Doc(x.id, x.w, x.h, x.time, [
            for (final s in x.shapes)
              if (s.name != 'Reference') s
          ], clear: x.clear),
      whole
    ];
    for (final page in found) {
      await openPhotos(page.shapes);
    }
    return found..sort((a, b) => number(a).compareTo(number(b)));
  }

  /// The photo used for tracing is a guide, never part of the design.
  late final List<Shape> chosen = [
    for (final s in widget.chosen)
      if (s.name != 'Reference') s
  ];
  late final Doc whole = Doc(widget.doc.id, widget.doc.w, widget.doc.h,
      widget.doc.time, [
    for (final s in widget.doc.shapes)
      if (s.name != 'Reference') s
  ], clear: widget.doc.clear);

  Doc get doc => only ? onlyShapes(whole, chosen) : whole;

  double scaleFor(Doc d) {
    final own = int.tryParse(width);
    final k = own == null || own < 1 ? times : own / d.w;
    return math.min(k, 8192 / math.max(d.w, d.h));
  }

  Future<void> run(bool gallery) async {
    setState(() => busy = true);
    var note = '';
    try {
      final d = doc;
      final k = scaleFor(d);
      final see = clear && kind != 'JPG';
      await ExportWatch.start(describeExport(
          d,
          kind,
          'scale ${k.toStringAsFixed(2)}, save $gallery, see-through $see, '
              'cmyk $cmyk, vector $vector, all pages $allPages'));
      if (gallery && (kind == 'PNG' || kind == 'JPG')) {
        note = await saveToGallery(d,
            scale: k,
            transparent: see,
            jpg: kind == 'JPG',
            quality: quality.round());
      } else if (kind == 'PNG') {
        await exportPng(d, scale: k, transparent: see);
      } else if (kind == 'JPG') {
        await exportJpg(d, scale: k, quality: quality.round());
      } else if (kind == 'SVG') {
        note = await exportSvg(d, background: !see, save: gallery);
      } else if (kind == 'AI') {
        note = await exportAi(d,
            cmyk: cmyk, editable: editable, save: gallery);
      } else if (kind == 'EPS') {
        note = await exportEps(d,
            cmyk: cmyk, background: !see, save: gallery);
      } else {
        note = await exportPdf(d,
            vector: vector,
            cmyk: cmyk,
            marks: look.marks,
            save: gallery,
            times: tenTimes ? 10 : 1,
            pages: vector && allPages ? await pagesOfDesign() : null);
      }
    } catch (error, stack) {
      await ExportWatch.failed(error, stack);
      note = 'Export failed. Try a smaller size.';
    }
    await ExportWatch.end();
    if (mounted) await showExportReport(context);
    if (!mounted) return;
    setState(() => busy = false);
    if (note != '') widget.done(tr(note));
  }

  Future<void> versions() async {
    setState(() => busy = true);
    var note = '';
    try {
      final d = doc;
      await ExportWatch.start(describeExport(d, '4 PNG', 'versions'));
      await exportVersions(d, scaleFor(d));
    } catch (error, stack) {
      await ExportWatch.failed(error, stack);
      note = 'Export failed. Try a smaller size.';
    }
    await ExportWatch.end();
    if (mounted) await showExportReport(context);
    if (!mounted) return;
    setState(() => busy = false);
    if (note != '') widget.done(tr(note));
  }

  Widget chips(List<(String, bool, VoidCallback)> items) => Wrap(
        spacing: 8,
        children: [
          for (final (label, on, tap) in items)
            ChoiceChip(
                label: Text(label),
                selected: on,
                onSelected: (_) => setState(tap)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final d = doc;
    final k = scaleFor(d);
    final picture = kind == 'PNG' || kind == 'JPG';
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        kinds(),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(both('File name', 'ফাইলের নাম')),
          trailing: IconButton(
            icon: const Icon(Icons.drive_file_rename_outline),
            tooltip: tr('Rename'),
            onPressed: busy ? null : rename,
          ),
          onTap: busy ? null : rename,
        ),
        OutlinedButton.icon(
          onPressed: busy ? null : versions,
          icon: const Icon(Icons.collections_outlined),
          label: Text(tr('All versions (4 PNG)')),
        ),
        if (picture) ...[
          const SizedBox(height: 8),
          chips([
            for (final n in const [1.0, 2.0, 4.0])
              ('${n.toInt()}x', width == '' && times == n, () {
                times = n;
                width = '';
                fresh++;
              }),
          ]),
          TextFormField(
            key: ValueKey(fresh),
            initialValue: width,
            keyboardType: TextInputType.number,
            decoration:
                InputDecoration(labelText: tr('Own width (px), optional')),
            onChanged: (v) => setState(() => width = v),
          ),
          const SizedBox(height: 8),
          Text('${tr('Picture size')}: ${(d.w * k).round()} × '
              '${(d.h * k).round()} px'),
        ],
        if (kind == 'JPG')
          Row(children: [
            Text('${tr('Quality')} ${quality.round()}'),
            Expanded(
                child: Slider(
                    min: 40,
                    max: 100,
                    value: quality,
                    onChanged: (v) => setState(() => quality = v))),
          ]),
        if (kind == 'PNG' || kind == 'SVG' || kind == 'EPS')
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('No background')),
              value: clear,
              onChanged: (v) => setState(() => clear = v)),
        if (kind == 'AI' || kind == 'EPS')
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(both('CMYK colour (for printing)',
                  'CMYK রং (ছাপার জন্য)')),
              value: cmyk,
              onChanged: (v) => setState(() => cmyk = v)),
        if (kind == 'AI')
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(both('Editable text (English)',
                  'এডিটেবল টেক্সট (ইংরেজি)')),
              value: editable,
              onChanged: (v) => setState(() => editable = v)),
        if (kind == 'PDF') ...[
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(both('Vector (sharp at any size)',
                  'ভেক্টর (যেকোনো মাপে ঝকঝকে)')),
              value: vector,
              onChanged: (v) => setState(() => vector = v)),
          if (vector)
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(both('All pages in one PDF', 'সব পেজ এক PDF-এ')),
                value: allPages,
                onChanged: (v) => setState(() => allPages = v)),
          if (vector)
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(both('10× size (for 1:10 banner)',
                    '১০ গুণ মাপ (1:10 ব্যানারের জন্য)')),
                value: tenTimes,
                onChanged: (v) => setState(() => tenTimes = v)),
          if (vector)
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(both('CMYK colour (for printing)',
                    'CMYK রং (ছাপার জন্য)')),
                value: cmyk,
                onChanged: (v) => setState(() => cmyk = v)),
          if (vector)
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(both('3 mm bleed and crop marks',
                    '৩ মিমি bleed ও কাটার দাগ (crop mark)')),
                value: look.marks,
                onChanged: (v) => setState(() {
                      changeLook(() => look.marks = v);
                    })),
        ],
        if (chosen.isNotEmpty)
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(tr('Only selected')),
              value: only,
              onChanged: (v) => setState(() => only = v)),
        const SizedBox(height: 8),
        if (busy)
          const Center(child: CircularProgressIndicator())
        else
          Row(children: [
            Expanded(
                child: FilledButton.icon(
                    onPressed: () => run(false),
                    icon: const Icon(Icons.share),
                    label: Text(tr('Share')))),
            const SizedBox(width: 8),
            Expanded(
                child: OutlinedButton.icon(
                    onPressed: () => run(true),
                    icon: const Icon(Icons.download),
                    label: Text(picture
                        ? tr('Gallery')
                        : both('Save file', 'ফাইলে সেভ')))),
          ]),
      ],
    );
  }
}

String _hex(ui.Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

String _curves(Shape s) {
  final p = s.points;
  String at(int i) => '${p[i].dx} ${p[i].dy}';
  final d = StringBuffer();
  for (final (from, to) in s.parts) {
    final a = from * 3, b = to * 3;
    d.write('M ${at(a)}');
    for (var i = a + 3; i < b; i += 3) {
      d.write(' C ${at(i - 1)} ${at(i + 1)} ${at(i)}');
    }
    if (s.closed) d.write(' C ${at(b - 1)} ${at(a + 1)} ${at(a)} Z ');
  }
  return d.toString();
}

/// The edge of a combined shape, written as many short lines.
/// A box whose four corners may each have their own radius.
String _boxPath(Shape s, Rect r) {
  final b = s.rounded(r).scaleRadii();
  String arc(double radius, double x, double y) =>
      'A $radius $radius 0 0 1 $x $y ';
  return 'M ${b.left + b.tlRadiusX} ${b.top} '
      'H ${b.right - b.trRadiusX} '
      '${arc(b.trRadiusX, b.right, b.top + b.trRadiusY)}'
      'V ${b.bottom - b.brRadiusY} '
      '${arc(b.brRadiusX, b.right - b.brRadiusX, b.bottom)}'
      'H ${b.left + b.blRadiusX} '
      '${arc(b.blRadiusX, b.left, b.bottom - b.blRadiusY)}'
      'V ${b.top + b.tlRadiusY} '
      '${arc(b.tlRadiusX, b.left + b.tlRadiusX, b.top)}Z';
}

/// A combined shape with its real curves.
String _comboPath(Shape s) {
  final d = StringBuffer();
  String at(Offset p) =>
      '${p.dx.toStringAsFixed(3)} ${p.dy.toStringAsFixed(3)}';
  for (final ring in comboCurves(s)) {
    if (ring.isEmpty) continue;
    d.write('M ${at(ring.first[0])} ');
    for (final c in ring) {
      d.write('C ${at(c[1])} ${at(c[2])} ${at(c[3])} ');
    }
    d.write('Z ');
  }
  return d.toString();
}

String _outline(ui.Path path) {
  final d = StringBuffer();
  for (final part in path.computeMetrics()) {
    final steps = math.max(8, (part.length / 2).ceil());
    for (var i = 0; i < steps; i++) {
      final p = part.getTangentForOffset(part.length * i / steps)!.position;
      d.write('${i == 0 ? 'M' : 'L'} ${p.dx.toStringAsFixed(2)} '
          '${p.dy.toStringAsFixed(2)} ');
    }
    d.write('Z ');
  }
  return d.toString();
}

const fontFiles = {
  'HindSiliguri': ['HindSiliguri-Regular.ttf', 'HindSiliguri-Bold.ttf'],
  'NotoSansBengali': ['NotoSansBengali-Regular.ttf'],
  'Galada': ['Galada-Regular.ttf'],
  'TiroBangla': ['TiroBangla-Regular.ttf', 'TiroBangla-Italic.ttf'],
  'Mina': ['Mina-Regular.ttf', 'Mina-Bold.ttf'],
  'Anton': ['Anton-Regular.ttf'],
  'BebasNeue': ['BebasNeue-Regular.ttf'],
  'Montserrat': ['Montserrat-Regular.ttf'],
  'Oswald': ['Oswald-Regular.ttf'],
  'Poppins': ['Poppins-Regular.ttf', 'Poppins-Bold.ttf'],
  'ArchivoBlack': ['ArchivoBlack-Regular.ttf'],
  'Bangers': ['Bangers-Regular.ttf'],
  'LuckiestGuy': ['LuckiestGuy-Regular.ttf'],
  'Pacifico': ['Pacifico-Regular.ttf'],
  'BalooDa2': ['BalooDa2-Regular.ttf'],
  'Atma': ['Atma-Regular.ttf'],
  'NotoSerifBengali': ['NotoSerifBengali-Regular.ttf'],
  'AnekBangla': ['AnekBangla-Regular.ttf'],
  'Alkatra': ['Alkatra-Regular.ttf'],
  'PlayfairDisplay': ['PlayfairDisplay-Regular.ttf'],
  'Lobster': ['Lobster-Regular.ttf'],
  'DancingScript': ['DancingScript-Regular.ttf'],
  'GreatVibes': ['GreatVibes-Regular.ttf'],
  'Cinzel': ['Cinzel-Regular.ttf'],
  'Raleway': ['Raleway-Regular.ttf'],
  'AbrilFatface': ['AbrilFatface-Regular.ttf'],
  'PermanentMarker': ['PermanentMarker-Regular.ttf'],
  'Nunito': ['Nunito-Regular.ttf'],
  'Rubik': ['Rubik-Regular.ttf'],
  'Quicksand': ['Quicksand-Regular.ttf'],
  'Comfortaa': ['Comfortaa-Regular.ttf'],
  'Fredoka': ['Fredoka-Regular.ttf'],
  'VarelaRound': ['VarelaRound-Regular.ttf'],
};

Iterable<Shape> _everyShape(List<Shape> list) sync* {
  for (final s in list) {
    yield s;
    yield* _everyShape(s.kids);
  }
}

/// Copies the used fonts into the SVG so it looks the same elsewhere.
Future<String> _fontStyles(Doc d) async {
  final used = {
    for (final s in _everyShape(d.shapes))
      if (s.type == 'text' && !s.hidden) s.font
  };
  final css = StringBuffer();
  void face(String family, String data, String weight, String style) =>
      css.write("@font-face{font-family:'$family';font-weight:$weight;"
          'font-style:$style;'
          'src:url(data:font/ttf;base64,$data);}');
  for (final family in used) {
    final mine = myFonts[family];
    if (mine != null) face(family, mine, 'normal', 'normal');
    for (final file in fontFiles[family] ?? const <String>[]) {
      final bytes = await rootBundle.load('fonts/$file');
      face(
          family,
          base64Encode(bytes.buffer
              .asUint8List(bytes.offsetInBytes, bytes.lengthInBytes)),
          file.contains('-Bold') ? 'bold' : 'normal',
          file.contains('-Italic') ? 'italic' : 'normal');
    }
  }
  return css.isEmpty ? '' : '<style>$css</style>';
}

/// One pane of frosted glass with the blurred page seen through it.
Future<(ui.Rect, String)> _bakeGlass(
    Doc d, List<Shape> behind, Shape s, bool page) async {
  final area = s.visual.inflate(
      s.width * 2 + s.outline + s.size * 0.3 + s.shadow * 2 + s.blur * 2);
  final k = math.min(2.0, 2048 / math.max(area.width, area.height));
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..scale(k)
    ..translate(-area.left, -area.top);
  ArtPainter(const [], -1, background: page).paintFrosted(
      canvas, ui.Size(d.w, d.h), behind, s.copy(blend: 0));
  final image = await recorder.endRecording().toImage(
      math.max(1, (area.width * k).ceil()),
      math.max(1, (area.height * k).ceil()));
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return (area, base64Encode(data!.buffer.asUint8List()));
}

/// Curved text, photo text, text with FX and filtered photos go into the SVG as pictures.
Future<(ui.Rect, String)> _bake(Shape s) async {
  final area =
      s.box.inflate(s.outline + s.fx.spread + s.width + s.size * 0.2 +
          blurReach(s) +
          (s.isLine ? math.max(s.width, 2) * 5 * s.headSize : 0) +
          (s.deco.warp == 0 ? 0 : s.box.longestSide * 0.7));
  final k = math.min(2.0, 2048 / math.max(area.width, area.height));
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)
    ..scale(k)
    ..translate(-area.left, -area.top);
  ArtPainter(const [], -1).drawShape(canvas, s.copy(angle: 0, opacity: 1));
  final image = await recorder.endRecording().toImage(
      math.max(1, (area.width * k).ceil()),
      math.max(1, (area.height * k).ceil()));
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return (area, base64Encode(data!.buffer.asUint8List()));
}

Future<String> exportSvg(Doc d,
    {bool background = true, bool save = false}) async {
  // letters become real curves, so no font is needed to open the file
  final shapes = <Shape>[];
  for (final s in d.shapes) {
    final made = s.type == 'text' && !s.hidden && textAsCurves(s)
        ? await outlineText(s, 0)
        : <Shape>[];
    shapes.addAll(made.isEmpty ? [s] : made);
  }
  d = Doc(d.id, d.w, d.h, d.time, shapes, clear: d.clear);
  final baked = <Shape, (ui.Rect, String)>{};
  for (final s in _everyShape(d.shapes)) {
    if (!s.hidden && s.needsBake) baked[s] = await _bake(s);
  }
  // frosted glass needs what lies behind it, so it goes in as a picture
  final glass = <Shape, (ui.Rect, String)>{};
  for (var i = 0; i < d.shapes.length; i++) {
    final s = d.shapes[i];
    if (!s.hidden && s.frosted) {
      glass[s] = await _bakeGlass(d, d.shapes.sublist(0, i), s, background);
    }
  }
  final out = StringBuffer()
    ..write('<svg xmlns="http://www.w3.org/2000/svg" '
        'xmlns:xlink="http://www.w3.org/1999/xlink" '
        'width="${d.w}" height="${d.h}" viewBox="0 0 ${d.w} ${d.h}">')
    ..write(await _fontStyles(d));
  if (background) {
    out.write('<rect width="${d.w}" height="${d.h}" fill="#ffffff"/>');
  }
  var gradient = 0;
  void write(Shape s) {
    if (s.hidden) return;
    final pane = glass[s];
    if (pane != null) {
      final (a, data) = pane;
      out.write('<image x="${a.left}" y="${a.top}" width="${a.width}" '
          'height="${a.height}" preserveAspectRatio="none" '
          'xlink:href="data:image/png;base64,$data"/>');
      return;
    }
    final r = s.box;
    if (s.blend != 0) {
      out.write('<g style="mix-blend-mode:${blendModes[s.blend].$2}">');
    }
    final width = s.isLine ? math.max(s.width, 2) : s.width;
    final border = width > 0
        ? 'stroke="${_hex(s.stroke)}" stroke-opacity="${s.stroke.a}" '
            'stroke-width="$width" '
            'stroke-linecap="${s.cap == 0 || s.dash >= 3 ? 'round' : (s.cap == 1 ? 'butt' : 'square')}" '
            'stroke-linejoin="${const ['round', 'miter', 'bevel'][s.join]}"'
            '${s.dash > 0 ? ' stroke-dasharray="${linePatterns[s.dash].map((v) => v * math.max(s.width, 2)).join(' ')}"' : ''}'
        : '';
    var fill = 'fill="${_hex(s.color)}" fill-opacity="${s.color.a}"';
    if (s.hasShadow) {
      final name = 's${gradient++}';
      out.write('<filter id="$name" filterUnits="userSpaceOnUse" '
          'x="${-d.w}" y="${-d.h}" width="${d.w * 3}" height="${d.h * 3}">'
          '<feDropShadow dx="${s.shadowOffset.dx}" dy="${s.shadowOffset.dy}" '
          'stdDeviation="${s.blur / 2}" flood-color="${_hex(s.shadowColor)}" flood-opacity="${s.shadowDark}"/></filter>'
          '<g filter="url(#$name)">');
    }
    out.write('<g opacity="${s.opacity}" '
        'transform="rotate(${s.angle * 180 / math.pi} '
        '${r.center.dx} ${r.center.dy})">');
    final second = s.color2;
    String ramp(Shape layer) {
      final name = 'g${gradient++}';
      final tag = layer.radial ? 'radialGradient' : 'linearGradient';
      final how = layer.radial
          ? 'cx="${layer.centre[0]}" cy="${layer.centre[1]}" '
              'r="${layer.centre[2]}"'
          : 'gradientTransform="rotate(${layer.turnColor} 0.5 0.5)"';
      out.write('<$tag id="$name" $how>');
      for (final (at, c) in layer.stopList) {
        out.write('<stop offset="$at" stop-color="${_hex(c)}" '
            'stop-opacity="${c.a}"/>');
      }
      out.write('</$tag>');
      return 'fill="url(#$name)"';
    }

    if (second != null && !s.isLine) {
      fill = ramp(s);
      // two layers: the bottom one as a plain path, the shape itself on top
      if (s.hasOver &&
          baked[s] == null &&
          !const ['text', 'image', 'clip'].contains(s.type)) {
        final d = s.type == 'combo'
            ? _comboPath(s)
            : s.type == 'rect'
                ? _boxPath(s, r)
                : s.type == 'pen'
                    ? _curves(s)
                    : _outline(s.path);
        out.write('<path d="$d" fill-rule="evenodd" $fill/>');
        for (final (i, u) in s.uppers.indexed) {
          // every layer but the top one is its own plain path
          if (i > 0) out.write('<path d="$d" fill-rule="evenodd" $fill/>');
          fill = ramp(u);
        }
      }
    }
    final paint = '${s.isLine ? 'fill="none"' : fill} $border';
    for (final head in baked[s] == null ? lineHeads(s) : const <ui.Path>[]) {
      out.write('<path d="${_outline(head)}" fill="${_hex(s.stroke)}" '
          'fill-opacity="${s.stroke.a}"/>');
    }
    final flat = baked[s];
    if (flat != null) {
      final (a, data) = flat;
      out.write('<image x="${a.left}" y="${a.top}" width="${a.width}" '
          'height="${a.height}" preserveAspectRatio="none" '
          'xlink:href="data:image/png;base64,$data"/>');
    } else if (s.type == 'clip') {
      final name = 'm${gradient++}';
      final m = s.mapping;
      out.write('<g transform="matrix(${m[0]} 0 0 ${m[5]} ${m[12]} ${m[13]})">'
          '<clipPath id="$name">'
          '<path d="${_outline(s.kids.last.worldPath)}" '
          'clip-rule="evenodd"/></clipPath>'
          '<g clip-path="url(#$name)">');
      s.kids.take(s.kids.length - 1).forEach(write);
      out.write('</g></g>');
      if (s.width > 0) {
        out.write('<path d="${_outline(s.path)}" fill="none" $border/>');
      }
    } else if (s.type == 'image') {
      final data = s.picture?.data;
      final image = s.picture?.image;
      if (data != null && image != null) {
        final iw = image.width, ih = image.height;
        final mime = data.startsWith('iVBOR') ? 'image/png' : 'image/jpeg';
        final sx = s.points[1].dx < s.points[0].dx ? -1 : 1;
        final sy = s.points[1].dy < s.points[0].dy ? -1 : 1;
        final clip = 'c${gradient++}';
        out.write('<clipPath id="$clip"><path d="${_boxPath(s, r)}"/>'
            '</clipPath><g clip-path="url(#$clip)">');
        out.write('<g transform="translate(${r.center.dx} ${r.center.dy}) '
            'scale($sx $sy) translate(${-r.center.dx} ${-r.center.dy})">'
            '<svg x="${r.left}" y="${r.top}" width="${r.width}" '
            'height="${r.height}" preserveAspectRatio="none" '
            'viewBox="${s.crop.left * iw} ${s.crop.top * ih} '
            '${s.crop.width * iw} ${s.crop.height * ih}">'
            '<image width="$iw" height="$ih" preserveAspectRatio="none" '
            'xlink:href="data:$mime;base64,$data"/></svg></g></g>');
      }
      if (s.width > 0) {
        out.write('<path d="${_boxPath(s, r)}" fill="none" $border/>');
      }
    } else if (s.type == 'text') {
      final base = s.textPainter
          .computeDistanceToActualBaseline(TextBaseline.alphabetic);
      // the lines as they are on the page, also where the box breaks them
      final painter = s.textPainter;
      final lines = <String>[];
      for (var at = 0; at < s.text.length;) {
        final line = painter.getLineBoundary(TextPosition(offset: at));
        final end = math.max(line.end, at);
        lines.add(s.text.substring(at, end).replaceAll('\n', ''));
        at = end < s.text.length && (s.text[end] == '\n' || end == at)
            ? end + 1
            : end;
      }
      final side = s.textAlign % 3;
      final deco = [
        if (s.underline) 'underline',
        if (s.strike) 'line-through'
      ].join(' ');
      final step = r.height / lines.length;
      for (var i = 0; i < lines.length; i++) {
        final safe =
            const HtmlEscape(HtmlEscapeMode.element).convert(lines[i]);
        final x = [r.left, r.center.dx, r.right][side];
        final edge = s.outline > 0
            ? 'stroke="${_hex(s.stroke)}" stroke-width="${s.outline * 2}" '
                'stroke-linejoin="round" paint-order="stroke"'
            : '';
        out.write('<text x="$x" y="${r.top + base + i * step}" '
            'text-anchor="${['start', 'middle', 'end'][side]}" '
            'letter-spacing="${s.spacing}" $edge '
            '${deco.isEmpty ? '' : 'text-decoration="$deco" '}'
            '${s.textAlign == 3 && i < lines.length - 1 && lines[i].trim().contains(' ') ? 'textLength="${r.width}" lengthAdjust="spacing" ' : ''}'
            'font-family="${s.font.isEmpty ? 'Roboto, sans-serif' : "'${s.font}'"}" '
            'font-style="${s.italic ? 'italic' : 'normal'}" '
            'font-weight="${s.bold ? 'bold' : 'normal'}" '
            'font-size="${s.size}" $fill>$safe</text>');
      }
    } else if (s.width > 0 &&
        (s.profile > 0 || (s.side != 0 && !s.isLine)) &&
        const ['rect', 'oval', 'poly', 'pen', 'line', 'pencil', 'combo']
            .contains(s.type)) {
      final d = s.type == 'combo' ? _comboPath(s) : _outline(s.path);
      if (!s.isLine) {
        out.write('<path d="$d" fill-rule="evenodd" $fill/>');
      }
      if (s.profile > 0) {
        for (final part in profileShapes(s)) {
          final points = part.map((p) => '${p.dx},${p.dy}').join(' ');
          out.write('<polygon points="$points" fill="${_hex(s.stroke)}" '
              'fill-opacity="${s.stroke.a}"/>');
        }
      } else {
        final name = 'b${gradient++}';
        final b = s.box.inflate(s.width * 4);
        final area = s.side == 1
            ? d
            : 'M${b.left} ${b.top}H${b.right}V${b.bottom}H${b.left}Z $d';
        out.write('<clipPath id="$name">'
            '<path d="$area" clip-rule="evenodd"/></clipPath>'
            '<g clip-path="url(#$name)"><path d="$d" fill="none" '
            '${border.replaceFirst('stroke-width="$width"', 'stroke-width="${s.width * 2}"')}/></g>');
      }
    } else if (s.type == 'rect') {
      out.write('<path d="${_boxPath(s, r)}" $paint/>');
    } else if (s.type == 'oval') {
      out.write('<ellipse cx="${r.center.dx}" cy="${r.center.dy}" '
          'rx="${r.width / 2}" ry="${r.height / 2}" $paint/>');
    } else if (s.type == 'poly' && s.isRound) {
      out.write('<path d="${_outline(s.path)}" $paint/>');
    } else if (s.type == 'pen') {
      out.write('<path d="${_curves(s)}" fill-rule="evenodd" $paint/>');
    } else if (s.type == 'combo') {
      out.write('<path d="${_comboPath(s)}" fill-rule="evenodd" $paint/>');
    } else {
      final tag = s.type == 'poly' ? 'polygon' : 'polyline';
      final points = s.points.map((p) => '${p.dx},${p.dy}').join(' ');
      out.write('<$tag points="$points" $paint/>');
    }
    out.write('</g>');
    if (s.hasShadow) out.write('</g>');
    if (s.blend != 0) out.write('</g>');
  }

  d.shapes.forEach(write);
  out.write('</svg>');
  return _deliver(utf8.encode(out.toString()), await exportName(d.id, 'svg'),
      'image/svg+xml', save);
}
