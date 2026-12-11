// Разведочный скрипт: проверяет, что кастомная отрисовка графика,
// кириллический шрифт и PDF-примитивы работают на pdf 3.13.
// Запуск: dart run tool/spike_pdf.dart
import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class SpikeChart extends pw.Widget {
  SpikeChart({required this.points});

  final List<double> points;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) {
    box = PdfRect.fromPoints(PdfPoint.zero, constraints.biggest);
  }

  @override
  void paint(pw.Context context) {
    super.paint(context);
    final c = context.canvas;
    final w = box!.width;
    final h = box!.height;
    if (w <= 0 || h <= 0) return;

    // фон
    c
      ..setFillColor(const PdfColor.fromInt(0xFFF5F7FA))
      ..drawRect(0, 0, w, h)
      ..fillPath();

    // полоса целевых значений
    c
      ..setFillColor(const PdfColor.fromInt(0x332E7D32))
      ..drawRect(0, h * 0.35, w, h * 0.25)
      ..fillPath();

    // сетка
    c
      ..setStrokeColor(const PdfColor.fromInt(0xFFD0D7DE))
      ..setLineWidth(0.5)
      ..setLineDashPattern([2, 2]);
    for (var i = 0; i <= 4; i++) {
      final y = h * i / 4;
      c.drawLine(0, y, w, y);
    }
    c.setLineDashPattern();

    // ломаная
    c
      ..setStrokeColor(const PdfColor.fromInt(0xFF1565C0))
      ..setLineWidth(1.2);
    var prevX = 0.0;
    var prevY = 0.0;
    for (var i = 0; i < points.length; i++) {
      final x = points.length == 1 ? w / 2 : w * i / (points.length - 1);
      final y = h * points[i];
      if (i > 0) c.drawLine(prevX, prevY, x, y);
      prevX = x;
      prevY = y;
    }

    // точка красной зоны
    c
      ..setFillColor(const PdfColor.fromInt(0xFFB3261E))
      ..drawEllipse(w * 0.6 - 3, h * points[6] - 3, 6, 6)
      ..fillPath();
  }
}

Future<void> main() async {
  pw.Font loadFont(String path) {
    final bytes = File(path).readAsBytesSync();
    return pw.Font.ttf(ByteData.view(bytes.buffer));
  }

  final regular = loadFont('assets/DejaVuSans.ttf');
  final bold = loadFont('assets/DejaVuSans-Bold.ttf');
  final doc = pw.Document(title: 'Спайк', author: 'Диспансер на связи');
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (pw.Context context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          pw.Text('Диспансер на связи — проверка отрисовки',
              style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 8),
          pw.Text('САД 142/86 · глюкоза 6,4 ммоль/л · щ-щ-щ 1234567890'),
          pw.SizedBox(height: 12),
          pw.SizedBox(
            width: double.infinity,
            height: 150,
            child: SpikeChart(points: <double>[.4, .5, .45, .6, .55, .7, .95, .5, .48, .52]),
          ),
        ],
      ),
    ),
  );
  final out = File('/tmp/spike.pdf');
  await out.writeAsBytes(await doc.save());
  stdout.writeln('written ${out.path} ${out.lengthSync()} bytes');
}
