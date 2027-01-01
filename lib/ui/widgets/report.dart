/// A4 reports drawn with the system's own fonts (so every language prints) and saved as PDF pages.
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import 'kit.dart';

const reportPage = Size(794, 1123);
const reportMargin = 34.0;
const reportWidth = 794.0 - reportMargin * 2;

const reportInk = Color(0xFF0F172A);
const reportMuted = Color(0xFF64748B);
const reportLine = Color(0xFFE2E8F0);
const reportTrack = Color(0xFFEEF2F7);
const reportIncome = Color(0xFF2F9E44);
const reportExpense = Color(0xFFE03131);
const chartColors = [
  Color(0xFFFF6B6B),
  Color(0xFFFFA94D),
  Color(0xFFFFD43B),
  Color(0xFF69DB7C),
  Color(0xFF38D9A9),
  Color(0xFF4DABF7),
  Color(0xFF748FFC),
  Color(0xFF9775FA),
  Color(0xFFCC5DE8),
  Color(0xFFF06595),
  Color(0xFFA9E34B),
  Color(0xFF66D9E8),
];

/// Lays blocks out top to bottom, starting a new page when one does not fit.
class Report {
  final _pages = <List<void Function(Canvas)>>[[]];
  double y = reportMargin;
  static const _bottom = 1123 - 48.0;

  void newPage() {
    _pages.add([]);
    y = reportMargin;
  }

  /// True when a new page was started.
  bool need(double height) {
    if (y + height <= _bottom) return false;
    newPage();
    return true;
  }

  void _add(void Function(Canvas) op) => _pages.last.add(op);

  TextPainter _painter(String value, double width, double size, Color color, bool bold, TextAlign align, int? lines) =>
      TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(fontSize: size, color: color, fontWeight: bold ? FontWeight.w700 : FontWeight.w400),
        ),
        textDirection: TextDirection.ltr,
        textAlign: align,
        maxLines: lines,
        ellipsis: lines == null ? null : '…',
      )..layout(minWidth: width, maxWidth: width);

  double measure(String value, double width, double size, {bool bold = false, int? lines = 1}) =>
      _painter(value, width, size, reportInk, bold, TextAlign.left, lines).height;

  /// Returns the height used. One line unless [lines] is null.
  double text(
    String value,
    double x,
    double top,
    double width,
    double size, {
    Color color = reportInk,
    bool bold = false,
    TextAlign align = TextAlign.left,
    int? lines = 1,
  }) {
    final painter = _painter(lines == 1 ? value.replaceAll('\n', ' ') : value, width, size, color, bold, align, lines);
    _add((canvas) => painter.paint(canvas, Offset(x, top)));
    return painter.height;
  }

  void box(Rect rect, {double radius = 0, Color? fill, Color? border}) => _add((canvas) {
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    if (fill != null) canvas.drawRRect(shape, Paint()..color = fill);
    if (border != null) {
      canvas.drawRRect(
        shape,
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
  });

  /// Anything the blocks above cannot say: gradients, a page's background.
  void paint(void Function(Canvas) op) => _add(op);

  void bar(double x, double top, double width, double ratio, Color color) {
    box(Rect.fromLTWH(x, top, width, 7), radius: 3.5, fill: reportTrack);
    final filled = width * ratio.clamp(0, 1);
    if (filled > 0) box(Rect.fromLTWH(x, top, filled < 7 ? 7 : filled, 7), radius: 3.5, fill: color);
  }

  void donut(List<double> ratios, Offset center) => _add((canvas) {
    var angle = -1.5707963267948966;
    for (var i = 0; i < ratios.length; i++) {
      final sweep = ratios[i].clamp(0, 1) * 6.283185307179586;
      if (sweep <= 0) continue;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: 82),
        angle,
        sweep,
        false,
        Paint()
          ..color = chartColors[i % chartColors.length]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 36,
      );
      angle += sweep;
    }
  });

  Future<Uint8List> _render(int index) async {
    const scale = 2.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    canvas.drawRect(Offset.zero & reportPage, Paint()..color = const Color(0xFFFFFFFF));
    for (final op in _pages[index]) {
      op(canvas);
    }
    final number = TextPainter(
      text: TextSpan(
        text: '${index + 1} / ${_pages.length}',
        style: const TextStyle(fontSize: 11, color: reportMuted),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    number.paint(canvas, Offset((reportPage.width - number.width) / 2, reportPage.height - 30));
    final image = await recorder.endRecording().toImage(
      (reportPage.width * scale).round(),
      (reportPage.height * scale).round(),
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  }

  Future<Uint8List> pdf() async {
    final document = pw.Document();
    for (var i = 0; i < _pages.length; i++) {
      final png = await _render(i);
      document.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.MemoryImage(png), fit: pw.BoxFit.fill),
        ),
      );
    }
    return document.save();
  }
}

/// Writes a temporary file and opens the share sheet.
Future<void> shareBytes(BuildContext context, String name, List<int> bytes) async {
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  final directory = await getTemporaryDirectory();
  final file = File('${directory.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], sharePositionOrigin: origin));
}

/// Shows a PDF before it leaves the app.
class PdfScreen extends StatelessWidget {
  const PdfScreen({super.key, required this.name, required this.bytes});
  final String name;
  final Uint8List bytes;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: SmbNavBar(
      title: T('匯出'),
      actions: [
        Builder(
          builder: (context) => TextButton(onPressed: () => shareBytes(context, name, bytes), child: Text(T('分享檔案'))),
        ),
      ],
    ),
    body: SafeArea(
      child: PdfPreview(
        build: (_) => bytes,
        useActions: false,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
      ),
    ),
  );
}
