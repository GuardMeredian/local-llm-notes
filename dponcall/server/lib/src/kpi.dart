/// Расчёт KPI, заявленных заказчиком.
///
/// 1. **Приверженность наблюдению** — доля дней, когда пациент вносил записи,
///    и доля пациентов, которые ведут дневник регулярно (≥ 4 записей в неделю).
/// 2. **Снижение вызовов СМП по профилю** — сумма вызовов за 30 дней против
///    предыдущих 30 дней (значения берутся из медкарты, приложение их не
///    считает, только показывает динамику).
/// 3. **Доля пациентов с достигнутыми целевыми значениями** — средние значения
///    за 14 дней внутри целевого коридора, который задал врач.
/// 4. Нагрузка куратора: число красных сигналов, скорость обзвона, SLA.
///
/// Все метрики — описательные. Никаких диагностических выводов код не делает.
library;

import 'package:dponcall_shared/dponcall_shared.dart';

import 'repository.dart';

/// Точка рядовой динамики (для графиков в панели и в PDF).
class DailyPoint {
  const DailyPoint(this.day, this.value);

  /// Начало дня в UTC.
  final DateTime day;
  final double value;

  Map<String, Object?> toJson() => {'day': fmtTime(day), 'value': value};
}

/// Итог по когорте для KPI-дашборда.
class CohortKpi {
  const CohortKpi({
    required this.periodDays,
    required this.patientsTotal,
    required this.adherenceAvg,
    required this.regularRecordKeepers,
    required this.atTargetShare,
    required this.atTargetCount,
    required this.redAlerts,
    required this.yellowAlerts,
    required this.openRedAlerts,
    required this.overdueAlerts,
    required this.redPer100PatientDays,
    required this.medianCallMinutes,
    required this.callWithinSlaShare,
    required this.smpCalls30d,
    required this.smpCallsPrev30d,
    required this.alertsByDay,
    required this.adherenceByDay,
    required this.avgSystolicByDay,
    required this.offlineShare,
  });

  final int periodDays;
  final int patientsTotal;

  /// Среднее по когорте: доля дней недели с записью.
  final double adherenceAvg;

  /// Доля пациентов, ведущих дневник регулярно (≥4 записей за 7 дней).
  final double regularRecordKeepers;

  /// Доля пациентов, достигших целевых значений врача.
  final double atTargetShare;
  final int atTargetCount;

  final int redAlerts;
  final int yellowAlerts;
  final int openRedAlerts;
  final int overdueAlerts;
  final double redPer100PatientDays;

  /// Медиана времени от сигнала до первого действия куратора.
  final double medianCallMinutes;

  /// Доля красных сигналов, обработанных в пределах SLA (60 минут).
  final double callWithinSlaShare;

  final int smpCalls30d;
  final int smpCallsPrev30d;

  final List<DailyPoint> alertsByDay;
  final List<DailyPoint> adherenceByDay;
  final List<DailyPoint> avgSystolicByDay;

  /// Доля записей, пришедших из офлайн-очереди (показатель надёжности сбора).
  final double offlineShare;

  /// Динамика вызовов СМП: отрицательная — хорошо.
  double get smpDelta => smpCallsPrev30d == 0 ? 0 : (smpCalls30d - smpCallsPrev30d) / smpCallsPrev30d;

  Map<String, Object?> toJson() => {
        'period_days': periodDays,
        'patients_total': patientsTotal,
        'adherence_avg': adherenceAvg,
        'regular_record_keepers': regularRecordKeepers,
        'at_target_share': atTargetShare,
        'at_target_count': atTargetCount,
        'red_alerts': redAlerts,
        'yellow_alerts': yellowAlerts,
        'open_red_alerts': openRedAlerts,
        'overdue_alerts': overdueAlerts,
        'red_per_100_patient_days': redPer100PatientDays,
        'median_call_minutes': medianCallMinutes,
        'call_within_sla_share': callWithinSlaShare,
        'smp_calls_30d': smpCalls30d,
        'smp_calls_prev_30d': smpCallsPrev30d,
        'smp_delta': smpDelta,
        'offline_share': offlineShare,
        'alerts_by_day': alertsByDay.map((DailyPoint p) => p.toJson()).toList(),
        'adherence_by_day': adherenceByDay.map((DailyPoint p) => p.toJson()).toList(),
        'avg_systolic_by_day': avgSystolicByDay.map((DailyPoint p) => p.toJson()).toList(),
      };
}

/// Показатели одного пациента — блок отчёта и шапка карточки.
class PatientKpi {
  const PatientKpi({
    required this.entries,
    required this.daysWithEntry,
    required this.periodDays,
    required this.greenShare,
    required this.redEvents,
    required this.avgSystolic,
    required this.avgDiastolic,
    required this.avgGlucose,
    required this.atTarget,
    required this.morningAvgSystolic,
  });

  final int entries;
  final int daysWithEntry;
  final int periodDays;
  final double greenShare;
  final int redEvents;
  final double? avgSystolic;
  final double? avgDiastolic;
  final double? avgGlucose;
  final bool? atTarget;

  /// Утренние измерения (до 10:00 местных) — показатель качества контроля АД.
  final double? morningAvgSystolic;

  double get adherence => periodDays == 0 ? 0 : daysWithEntry / periodDays;

  Map<String, Object?> toJson() => {
        'entries': entries,
        'days_with_entry': daysWithEntry,
        'period_days': periodDays,
        'adherence': adherence,
        'green_share': greenShare,
        'red_events': redEvents,
        'avg_systolic': avgSystolic,
        'avg_diastolic': avgDiastolic,
        'avg_glucose': avgGlucose,
        'at_target': atTarget,
        'morning_avg_systolic': morningAvgSystolic,
      };
}

class KpiService {
  KpiService(this.repository);

  final Repository repository;

  /// SLA обзвона красного сигнала, минут.
  static const int slaMinutes = 60;

  /// Минимум записей в неделю, чтобы считать пациента «ведущим дневник».
  static const int regularEntriesPerWeek = 4;

  CohortKpi compute({int days = 30, String? curatorId, String? district, DateTime? now}) {
    final moment = now ?? DateTime.now().toUtc();
    final from = moment.subtract(Duration(days: days));
    final fortnightFrom = moment.subtract(const Duration(days: 14));

    final rows = repository.patientRows(curatorId: curatorId, district: district, limit: 5000);
    // Для «достигли целевых» нужно окно в 14 дней: брать неделю и потом
    // фильтровать её же по fortnightFrom — no-op (проверено на данных).
    final readings = repository.readingsInRange(fortnightFrom, curatorId: curatorId, district: district);
    final alerts = repository.alertResponsesInRange(from, curatorId: curatorId, district: district);

    final patientsTotal = rows.length;

    // --- приверженность -------------------------------------------------
    double adherenceSum = 0;
    var regular = 0;
    for (final r in rows) {
      adherenceSum += r.adherence;
      if (r.entries7d >= regularEntriesPerWeek) regular++;
    }
    final adherenceAvg = patientsTotal == 0 ? 0.0 : adherenceSum / patientsTotal;
    final regularShare = patientsTotal == 0 ? 0.0 : regular / patientsTotal;

    // --- доля достигших целевых ---------------------------------------
    final fortnightReadings =
        readings.where((KpiReading k) => k.takenAt.isAfter(fortnightFrom)).toList(growable: false);
    var atTargetCount = 0;
    var atTargetEvaluated = 0;
    for (final r in rows) {
      final plan = repository.planFor(r.patient.id);
      final mine =
          fortnightReadings.where((KpiReading k) => k.patientId == r.patient.id).toList(growable: false);
      final verdict = _targetVerdict(mine, plan);
      if (verdict == null) continue;
      atTargetEvaluated++;
      if (verdict) atTargetCount++;
    }
    final atTargetShare = atTargetEvaluated == 0 ? 0.0 : atTargetCount / atTargetEvaluated;

    // --- сигналы и SLA -------------------------------------------------
    final red = alerts.where((KpiAlert a) => a.isRed).toList(growable: false);
    final yellow = alerts.where((KpiAlert a) => a.zone == Zone.yellow).toList(growable: false);
    final openRed = red.where((KpiAlert a) => a.status.isOpen).toList(growable: false);
    final overdue =
        openRed.where((KpiAlert a) => moment.difference(a.createdAt).inMinutes > slaMinutes).toList();

    final responseMinutes = red
        .map((KpiAlert a) => a.responseTime)
        .whereType<Duration>()
        .map((Duration d) => d.inMinutes.toDouble())
        .where((double m) => m >= 0)
        .toList()
      ..sort();
    final medianCall = responseMinutes.isEmpty ? 0.0 : _median(responseMinutes);
    final withinSla = responseMinutes.where((double m) => m <= slaMinutes).length;
    final withinSlaShare = responseMinutes.isEmpty ? 0.0 : withinSla / responseMinutes.length;

    final patientDays = patientsTotal * days;
    final redPer100 = patientDays == 0 ? 0.0 : red.length / patientDays * 100;

    // --- вызовы СМП ----------------------------------------------------
    final smp30 = rows.fold<int>(0, (int acc, PatientRow r) => acc + r.patient.smpCalls30d);
    final smpPrev =
        rows.fold<int>(0, (int acc, PatientRow r) => acc + r.patient.smpCallsPrev30d);

    // --- ряды по дням --------------------------------------------------
    final daysList = <DateTime>[];
    for (var i = days - 1; i >= 0; i--) {
      final d = moment.subtract(Duration(days: i));
      daysList.add(DateTime.utc(d.year, d.month, d.day));
    }

    final allReadings = repository.readingsInRange(from, curatorId: curatorId, district: district);
    final redByDay = <String, int>{};
    for (final a in red) {
      final key = _dayKey(a.createdAt);
      redByDay[key] = (redByDay[key] ?? 0) + 1;
    }
    final byDayPatients = <String, Set<String>>{};
    final sysByDay = <String, List<double>>{};
    for (final r in allReadings) {
      final key = _dayKey(r.takenAt);
      (byDayPatients[key] ??= <String>{}).add(r.patientId);
      final s = r.systolic;
      if (s != null) (sysByDay[key] ??= <double>[]).add(s);
    }

    List<DailyPoint> series(double Function(DateTime day) f) =>
        daysList.map((DateTime d) => DailyPoint(d, f(d))).toList(growable: false);

    final offlineCount =
        allReadings.where((KpiReading r) => r.cameFromOfflineQueue).length;

    return CohortKpi(
      periodDays: days,
      patientsTotal: patientsTotal,
      adherenceAvg: adherenceAvg,
      regularRecordKeepers: regularShare,
      atTargetShare: atTargetShare,
      atTargetCount: atTargetCount,
      redAlerts: red.length,
      yellowAlerts: yellow.length,
      openRedAlerts: openRed.length,
      overdueAlerts: overdue.length,
      redPer100PatientDays: redPer100,
      medianCallMinutes: medianCall,
      callWithinSlaShare: withinSlaShare,
      smpCalls30d: smp30,
      smpCallsPrev30d: smpPrev,
      alertsByDay: series((DateTime d) => (redByDay[_dayKey(d)] ?? 0).toDouble()),
      adherenceByDay: series((DateTime d) => patientsTotal == 0
          ? 0
          : (byDayPatients[_dayKey(d)] ?? const <String>{}).length / patientsTotal),
      avgSystolicByDay: series((DateTime d) {
        final list = sysByDay[_dayKey(d)];
        if (list == null || list.isEmpty) return 0;
        return list.reduce((double a, double b) => a + b) / list.length;
      }),
      offlineShare: allReadings.isEmpty ? 0 : offlineCount / allReadings.length,
    );
  }

  /// Показатели одного пациента за период — используются в PDF-отчёте.
  PatientKpi forPatient(
    String patientId, {
    required DateTime from,
    required DateTime to,
    required ThresholdPlan plan,
    int? periodDaysOverride,
  }) {
    final ms = repository.measurementsFor(patientId, from: from, to: to, limit: 5000);
    final days = <String>{};
    final greens = <Zone>[];
    final sys = <double>[];
    final dia = <double>[];
    final glu = <double>[];
    var redEvents = 0;
    final morningSys = <double>[];
    for (final m in ms) {
      days.add(_dayKey(m.takenAt));
      greens.add(m.zone);
      if (m.zone == Zone.red) redEvents++;
      final s = m.values.systolic;
      final d = m.values.diastolic;
      final g = m.values.glucose;
      if (s != null) sys.add(s);
      if (d != null) dia.add(d);
      if (g != null) glu.add(g);
      // Утро по местному времени диспансера (Samara, UTC+3) — время приёма таблеток.
      if (s != null && m.takenAt.add(const Duration(hours: 3)).hour < 10) morningSys.add(s);
    }
    final totalDays = periodDaysOverride ?? to.difference(from).inDays + 1;
    final greenCount = greens.where((Zone z) => z == Zone.green).length;
    final avgS = sys.isEmpty ? null : sys.reduce((double a, double b) => a + b) / sys.length;

    return PatientKpi(
      entries: ms.length,
      daysWithEntry: days.length,
      periodDays: totalDays,
      greenShare: greens.isEmpty ? 0 : greenCount / greens.length,
      redEvents: redEvents,
      avgSystolic: avgS,
      avgDiastolic: dia.isEmpty ? null : dia.reduce((double a, double b) => a + b) / dia.length,
      avgGlucose: glu.isEmpty ? null : glu.reduce((double a, double b) => a + b) / glu.length,
      atTarget: avgS == null
          ? null
          : (plan.settingOf(MetricType.bpSystolic)?.isAtTarget(avgS) ?? true),
      morningAvgSystolic:
          morningSys.isEmpty ? null : morningSys.reduce((double a, double b) => a + b) / morningSys.length,
    );
  }

  /// true — средние значения внутри целевого коридора врача, false — вне,
  /// null — данных для вывода недостаточно.
  static bool? _targetVerdict(List<KpiReading> readings, ThresholdPlan plan) {
    if (readings.length < 3) return null;
    var checked = 0;
    var inTarget = 0;
    for (final metric in const [MetricType.bpSystolic, MetricType.glucose]) {
      final setting = plan.settingOf(metric);
      if (setting == null || !setting.enabled || !setting.hasTarget) continue;
      final values = readings
          .map((KpiReading r) => switch (metric) {
                MetricType.bpSystolic => r.systolic,
                MetricType.glucose => r.glucose,
                _ => null,
              })
          .whereType<double>()
          .toList(growable: false);
      if (values.length < 3) continue;
      checked++;
      final avg = values.reduce((double a, double b) => a + b) / values.length;
      if (setting.isAtTarget(avg)) inTarget++;
    }
    if (checked == 0) return null;
    return inTarget == checked;
  }

  static String _dayKey(DateTime dt) =>
      '${dt.toUtc().year}-${dt.toUtc().month.toString().padLeft(2, "0")}-${dt.toUtc().day.toString().padLeft(2, "0")}';

  static double _median(List<double> sorted) {
    if (sorted.isEmpty) return 0;
    final n = sorted.length;
    return n.isOdd ? sorted[n ~/ 2] : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2;
  }
}
