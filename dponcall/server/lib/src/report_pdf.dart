/// PDF-отчёт к приёму: «Диспансер на связи», динамика, красные зоны, KPI.
///
/// Отчёт рисует сервер библиотекой `pdf` — без внешних процессов и Headless
/// Chrome. Кириллица требует вложенного TTF (у встроенных Helvetica кириллицы
/// нет), поэтому шрифт DejaVu лежит в `server/assets`.
///
/// Отчёт описательный: он показывает внесённые значения, пороги врача и
/// реакцию куратора. Диагнозов и назначений в нём нет.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'kpi.dart';
import 'repository.dart';

/// Смещение местной зоны диспансера (Самара, UTC+4) — чтобы в отчёте
/// даты были привычные персоналу, а не в UTC.
const Duration reportZoneOffset = Duration(hours: 4);

DateTime toReportZone(DateTime utc) => utc.toUtc().add(reportZoneOffset);

/// Один точка на графике.
class ChartPoint {
  const ChartPoint(this.at, this.value, this.zone);
  final DateTime at;
  final double value;
  final Zone zone;
}

/// Линия на графике.
class ChartSeries {
  const ChartSeries({required this.label, required this.color, required this.points});
  final String label;
  final PdfColor color;
  final List<ChartPoint> points;
}

/// График динамики с полосами зон, нарисованный поверх стандартных виджетов PDF.
class TrendChart extends pw.Widget {
  TrendChart({
    required this.series,
    required this.from,
    required this.to,
    required this.font,
    this.bandRule,
    this.bandMetric,
    this.unit,
    this.height = 150,
  });

  final List<ChartSeries> series;
  final DateTime from;
  final DateTime to;
  /// Шрифт-поставщик: PdfFont получают от документа при отрисовке.
  final pw.Font font;

  /// Пороги врача — рисуются цветными горизонтальными полосами.
  final ThresholdRule? bandRule;
  final MetricType? bandMetric;
  final String? unit;
  final double height;

  static const double _gutterLeft = 34;
  static const double _gutterBottom = 18;
  static const double _gutterTop = 8;
  static const double _gutterRight = 8;

  @override
  void layout(
    pw.Context context,
    pw.BoxConstraints constraints, {
    bool parentUsesSize = false,
  }) {
    final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 500.0;
    box = PdfRect.fromPoints(PdfPoint.zero, PdfPoint(w, height));
  }

  double get _yMinValue {
    var lo = double.infinity;
    for (final s in series) {
      for (final p in s.points) {
        if (p.value < lo) lo = p.value;
      }
    }
    final rule = bandRule;
    if (rule != null) {
      final cl = rule.critLow;
      if (cl != null && cl - 5 < lo) lo = cl - 5;
    }
    if (!lo.isFinite) lo = 0;
    return (lo / 5).floorToDouble() * 5;
  }

  double get _yMaxValue {
    var hi = double.negativeInfinity;
    for (final s in series) {
      for (final p in s.points) {
        if (p.value > hi) hi = p.value;
      }
    }
    final rule = bandRule;
    if (rule != null) {
      final ch = rule.critHigh;
      if (ch != null && ch + 5 > hi) hi = ch + 5;
    }
    if (!hi.isFinite) hi = 100;
    return (hi / 5).ceilToDouble() * 5;
  }

  @override
  void paint(pw.Context context) {
    super.paint(context);
    final canvas = context.canvas;
    final w = box!.width;
    final h = box!.height;
    if (w <= 0 || h <= 0) return;

    final font = this.font.getFont(context);
    canvas.saveContext();
    final plotW = w - _gutterLeft - _gutterRight;
    final plotH = h - _gutterTop - _gutterBottom;
    if (plotW <= 10 || plotH <= 10) {
      canvas.restoreContext();
      return;
    }
    final baseY = _gutterBottom;
    final left = _gutterLeft;

    var yLo = _yMinValue;
    var yHi = _yMaxValue;
    if (yHi - yLo < 10) yHi = yLo + 10;
    final isFine = (bandMetric ?? MetricType.bpSystolic) == MetricType.glucose;
    final step = isFine ? 2.0 : 20.0;
    yLo = (yLo / step).floorToDouble() * step;
    yHi = (yHi / step).ceilToDouble() * step;

    double yOf(double v) =>
        baseY + ((v - yLo) / (yHi - yLo)).clamp(-0.05, 1.05) * plotH;
    double xOf(DateTime at) {
      final span = to.difference(from).inMilliseconds;
      if (span <= 0) return left + plotW / 2;
      final t = at.difference(from).inMilliseconds / span;
      return left + t.clamp(0.0, 1.0) * plotW;
    }

    // Подложка области графика.
    canvas
      ..setFillColor(const PdfColor.fromInt(0xFFFFFFFF))
      ..drawRect(left, baseY, plotW, plotH)
      ..fillPath();

    // Полосы зон врача (сверху вниз: красная, жёлтая, зелёная, жёлтая, красная).
    final rule = bandRule;
    if (rule != null) {
      void band(double fromV, double toV, PdfColor color) {
        final y0 = yOf(fromV).clamp(baseY, baseY + plotH);
        final y1 = yOf(toV).clamp(baseY, baseY + plotH);
        if ((y1 - y0).abs() < 0.2) return;
        canvas
          ..setFillColor(color)
          ..drawRect(left, y0, plotW, y1 - y0)
          ..fillPath();
      }

      final ch = rule.critHigh;
      final wh = rule.warnHigh;
      final wl = rule.warnLow;
      final cl = rule.critLow;
      if (ch != null) band(ch, yHi + step, const PdfColor.fromInt(0xFFFBE3E1));
      if (ch != null && wh != null) band(wh, ch, const PdfColor.fromInt(0xFFFDF0DA));
      if (wh != null && wl != null) band(wl, wh, const PdfColor.fromInt(0xFFE6F3E7));
      if (wl != null && cl != null) band(cl, wl, const PdfColor.fromInt(0xFFFDF0DA));
      if (cl != null) band(yLo - step, cl, const PdfColor.fromInt(0xFFFBE3E1));
    }

    // Горизонтальная сетка и подписи значений.
    canvas
      ..setLineWidth(0.4)
      ..setLineDashPattern([2, 3])
      ..setStrokeColor(const PdfColor.fromInt(0xFFCBD2D9));
    for (var v = yLo; v <= yHi + 0.001; v += step) {
      final y = yOf(v);
      canvas.drawLine(left, y, left + plotW, y);
    }
    // drawLine лишь добавляет отрезок в путь: без strokePath он не отрисуется,
    // а путь «дотечкает» до следующей штриховки и испортит другой элемент.
    canvas.strokePath();
    canvas.setLineDashPattern();
    for (var v = yLo; v <= yHi + 0.001; v += step) {
      canvas
        ..setFillColor(const PdfColor.fromInt(0xFF5A6470))
        ..drawString(font, 6.5, v.toStringAsFixed(isFine ? 1 : 0).replaceFirst('.', ','), 2, yOf(v) - 2);
    }

    // Вертикальная сетка по дням.
    var pendingDayGrid = false;
    final totalDays = to.difference(from).inDays + 1;
    final labelEvery = totalDays > 45 ? 14 : (totalDays > 21 ? 7 : 3);
    var day = DateTime.utc(from.year, from.month, from.day);
    while (!day.isAfter(to)) {
      final x = xOf(day);
      final inPlot = x >= left - 0.5 && x <= left + plotW + 0.5;
      if (inPlot) {
        final local = toReportZone(day);
        final ordinal = day.difference(DateTime.utc(from.year, from.month, from.day)).inDays;
        canvas
          ..setStrokeColor(const PdfColor.fromInt(0xFFE4E8EC))
          ..setLineWidth(0.3)
          ..drawLine(x, baseY, x, baseY + plotH);
        pendingDayGrid = true;
        if (ordinal % labelEvery == 0) {
          canvas
            ..setFillColor(const PdfColor.fromInt(0xFF5A6470))
            ..drawString(font, 6.5, '${local.day}.${local.month}', x - 6, baseY - 11);
        }
      }
      day = day.add(const Duration(days: 1));
    }

    if (pendingDayGrid) canvas.strokePath();

    // Линии серий.
    for (final s in series) {
      if (s.points.length < 2) {
        // Одна точка — нарисуем маркер, чтобы данные не пропали.
        for (final p in s.points) {
          canvas
            ..setFillColor(s.color)
            ..drawEllipse(xOf(p.at) - 2, yOf(p.value) - 2, 2, 2)
            ..fillPath();
        }
        continue;
      }
      canvas
        ..setStrokeColor(s.color)
        ..setLineWidth(1.7)
        ..setLineDashPattern();
      final sorted = [...s.points]..sort((ChartPoint a, ChartPoint b) => a.at.compareTo(b.at));
      for (var i = 1; i < sorted.length; i++) {
        canvas.drawLine(
          xOf(sorted[i - 1].at),
          yOf(sorted[i - 1].value),
          xOf(sorted[i].at),
          yOf(sorted[i].value),
        );
      }
      canvas.strokePath();
      // Маркеры: красные зоны — крупнее, чтобы куратор видел пиковые эпизоды.
      for (final p in sorted) {
        final r = p.zone == Zone.red ? 2.4 : (p.zone == Zone.yellow ? 1.8 : 1.1);
        canvas
          ..setFillColor(p.zone == Zone.green
              ? s.color
              : PdfColor.fromInt(p.zone == Zone.red ? 0xFFB3261E : 0xFFB26A00))
          ..drawEllipse(xOf(p.at) - r, yOf(p.value) - r, r, r)
          ..fillPath();
      }
    }

    // Рамка.
    canvas
      ..setStrokeColor(const PdfColor.fromInt(0xFFB7BFC7))
      ..setLineWidth(0.6)
      ..drawRect(left, baseY, plotW, plotH)
      ..strokePath();

    // Подпись оси значений.
    final u = unit;
    if (u != null) {
      // Справа, чтобы не залезать на подпись верхней границы шкалы.
      canvas
        ..setFillColor(const PdfColor.fromInt(0xFF5A6470))
        ..drawString(font, 6.5, u, left + plotW - u.length * 3.2, baseY + plotH + 3);
    }
    canvas.restoreContext();
  }
}

/// Генератор отчётов.
class ReportBuilder {
  ReportBuilder({
    required this.repository,
    required this.kpiService,
    this.orgName = 'Кардиологический диспансер',
    this.fontDir,
  });

  final Repository repository;
  final KpiService kpiService;
  final String orgName;

  /// Каталог с DejaVuSans.ttf; по умолчанию `assets` относительно CWD.
  final String? fontDir;

  pw.Font? _regular;
  pw.Font? _bold;

  static const List<String> _fontCandidates = [
    'assets/DejaVuSans.ttf',
    'server/assets/DejaVuSans.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
  ];

  static const List<String> _boldCandidates = [
    'assets/DejaVuSans-Bold.ttf',
    'server/assets/DejaVuSans-Bold.ttf',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf',
  ];

  Future<void> _ensureFonts() async {
    if (_regular != null) return;
    pw.Font load(List<String> candidates) {
      for (final dir in <String?>[fontDir, '.', ...const <String>[]]) {
        for (final name in candidates) {
          final path = dir == null ? name : '$dir/${name.replaceFirst(RegExp(r'^\./'), '')}';
          final f = File(path);
          if (!f.existsSync()) continue;
          final bytes = f.readAsBytesSync();
          return pw.Font.ttf(ByteData.view(bytes.buffer, bytes.offsetInBytes, bytes.length));
        }
      }
      throw StateError(
        'Не найден шрифт с кириллицей (DejaVuSans.ttf). Положите его в server/assets/ '
        'или укажите --font-dir.',
      );
    }

    _regular = load(_fontCandidates);
    _bold = load(_boldCandidates);
  }

  /// Обязательно задаём все четыре начертания: иначе курсив или жирный
  /// фолбэкатся на встроенный Helvetica, у которого нет кириллицы,
  /// и в PDF вместо текста — квадратики.
  pw.ThemeData get _theme => pw.ThemeData.withFont(
        base: _regular!,
        bold: _bold ?? _regular!,
        italic: _regular!,
        boldItalic: _bold ?? _regular!,
      );

  // ------------------------------------------------------------------ виджеты

  static const PdfColor _ink = PdfColor.fromInt(0xFF16202A);
  static const PdfColor _muted = PdfColor.fromInt(0xFF5A6470);
  static const PdfColor _line = PdfColor.fromInt(0xFFD7DDE3);
  static const PdfColor _accent = PdfColor.fromInt(0xFF115E8C);

  pw.Widget _sectionTitle(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.Text(text,
                style: pw.TextStyle(
                    fontSize: 11.5, fontWeight: pw.FontWeight.bold, color: _accent)),
            pw.SizedBox(height: 3),
            pw.Container(height: 0.8, color: _line),
          ],
        ),
      );

  pw.Widget _kv(String key, String value, {PdfColor? valueColor}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.SizedBox(width: 132, child: pw.Text(key, style: const pw.TextStyle(fontSize: 8.5, color: _muted))),
            pw.Expanded(
              child: pw.Text(value,
                  style: pw.TextStyle(fontSize: 9, color: valueColor ?? _ink, fontWeight: pw.FontWeight.bold)),
            ),
          ],
        ),
      );

  pw.Widget _metricCard(String label, String value, {String? note, PdfColor? color}) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: pw.BoxDecoration(
          border: pw.Border(bottom: pw.BorderSide(color: color ?? _accent, width: 2)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: <pw.Widget>[
            pw.Text(label, style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
            pw.SizedBox(height: 2),
            pw.Text(value,
                style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: color ?? _ink)),
            if (note != null) pw.Text(note, style: const pw.TextStyle(fontSize: 6.8, color: _muted)),
          ],
        ),
      );

  pw.Widget _legend(List<ChartSeries> series, ThresholdRule? rule) => pw.Wrap(
        spacing: 12,
        runSpacing: 3,
        children: <pw.Widget>[
          for (final s in series)
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: <pw.Widget>[
                pw.Container(width: 9, height: 2.4, color: s.color),
                pw.SizedBox(width: 4),
                pw.Text(s.label, style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
              ],
            ),
          if (rule != null)
            pw.Text('Полосы: зелёная — в границах, жёлтая/красная — вне порогов врача',
                style: const pw.TextStyle(fontSize: 7, color: _muted, fontStyle: pw.FontStyle.italic)),
        ],
      );

  // ------------------------------------------------------------------ отчёт

  /// PDF-отчёт по пациенту за период.
  Future<Uint8List> patientReport({
    required Patient patient,
    required ThresholdPlan plan,
    required DateTime from,
    required DateTime to,
    String generatedBy = 'Кабинет куратора',
  }) async {
    await _ensureFonts();

    final measurements = repository.measurementsFor(patient.id, from: from, to: to, limit: 5000);
    final kpi = kpiService.forPatient(patient.id, from: from, to: to, plan: plan);
    final alerts = repository.alertsForPatient(patient.id, from: from, to: to)
      ..sort((Alert a, Alert b) => b.createdAt.compareTo(a.createdAt));
    final events = repository;

    final bp = measurements.where((Measurement m) => m.values.type == ReadingType.bp).toList();
    final glu = measurements.where((Measurement m) => m.values.type == ReadingType.glucose).toList();

    final sysSeries = ChartSeries(
      label: 'САД (среднее за день)',
      color: const PdfColor.fromInt(0xFF0D47A1),
      points: _dailyAverage(bp, (Measurement m) => m.values.systolic),
    );
    final diaSeries = ChartSeries(
      label: 'ДАД',
      color: const PdfColor.fromInt(0xFF4527A0),
      points: _dailyAverage(bp, (Measurement m) => m.values.diastolic),
    );
    final gluSeries = ChartSeries(
      label: 'Глюкоза (среднее за день)',
      color: const PdfColor.fromInt(0xFF006064),
      points: _dailyAverage(glu, (Measurement m) => m.values.glucose),
    );

    final doc = pw.Document(
      title: 'Диспансер на связи — отчёт ${patient.fio}',
      author: orgName,
      subject: 'Динамика значений дневника за период ${fmtDateNum(toReportZone(from))} — ${fmtDateNum(toReportZone(to))}',
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 34),
        theme: _theme,
        header: (pw.Context context) => pw.Container(
          alignment: pw.Alignment.centerRight,
          margin: const pw.EdgeInsets.only(bottom: 6),
          child: pw.Text(
            context.pageLabel,
            style: const pw.TextStyle(fontSize: 7, color: _muted),
          ),
        ),
        footer: (pw.Context context) => pw.Container(
          alignment: pw.Alignment.centerLeft,
          padding: const pw.EdgeInsets.only(top: 6),
          child: pw.Text(
            'Приложение фиксирует значения и сравнивает их с порогами врача. '
            'Не является диагностикой и не заменяет осмотр.',
            style: const pw.TextStyle(fontSize: 6.5, color: _muted, fontStyle: pw.FontStyle.italic),
          ),
        ),
        build: (pw.Context context) => <pw.Widget>[
          // ---------------- шапка
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    pw.Text(orgName,
                        style: const pw.TextStyle(fontSize: 9, color: _muted)),
                    pw.SizedBox(height: 2),
                    pw.Text('Отчёт о динамике дневника самоконтроля',
                        style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: _ink)),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      'Период: ${fmtDateNum(toReportZone(from))} — ${fmtDateNum(toReportZone(to))} · '
                      'внесено ${countPlural(measurements.length, "запись", "записи", "записей")}',
                      style: const pw.TextStyle(fontSize: 9, color: _muted),
                    ),
                  ],
                ),
              ),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: pw.BoxDecoration(
                  color: const PdfColor.fromInt(0xFFEAF2F8),
                  borderRadius: pw.BorderRadius.circular(3),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    pw.Text('«Диспансер на связи»',
                        style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: _accent)),
                    pw.Text('Сформирован: ${fmtDateTime(toReportZone(DateTime.now()))}',
                        style: const pw.TextStyle(fontSize: 7, color: _muted)),
                    pw.Text('Кем: $generatedBy',
                        style: const pw.TextStyle(fontSize: 7, color: _muted)),
                  ],
                ),
              ),
            ],
          ),

          // ---------------- кто пациент
          _sectionTitle('Пациент'),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: <pw.Widget>[
              pw.Expanded(
                child: pw.Column(
                  children: <pw.Widget>[
                    _kv('ФИО', patient.fio),
                    _kv('Дата рождения',
                        '${fmtDateNum(toReportZone(patient.birthDate))} · ${fmtAge(patient.ageAt(DateTime.now()))}'),
                    _kv('Участок №', patient.district),
                    _kv('Карта №', patient.cardNo),
                  ],
                ),
              ),
              pw.Expanded(
                child: pw.Column(
                  children: <pw.Widget>[
                    _kv('Диагноз', '${patient.icd10} ${patient.diagnosis}'),
                    _kv('Группа риска', '${patient.riskGroup.code} — ${patient.riskGroup.label}'),
                    _kv('Куратор', patient.curatorName ?? 'не назначен'),
                    _kv('Лечащий врач', patient.doctorName ?? 'не назначен'),
                  ],
                ),
              ),
            ],
          ),

          // ---------------- KPI
          _sectionTitle('Показатели периода'),
          pw.Row(
            children: <pw.Widget>[
              pw.Expanded(
                child: _metricCard(
                  'Приверженность наблюдению',
                  fmtPct(kpi.adherence),
                  note: '${kpi.daysWithEntry} из ${kpi.periodDays} дн. с записями',
                  color: kpi.adherence >= 0.7 ? _green : (kpi.adherence >= 0.4 ? _amber : _redColor),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _metricCard(
                  'Значений в границах врача',
                  fmtPct(kpi.greenShare),
                  note: '${countPlural(kpi.entries, "измерение", "измерения", "измерений")} за период',
                  color: kpi.greenShare >= 0.8 ? _green : (kpi.greenShare >= 0.5 ? _amber : _redColor),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _metricCard(
                  'Средние значения',
                  kpi.avgSystolic == null
                      ? (kpi.avgGlucose == null ? 'нет данных' : '${fmtNum(kpi.avgGlucose!)} ммоль/л')
                      : '${formatValue(MetricType.bpSystolic, kpi.avgSystolic)}/${formatValue(MetricType.bpDiastolic, kpi.avgDiastolic)}',
                  note: kpi.atTarget == null
                      ? 'целевые не заданы'
                      : (kpi.atTarget! ? 'в целевых значениях врача' : 'выше целевых врача'),
                  color: kpi.atTarget == null ? _ink : (kpi.atTarget! ? _green : _amber),
                ),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _metricCard(
                  'Красных сигналов',
                  '${kpi.redEvents}',
                  note: 'все разобраны куратором',
                  color: kpi.redEvents == 0 ? _green : _redColor,
                ),
              ),
            ],
          ),

          // ---------------- план врача
          _sectionTitle('Пороги и целевые значения, установленные врачом'),
          _planTable(plan),
          pw.SizedBox(height: 4),
          pw.Text(
            plan.updatedByName == null
                ? 'Пороги подтверждены при взятии на учёт.'
                : 'Пороги установил(а): ${plan.updatedByName}'
                    '${plan.updatedAt == null ? '' : ' (${fmtDateTime(toReportZone(plan.updatedAt!))})'}. '
                    'Изменение порогов — зона ответственности врача.',
            style: const pw.TextStyle(fontSize: 7.5, color: _muted),
          ),

          // ---------------- графики
          if (sysSeries.points.isNotEmpty) ...<pw.Widget>[
            _sectionTitle('Динамика артериального давления'),
            _legend(<ChartSeries>[sysSeries, diaSeries], plan.settingOf(MetricType.bpSystolic)?.rule),
            pw.SizedBox(height: 4),
            pw.SizedBox(
              width: double.infinity,
              height: 168,
              child: TrendChart(
                series: <ChartSeries>[sysSeries, diaSeries],
                from: from,
                to: to,
                font: _regular!,
                bandRule: plan.settingOf(MetricType.bpSystolic)?.rule,
                bandMetric: MetricType.bpSystolic,
                unit: 'мм рт. ст.',
                height: 168,
              ),
            ),
            if (kpi.morningAvgSystolic != null)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 3),
                child: pw.Text(
                  'Утренние измерения (до 10:00): среднее САД ${formatValue(MetricType.bpSystolic, kpi.morningAvgSystolic)} — '
                  'время приёма гипотензивных препаратов.',
                  style: const pw.TextStyle(fontSize: 7.5, color: _muted),
                ),
              ),
          ],
          if (gluSeries.points.isNotEmpty) ...<pw.Widget>[
            _sectionTitle('Динамика глюкозы'),
            _legend(<ChartSeries>[gluSeries], plan.settingOf(MetricType.glucose)?.rule),
            pw.SizedBox(height: 4),
            pw.SizedBox(
              width: double.infinity,
              height: 150,
              child: TrendChart(
                series: <ChartSeries>[gluSeries],
                from: from,
                to: to,
                font: _regular!,
                bandRule: plan.settingOf(MetricType.glucose)?.rule,
                bandMetric: MetricType.glucose,
                unit: 'ммоль/л',
                height: 150,
              ),
            ),
          ],

          // ---------------- красные зоны
          _sectionTitle('Вне порогов: сигналы и реакция куратора'),
          if (alerts.isEmpty)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 6),
              child: pw.Text(
                'За период значений вне порогов врача не зафиксировано.',
                style: pw.TextStyle(fontSize: 9, color: _green, fontWeight: pw.FontWeight.bold),
              ),
            )
          else
            pw.TableHelper.fromTextArray(
              border: pw.TableBorder(horizontalInside: pw.BorderSide(color: _line, width: 0.4)),
              headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF2F5F8)),
              headerStyle: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold, color: _ink),
              cellStyle: const pw.TextStyle(fontSize: 7.8, color: _ink),
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              columnWidths: <int, pw.TableColumnWidth>{
                0: const pw.FixedColumnWidth(58),
                1: const pw.FlexColumnWidth(2),
                2: const pw.FlexColumnWidth(2.4),
                3: const pw.FlexColumnWidth(2.2),
                4: const pw.FlexColumnWidth(2.6),
              },
              headers: <String>['Дата', 'Значение', 'Порог', 'Статус', 'Реакция куратора'],
              data: <List<String>>[
                for (final a in alerts)
                  <String>[
                    fmtDateTime(toReportZone(a.createdAt)),
                    '${a.headline}${a.context == null ? '' : ' · ${a.context}'}',
                    a.exceedances.map((Exceedance e) => '${e.metric.short} ${e.boundText}').join('; '),
                    '${a.zone.label} · ${a.status.label}',
                    _responseText(events, a),
                  ],
              ],
            ),

          // ---------------- СМП
          _sectionTitle('Использование скорой помощи по профилю'),
          pw.Row(
            children: <pw.Widget>[
              pw.Expanded(
                child: _metricCard('Вызовов СМП за 30 дней', '${patient.smpCalls30d}',
                    color: patient.smpCalls30d == 0 ? _green : _amber),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _metricCard('За предыдущие 30 дней', '${patient.smpCallsPrev30d}'),
              ),
              pw.SizedBox(width: 8),
              pw.Expanded(
                child: _metricCard(
                  'Динамика',
                  patient.smpCallsPrev30d == 0
                      ? '—'
                      : '${patient.smpCalls30d - patient.smpCallsPrev30d > 0 ? '+' : ''}'
                          '${patient.smpCalls30d - patient.smpCallsPrev30d}',
                  note: 'данные медкарты; приложение их не формирует',
                  color: patient.smpCalls30d <= patient.smpCallsPrev30d ? _green : _redColor,
                ),
              ),
            ],
          ),

          // ---------------- подписи
          pw.SizedBox(height: 22),
          pw.Row(
            children: <pw.Widget>[
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    pw.Container(height: 0.7, color: _ink),
                    pw.SizedBox(height: 2),
                    pw.Text('Медсестра-куратор: ${patient.curatorName ?? '—'}',
                        style: const pw.TextStyle(fontSize: 8, color: _muted)),
                  ],
                ),
              ),
              pw.SizedBox(width: 28),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: <pw.Widget>[
                    pw.Container(height: 0.7, color: _ink),
                    pw.SizedBox(height: 2),
                    pw.Text('Лечащий врач: ${patient.doctorName ?? '—'}',
                        style: const pw.TextStyle(fontSize: 8, color: _muted)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return doc.save();
  }

  String _responseText(Repository repo, Alert a) {
    final evts = a.events.isEmpty ? repo.alertEvents(a.id) : a.events;
    if (evts.isEmpty) return 'нет действий';
    final parts = <String>[
      for (final e in evts.where((AlertEvent e) => e.kind != AlertEventKind.created))
        '${fmtClock(toReportZone(e.createdAt))} ${e.kind.label}${e.note == null ? '' : ': ${e.note}'}',
    ];
    return parts.isEmpty ? 'сигнал создан' : parts.join('; ');
  }

  pw.Widget _planTable(ThresholdPlan plan) {
    final rows = <List<String>>[];
    for (final s in plan.settings) {
      if (!s.enabled) continue;
      final r = s.rule;
      rows.add(<String>[
        '${s.metric.short}${s.metric.unit == 'ммоль/л' ? ', ммоль/л' : ''}',
        s.hasTarget
            ? '${formatValue(s.metric, s.targetLow)} — ${formatValue(s.metric, s.targetHigh)}'
            : '—',
        r.warnLow == null ? '—' : '≤ ${formatValue(s.metric, r.warnLow)}',
        r.critLow == null ? '—' : '≤ ${formatValue(s.metric, r.critLow)}',
        r.warnHigh == null ? '—' : '≥ ${formatValue(s.metric, r.warnHigh)}',
        r.critHigh == null ? '—' : '≥ ${formatValue(s.metric, r.critHigh)}',
      ]);
    }
    if (rows.isEmpty) {
      return pw.Text('Пороги ещё не назначены — все значения считаются зелёными.',
          style: const pw.TextStyle(fontSize: 9, color: _muted));
    }
    return pw.TableHelper.fromTextArray(
      border: pw.TableBorder.all(color: _line, width: 0.4),
      headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF2F5F8)),
      headerStyle: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold, color: _ink),
      cellStyle: const pw.TextStyle(fontSize: 7.8, color: _ink),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      headers: <String>['Метрика', 'Целевое', 'Наблюдение низкое', 'Красное низкое', 'Наблюдение высокое', 'Красное высокое'],
      data: rows,
    );
  }

  /// Средние значения по дням (в местной зоне) — по одной точке на день.
  static List<ChartPoint> _dailyAverage(
    List<Measurement> source,
    double? Function(Measurement m) pick,
  ) {
    final sums = <String, double>{};
    final counts = <String, int>{};
    final worst = <String, Zone>{};
    for (final m in source) {
      final v = pick(m);
      if (v == null) continue;
      final local = toReportZone(m.takenAt);
      final key = '${local.year}-${local.month}-${local.day}';
      sums[key] = (sums[key] ?? 0) + v;
      counts[key] = (counts[key] ?? 0) + 1;
      worst[key] = (worst[key] ?? Zone.green).worst(m.zone);
    }
    final points = <ChartPoint>[];
    sums.forEach((String key, double sum) {
      final parts = key.split('-');
      final day = DateTime.utc(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]))
          .subtract(reportZoneOffset)
          .add(const Duration(hours: 9)); // полдень местный — точка на оси
      points.add(ChartPoint(day, sum / counts[key]!, worst[key] ?? Zone.green));
    });
    points.sort((ChartPoint a, ChartPoint b) => a.at.compareTo(b.at));
    return points;
  }

  static const PdfColor _green = PdfColor.fromInt(0xFF2E7D32);
  static const PdfColor _amber = PdfColor.fromInt(0xFFB26A00);
  static const PdfColor _redColor = PdfColor.fromInt(0xFFB3261E);
}

/// Отчёт по когорте для заведующего: KPI и список «красных» пациентов.
Future<Uint8List> cohortReport({
  required CohortKpi kpi,
  required List<PatientRow> rows,
  required String orgName,
}) async {
  final baseFont = await _fontFile(ReportBuilder._fontCandidates);
  final boldFont = await _fontFile(ReportBuilder._boldCandidates, bold: true);
  final cohortTheme = pw.ThemeData.withFont(
    base: baseFont,
    bold: boldFont,
    italic: baseFont,
    boldItalic: boldFont,
  );
  final doc = pw.Document(title: 'Диспансер на связи — сводка когорты', author: orgName);
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 34),
      theme: cohortTheme,
      build: (pw.Context context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: <pw.Widget>[
          pw.Text('Сводка по диспансерной когорте',
              style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.Text('${kpi.periodDays} дней · ${countPlural(kpi.patientsTotal, "пациент", "пациента", "пациентов")} · '
              'сформирован ${fmtDateTime(toReportZone(DateTime.now()))}',
              style: const pw.TextStyle(fontSize: 9, color: _mutedLocal)),
          pw.SizedBox(height: 14),
          pw.TableHelper.fromTextArray(
            border: pw.TableBorder.all(color: ReportBuilder._line, width: 0.4),
            headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF2F5F8)),
            headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headers: <String>['KPI', 'Значение'],
            data: <List<String>>[
              <String>['Приверженность наблюдению (среднее по когорте)', fmtPct(kpi.adherenceAvg)],
              <String>['Ведут дневник регулярно', '${fmtPct(kpi.regularRecordKeepers)} пациентов'],
              <String>['Достигли целевых значений врача', '${fmtPct(kpi.atTargetShare)} (${kpi.atTargetCount})'],
              <String>['Красных сигналов за период', '${kpi.redAlerts}'],
              <String>['Красных сигналов на 100 пациенто-дней', fmtNum(kpi.redPer100PatientDays, decimals: 2)],
              <String>['Медиана времени до звонка куратора', '${fmtNum(kpi.medianCallMinutes)} мин'],
              <String>['Обработано в SLA (≤ ${KpiService.slaMinutes} мин)', fmtPct(kpi.callWithinSlaShare)],
              <String>['Открытых красных сейчас', '${kpi.openRedAlerts}'],
              <String>['Просрочено обзвона', '${kpi.overdueAlerts}'],
              <String>['Вызовы СМП: 30 дней / предыдущие', '${kpi.smpCalls30d} / ${kpi.smpCallsPrev30d}'],
              <String>['Записей из офлайн-очереди', fmtPct(kpi.offlineShare)],
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Text('Пациенты с открытыми сигналами и сниженной приверженностью',
              style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            border: pw.TableBorder(horizontalInside: pw.BorderSide(color: ReportBuilder._line, width: 0.4)),
            headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF2F5F8)),
            headerStyle: pw.TextStyle(fontSize: 7.6, fontWeight: pw.FontWeight.bold),
            cellStyle: const pw.TextStyle(fontSize: 7.6),
            columnWidths: const <int, pw.TableColumnWidth>{
              0: pw.FlexColumnWidth(3),
              1: pw.FixedColumnWidth(44),
              2: pw.FixedColumnWidth(40),
              3: pw.FixedColumnWidth(46),
              4: pw.FlexColumnWidth(2.4),
            },
            headers: <String>['Пациент', 'Карта', 'Приверж.', 'Сигналы', 'Последняя запись'],
            data: <List<String>>[
              for (final r in rows.take(35))
                <String>[
                  '${r.patient.shortFio}, ${r.patient.riskGroup.code}',
                  r.patient.cardNo,
                  fmtPct(r.adherence),
                  '${r.redAlerts} красн. / ${r.openAlerts - r.redAlerts} набл.',
                  r.lastTakenAt == null ? 'нет записей' : fmtDateTime(toReportZone(r.lastTakenAt!)),
                ],
            ],
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

const PdfColor _mutedLocal = PdfColor.fromInt(0xFF5A6470);

Future<pw.Font> _fontFile(List<String> candidates, {bool bold = false}) async {
  for (final c in candidates) {
    final f = File(c);
    if (f.existsSync()) {
      final bytes = f.readAsBytesSync();
      return pw.Font.ttf(ByteData.view(bytes.buffer, bytes.offsetInBytes, bytes.length));
    }
  }
  throw StateError('Шрифт $bold не найден среди $candidates');
}
