/// Простой график динамики на CustomPaint: линии серий, цветные полосы зон
/// врача и точки-маркеры. Без внешних библиотек — ведёт себя одинаково на
/// всех платформах и не зависит от обновлений чужого API.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Одна линия на графике.
class ChartSeries {
  const ChartSeries({
    required this.label,
    required this.color,
    required this.points,
  });

  final String label;
  final Color color;

  /// Значения по возрастанию времени.
  final List<ChartPoint> points;
}

/// Точка: момент измерения, значение и зона по порогу врача.
class ChartPoint {
  const ChartPoint(this.at, this.value, [this.zone = Zone.green]);

  final DateTime at;
  final double value;
  final Zone zone;
}

class TrendChart extends StatelessWidget {
  const TrendChart({
    required this.series,
    required this.from,
    required this.to,
    this.bands,
    this.height = 190,
    this.unit,
    this.target,
    super.key,
  });

  final List<ChartSeries> series;
  final DateTime from;
  final DateTime to;

  /// Пороги врача: рисуются горизонтальными полосами позади линий.
  final ThresholdRule? bands;
  final double height;
  final String? unit;

  /// Целевое значение врача — пунктирная линия.
  final double? target;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(painter: _TrendPainter(this), child: const SizedBox.expand()),
      );

  /// Легенда под графиком: цвета серий и пояснение к полосам.
  Widget legend(BuildContext context) => Wrap(
        spacing: 14,
        runSpacing: 4,
        children: <Widget>[
          for (final s in series)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(width: 12, height: 3, color: s.color),
                const SizedBox(width: 5),
                Text(s.label, style: const TextStyle(fontSize: 12, color: DpColors.muted)),
              ],
            ),
          if (bands != null)
            const Text(
              'полосы — границы, которые задал врач',
              style: TextStyle(fontSize: 11.5, color: DpColors.muted, fontStyle: FontStyle.italic),
            ),
        ],
      );
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.chart);

  final TrendChart chart;

  static const double _leftGutter = 38;
  static const double _bottomGutter = 22;
  static const double _topGutter = 10;
  static const double _rightGutter = 10;

  @override
  void paint(Canvas canvas, Size size) {
    final plotW = size.width - _leftGutter - _rightGutter;
    final plotH = size.height - _topGutter - _bottomGutter;
    if (plotW <= 10 || plotH <= 10) return;
    final baseY = _topGutter + plotH;

    double lo = double.infinity, hi = double.negativeInfinity;
    for (final s in chart.series) {
      for (final p in s.points) {
        if (p.value < lo) lo = p.value;
        if (p.value > hi) hi = p.value;
      }
    }
    final bands = chart.bands;
    if (bands != null) {
      final cl = bands.critLow;
      final ch = bands.critHigh;
      if (cl != null) lo = cl - 8 < lo ? cl - 8 : lo;
      if (ch != null) hi = ch + 8 > hi ? ch + 8 : hi;
    }
    if (!lo.isFinite || !hi.isFinite) {
      lo = 80;
      hi = 200;
    }
    if (hi - lo < 12) {
      hi = lo + 12;
    }
    final range = hi - lo;

    double yOf(double v) => baseY - ((v - lo) / range).clamp(-0.02, 1.02) * plotH;
    double xOf(DateTime t) {
      final span = chart.to.difference(chart.from).inMilliseconds;
      if (span <= 0) return _leftGutter + plotW / 2;
      final k = t.difference(chart.from).inMilliseconds / span;
      return _leftGutter + k.clamp(0.0, 1.0) * plotW;
    }

    // Фон области.
    canvas.drawRect(
      Rect.fromLTWH(_leftGutter, _topGutter, plotW, plotH),
      Paint()..color = Colors.white,
    );

    // Полосы зон врача (сверху вниз: красная, жёлтая, зелёная, жёлтая, красная).
    void band(double fromV, double toV, Color color) {
      final y0 = yOf(toV).clamp(_topGutter, baseY);
      final y1 = yOf(fromV).clamp(_topGutter, baseY);
      if ((y1 - y0).abs() < 0.5) return;
      canvas.drawRect(Rect.fromLTRB(_leftGutter, y0, _leftGutter + plotW, y1), Paint()..color = color);
    }

    if (bands != null) {
      final ch = bands.critHigh;
      final wh = bands.warnHigh;
      final wl = bands.warnLow;
      final cl = bands.critLow;
      if (ch != null) band(ch, hi + range, Zone.red.bg.withValues(alpha: 0.55));
      if (ch != null && wh != null) band(wh, ch, Zone.yellow.bg.withValues(alpha: 0.65));
      if (wh != null && wl != null) band(wl, wh, Zone.green.bg.withValues(alpha: 0.6));
      if (wl != null && cl != null) band(cl, wl, Zone.yellow.bg.withValues(alpha: 0.65));
      if (cl != null) band(lo - range, cl, Zone.red.bg.withValues(alpha: 0.55));
    }

    // Сетка и подписи значений.
    final grid = Paint()
      ..color = const Color(0xFFE1E7EC)
      ..strokeWidth = 1;
    final labelStyle = TextStyle(fontSize: 10.5, color: DpColors.muted.withValues(alpha: 0.9));
    const ticks = 4;
    for (var i = 0; i <= ticks; i++) {
      final v = lo + range * i / ticks;
      final y = yOf(v);
      canvas.drawLine(Offset(_leftGutter, y), Offset(_leftGutter + plotW, y), grid);
      _text(canvas, v.roundToDouble().toString(), Offset(2, y - 7), labelStyle, const Color(0xFF6B7683));
    }

    // Вертикальные засечки по дням.
    final totalDays = chart.to.difference(chart.from).inDays + 1;
    final stepDays = totalDays > 40 ? 14 : (totalDays > 18 ? 7 : 3);
    var day = DateTime.utc(chart.from.year, chart.from.month, chart.from.day);
    while (!day.isAfter(chart.to)) {
      final x = xOf(day);
      if (x >= _leftGutter - 1 && x <= _leftGutter + plotW + 1) {
        canvas.drawLine(Offset(x, baseY), Offset(x, baseY + 4), grid);
        final local = day.toLocal();
        final label = '${local.day}.${local.month.toString().padLeft(2, "0")}';
        _text(canvas, label, Offset(x - 12, baseY + 6), labelStyle, const Color(0xFF6B7683));
      }
      day = day.add(Duration(days: stepDays));
    }

    // Целевое значение врача.
    final target = chart.target;
    if (target != null) {
      final y = yOf(target);
      canvas.drawLine(
        Offset(_leftGutter, y),
        Offset(_leftGutter + plotW, y),
        Paint()
          ..color = Zone.green.fg.withValues(alpha: 0.8)
          ..strokeWidth = 1.4,
      );
    }

    // Линии серий и точки.
    for (final s in chart.series) {
      if (s.points.isEmpty) continue;
      final line = Paint()
        ..color = s.color
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      if (s.points.length == 1) {
        final p = s.points.first;
        canvas.drawCircle(Offset(xOf(p.at), yOf(p.value)), 3.4, Paint()..color = s.color);
        continue;
      }
      final path = Path()..moveTo(xOf(s.points.first.at), yOf(s.points.first.value));
      for (var i = 1; i < s.points.length; i++) {
        path.lineTo(xOf(s.points[i].at), yOf(s.points[i].value));
      }
      canvas.drawPath(path, line);

      for (final p in s.points) {
        final outside = p.zone != Zone.green;
        final center = Offset(xOf(p.at), yOf(p.value));
        if (outside) {
          canvas.drawCircle(center, 5.2, Paint()..color = p.zone.fg.withValues(alpha: 0.22));
        }
        canvas.drawCircle(
          center,
          outside ? 3.2 : 2,
          Paint()..color = outside ? p.zone.fg : s.color,
        );
      }
    }

    // Рамка и единицы измерения.
    canvas.drawRect(
      Rect.fromLTWH(_leftGutter, _topGutter, plotW, plotH),
      Paint()
        ..color = const Color(0xFFCBD4DC)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    final unit = chart.unit;
    if (unit != null) {
      _text(canvas, unit, Offset(_leftGutter + plotW - unit.length * 5.6, 0), labelStyle, const Color(0xFF6B7683));
    }
  }

  void _text(Canvas canvas, String value, Offset at, TextStyle style, Color color) {
    final tp = TextPainter(
      text: TextSpan(text: value, style: style.copyWith(color: color)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at);
  }

  @override
  bool shouldRepaint(_TrendPainter oldDelegate) => oldDelegate.chart != chart;
}

/// Помощник: сгруппировать измерения по дням и отдать точки для графика.
///
/// Берём среднее за день (в местной зоне), чтобы линия читалась, и запоминаем
/// худшую зону дня — такие точки рисуем крупнее.
List<ChartPoint> dailyPoints(
  List<Measurement> source,
  double? Function(Measurement m) pick, {
  DateTime? from,
  DateTime? to,
}) {
  final sums = <String, double>{};
  final counts = <String, int>{};
  final worst = <String, Zone>{};
  for (final m in source) {
    final v = pick(m);
    if (v == null) continue;
    if (from != null && m.takenAt.isBefore(from)) continue;
    if (to != null && m.takenAt.isAfter(to)) continue;
    final local = m.takenAt.toLocal();
    final key = '${local.year}-${local.month}-${local.day}';
    sums[key] = (sums[key] ?? 0) + v;
    counts[key] = (counts[key] ?? 0) + 1;
    worst[key] = (worst[key] ?? Zone.green).worst(m.zone);
  }
  final points = <ChartPoint>[];
  sums.forEach((String key, double sum) {
    final parts = key.split('-');
    final day = DateTime(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]), 9);
    points.add(ChartPoint(day.toUtc(), sum / counts[key]!, worst[key] ?? Zone.green));
  });
  points.sort((ChartPoint a, ChartPoint b) => a.at.compareTo(b.at));
  return points;
}
