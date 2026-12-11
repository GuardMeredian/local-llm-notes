/// Ядро продукта: пороги, которые назначил врач, и сравнение с ними.
///
/// Правила намеренно примитивные и объяснимые: значение сравнивается с
/// четырьмя границами (красная снизу, жёлтая снизу, жёлтая сверху, красная
/// сверху). Никакой диагностики, никаких «рекомендаций по лечению» —
/// приложение фиксирует и сигнализирует.
library;

import 'json_utils.dart';
import 'metrics.dart';

/// Световая зона значения.
enum Zone {
  green('в норме врача', 0xFF2E7D32, 0xFFE8F5E9),
  yellow('наблюдение', 0xFFB26A00, 0xFFFFF4E0),
  red('красная зона', 0xFFB3261E, 0xFFFDE7E6);

  const Zone(this.label, this.foreground, this.background);

  /// Человекочитаемая подпись для интерфейса и PDF.
  final String label;

  /// Цвет текста (ARGB). Держим в общем пакете, чтобы PDF на сервере
  /// и экран в Flutter выглядели одинаково.
  final int foreground;

  /// Цвет подложки (ARGB).
  final int background;

  int get severity => index;

  bool get isAlert => this == Zone.red || this == Zone.yellow;

  bool get isRed => this == Zone.red;

  Zone worst(Zone other) => other.severity > severity ? other : this;

  static Zone worstOf(Iterable<Zone> zones) =>
      zones.fold(Zone.green, (Zone acc, Zone z) => acc.worst(z));
}

/// Границы одной метрики. Любую границу врач может выключить (null).
class ThresholdRule {
  const ThresholdRule({this.warnLow, this.critLow, this.critHigh, this.warnHigh});

  final double? warnLow;
  final double? critLow;
  final double? critHigh;
  final double? warnHigh;

  Zone zoneOf(double v) {
    final ch = critHigh;
    final cl = critLow;
    if (ch != null && v >= ch) return Zone.red;
    if (cl != null && v <= cl) return Zone.red;
    final wh = warnHigh;
    final wl = warnLow;
    if (wh != null && v >= wh) return Zone.yellow;
    if (wl != null && v <= wl) return Zone.yellow;
    return Zone.green;
  }

  /// Текстовое описание сработавшей границы, например «≥ 180».
  String boundText(Zone zone, double v) {
    if (zone == Zone.red) {
      final ch = critHigh;
      if (ch != null && v >= ch) return '≥ ${trimNum(ch)}';
      final cl = critLow;
      if (cl != null && v <= cl) return '≤ ${trimNum(cl)}';
    }
    if (zone == Zone.yellow) {
      final wh = warnHigh;
      if (wh != null && v >= wh) return '≥ ${trimNum(wh)}';
      final wl = warnLow;
      if (wl != null && v <= wl) return '≤ ${trimNum(wl)}';
    }
    return 'в границах';
  }

  /// Человекочитаемая шкала: «90 … 100 | 140 | 180».
  String get scaleText {
    final parts = <String>[
      if (critLow != null) 'красн. ≤ ${trimNum(critLow!)}',
      if (warnLow != null) 'набл. ≤ ${trimNum(warnLow!)}',
      if (warnHigh != null) 'набл. ≥ ${trimNum(warnHigh!)}',
      if (critHigh != null) 'красн. ≥ ${trimNum(critHigh!)}',
    ];
    return parts.isEmpty ? 'пороги не заданы' : parts.join(' · ');
  }

  bool get isEmpty => warnLow == null && critLow == null && critHigh == null && warnHigh == null;

  Map<String, Object?> toJson() => {
        if (warnLow != null) 'warn_low': warnLow,
        if (critLow != null) 'crit_low': critLow,
        if (critHigh != null) 'crit_high': critHigh,
        if (warnHigh != null) 'warn_high': warnHigh,
      };

  static ThresholdRule fromJson(Map<String, Object?> j) => ThresholdRule(
        warnLow: asDouble(j['warn_low']),
        critLow: asDouble(j['crit_low']),
        critHigh: asDouble(j['crit_high']),
        warnHigh: asDouble(j['warn_high']),
      );
}

/// Настройка одной метрики: границы + целевое значение (для KPI «в целе»).
class MetricSetting {
  const MetricSetting({
    required this.metric,
    required this.rule,
    this.targetLow,
    this.targetHigh,
    this.enabled = true,
  });

  final MetricType metric;
  final ThresholdRule rule;
  final double? targetLow;
  final double? targetHigh;

  /// Врач может выключить метрику — тогда по ней не создаются алерты.
  final bool enabled;

  bool get hasTarget => targetLow != null || targetHigh != null;

  bool isAtTarget(double v) {
    final lo = targetLow;
    final hi = targetHigh;
    if (lo == null && hi == null) return true;
    if (lo != null && v < lo) return false;
    if (hi != null && v > hi) return false;
    return true;
  }

  MetricSetting copyWith({
    ThresholdRule? rule,
    double? targetLow,
    double? targetHigh,
    bool? enabled,
  }) =>
      MetricSetting(
        metric: metric,
        rule: rule ?? this.rule,
        targetLow: targetLow ?? this.targetLow,
        targetHigh: targetHigh ?? this.targetHigh,
        enabled: enabled ?? this.enabled,
      );

  Map<String, Object?> toJson() => {
        'metric': metric.name,
        'rule': rule.toJson(),
        if (targetLow != null) 'target_low': targetLow,
        if (targetHigh != null) 'target_high': targetHigh,
        'enabled': enabled,
      };

  static MetricSetting fromJson(Map<String, Object?> j) => MetricSetting(
        metric: MetricType.values.firstWhere(
          (MetricType m) => m.name == j['metric'],
          orElse: () => MetricType.bpSystolic,
        ),
        rule: ThresholdRule.fromJson(asMap(j['rule'])),
        targetLow: asDouble(j['target_low']),
        targetHigh: asDouble(j['target_high']),
        enabled: asBool(j['enabled'], true),
      );
}

/// Пресет порогов, с которым пациента берут на учёт. Врач правит его вручную.
enum ThresholdPreset {
  hypertension('Гипертония'),
  diabetes('Сахарный диабет'),
  combined('Гипертония + СД');

  const ThresholdPreset(this.label);
  final String label;
}

/// План наблюдения пациента: набор порогов, подписанный врачом.
class ThresholdPlan {
  const ThresholdPlan({
    required this.settings,
    this.preset = ThresholdPreset.hypertension,
    this.updatedAt,
    this.updatedByName,
    this.comment,
  });

  final List<MetricSetting> settings;
  final ThresholdPreset preset;
  final DateTime? updatedAt;
  final String? updatedByName;
  final String? comment;

  MetricSetting? settingOf(MetricType metric) {
    for (final s in settings) {
      if (s.metric == metric) return s;
    }
    return null;
  }

  /// План без порогов: всё считается зелёным, чтобы офлайн-режим до
  /// первого назначения врача не пугал пациента красным.
  static const ThresholdPlan empty = ThresholdPlan(settings: []);

  bool get isEmpty => settings.every((MetricSetting s) => !s.enabled || s.rule.isEmpty);

  ThresholdPlan withSettings(List<MetricSetting> next) => ThresholdPlan(
        settings: next,
        preset: preset,
        updatedAt: updatedAt,
        updatedByName: updatedByName,
        comment: comment,
      );

  Map<String, Object?> toJson() => {
        'preset': preset.name,
        'settings': settings.map((MetricSetting s) => s.toJson()).toList(),
        if (updatedAt != null) 'updated_at': updatedAt!.toUtc().toIso8601String(),
        if (updatedByName != null) 'updated_by_name': updatedByName,
        if (comment != null) 'comment': comment,
      };

  static ThresholdPlan fromJson(Map<String, Object?> j) => ThresholdPlan(
        settings: asMapList(j['settings'])
            .map((Map<String, Object?> e) => MetricSetting.fromJson(e))
            .toList(growable: false),
        preset: ThresholdPreset.values.firstWhere(
          (ThresholdPreset p) => p.name == j['preset'],
          orElse: () => ThresholdPreset.hypertension,
        ),
        updatedAt: parseTime(j['updated_at']),
        updatedByName: asStringOrNull(j['updated_by_name']),
        comment: asStringOrNull(j['comment']),
      );
}

/// Отклонение конкретной метрики от порога — из него собираются
/// объяснение на экране, текст алерта и строка в PDF-отчёте.
class Exceedance {
  const Exceedance({
    required this.metric,
    required this.zone,
    required this.value,
    required this.boundText,
  });

  final MetricType metric;
  final Zone zone;
  final double value;
  final String boundText;

  String get valueText => formatValue(metric, value);

  String get explanation =>
      '${metric.short} $valueText ${zone == Zone.red ? 'вне' : 'выше/ниже'} границы '
      '$boundText ${metric.unit} — порог установил врач';

  Map<String, Object?> toJson() => {
        'metric': metric.name,
        'zone': zone.name,
        'value': value,
        'bound': boundText,
      };

  static Exceedance fromJson(Map<String, Object?> j) => Exceedance(
        metric: MetricType.values.firstWhere(
          (MetricType m) => m.name == j['metric'],
          orElse: () => MetricType.bpSystolic,
        ),
        zone: Zone.values.firstWhere(
          (Zone z) => z.name == j['zone'],
          orElse: () => Zone.yellow,
        ),
        value: asDoubleOr(j['value'], 0),
        boundText: asString(j['bound']),
      );
}

/// Результат проверки одной записи дневника.
class ReadingEvaluation {
  const ReadingEvaluation({required this.zone, required this.exceedances});

  final Zone zone;
  final List<Exceedance> exceedances;

  bool get isGreen => zone == Zone.green;
  bool get isRed => zone == Zone.red;
  bool get needsAttention => zone.isAlert;

  /// Короткая подпись для крупной карточки после сохранения:
  /// «Вне порогов врача» / «Наблюдение» / «В ваших границах».
  String get headline => switch (zone) {
        Zone.green => 'В ваших границах',
        Zone.yellow => 'Наблюдение: близко к порогу',
        Zone.red => 'Вне порогов врача',
      };

  /// Что происходит дальше — честно объясняем пациенту без медицины.
  String get nextStep => switch (zone) {
        Zone.green => 'Запись сохранена в дневнике.',
        Zone.yellow => 'Записали. Куратор увидит её в списке наблюдения.',
        Zone.red => 'Записали. Куратор получил сигнал и позвонит вам.',
      };

  Map<String, Object?> toJson() => {
        'zone': zone.name,
        'exceedances': exceedances.map((Exceedance e) => e.toJson()).toList(),
      };
}

/// Движок сравнения значений с планом врача.
class ZoneEngine {
  const ZoneEngine();

  static const ZoneEngine instance = ZoneEngine();

  /// Значения одной метрики из записи.
  static double? valueOf(ReadingValues reading, MetricType metric) => switch (metric) {
        MetricType.bpSystolic => reading.systolic,
        MetricType.bpDiastolic => reading.diastolic,
        MetricType.pulse => reading.pulse,
        MetricType.glucose => reading.glucose,
      };

  /// Проверка записи по плану. Возвращает худшую зону и все отклонения.
  ReadingEvaluation evaluate(ReadingValues reading, ThresholdPlan plan) {
    if (plan.isEmpty) return const ReadingEvaluation(zone: Zone.green, exceedances: []);
    final exceedances = <Exceedance>[];
    var worst = Zone.green;
    for (final metric in MetricType.ofReading(reading.type)) {
      final setting = plan.settingOf(metric);
      if (setting == null || !setting.enabled) continue;
      final v = valueOf(reading, metric);
      if (v == null) continue;
      final z = setting.rule.zoneOf(v);
      if (z == Zone.green) continue;
      worst = worst.worst(z);
      exceedances.add(Exceedance(
        metric: metric,
        zone: z,
        value: v,
        boundText: setting.rule.boundText(z, v),
      ));
    }
    return ReadingEvaluation(zone: worst, exceedances: exceedances);
  }

  /// Проверка отдельного значения (для графиков и KPI).
  Zone zoneOfValue(MetricType metric, double value, ThresholdPlan plan) {
    final setting = plan.settingOf(metric);
    if (setting == null || !setting.enabled || setting.rule.isEmpty) return Zone.green;
    return setting.rule.zoneOf(value);
  }

  /// Доля измерений метрики в зелёной зоне за период — показатель
  /// «в целе» для KPI и PDF-отчёта.
  double greenShare(MetricType metric, Iterable<ReadingValues> readings, ThresholdPlan plan) {
    var total = 0;
    var green = 0;
    for (final r in readings) {
      final v = valueOf(r, metric);
      if (v == null) continue;
      total++;
      if (zoneOfValue(metric, v, plan) == Zone.green) green++;
    }
    return total == 0 ? 0 : green / total;
  }

  /// Пациент «в целе», если средние значения ключевых метрик внутри
  /// целевых значений врача. Порог решения — на стороне KPI-расчёта.
  double? averageOf(MetricType metric, Iterable<ReadingValues> readings) {
    var sum = 0.0;
    var n = 0;
    for (final r in readings) {
      final v = valueOf(r, metric);
      if (v == null) continue;
      sum += v;
      n++;
    }
    return n == 0 ? null : sum / n;
  }

  /// Стартовые пороги по пресету. Их подтверждает или правит врач —
  /// приложение не лечит, а лишь задаёт границу для сигнала.
  static ThresholdPlan presetPlan(ThresholdPreset preset, {String? doctorName}) {
    const withSysDia = <MetricSetting>[
      MetricSetting(
        metric: MetricType.bpSystolic,
        rule: ThresholdRule(warnLow: 100, critLow: 90, warnHigh: 140, critHigh: 180),
        targetLow: 110,
        targetHigh: 139,
      ),
      MetricSetting(
        metric: MetricType.bpDiastolic,
        rule: ThresholdRule(warnLow: 60, critLow: 50, warnHigh: 90, critHigh: 110),
        targetLow: 70,
        targetHigh: 89,
      ),
      MetricSetting(
        metric: MetricType.pulse,
        rule: ThresholdRule(warnLow: 50, critLow: 45, warnHigh: 100, critHigh: 130),
        targetLow: 55,
        targetHigh: 90,
      ),
    ];
    const glucose = MetricSetting(
      metric: MetricType.glucose,
      rule: ThresholdRule(warnLow: 3.9, critLow: 3.3, warnHigh: 7.8, critHigh: 11.1),
      targetLow: 4.5,
      targetHigh: 7.8,
    );
    return switch (preset) {
      ThresholdPreset.hypertension => ThresholdPlan(
          settings: withSysDia,
          preset: preset,
          updatedByName: doctorName,
        ),
      ThresholdPreset.diabetes => ThresholdPlan(
          settings: [glucose],
          preset: preset,
          updatedByName: doctorName,
        ),
      ThresholdPreset.combined => ThresholdPlan(
          settings: [...withSysDia, glucose],
          preset: preset,
          updatedByName: doctorName,
        ),
    };
  }
}

/// Значения записи дневника на вводе (то, что набирает пациент).
class ReadingValues {
  const ReadingValues({
    required this.type,
    this.systolic,
    this.diastolic,
    this.pulse,
    this.glucose,
    this.contextId,
    this.note,
  });

  final ReadingType type;
  final double? systolic;
  final double? diastolic;
  final double? pulse;
  final double? glucose;

  /// Чип-обстоятельство («натощак», «пропустил таблетку»).
  final String? contextId;
  final String? note;

  bool get isEmpty => switch (type) {
        ReadingType.bp => systolic == null || diastolic == null,
        ReadingType.glucose => glucose == null,
      };

  /// Основная строка для списков: «142/86 · 78» или «6,4 ммоль/л».
  String get headline => switch (type) {
        ReadingType.bp =>
          '${formatValue(MetricType.bpSystolic, systolic)}/${formatValue(MetricType.bpDiastolic, diastolic)}',
        ReadingType.glucose => formatValue(MetricType.glucose, glucose),
      };

  String get withPulse {
    if (type != ReadingType.bp) return headline;
    final p = pulse;
    if (p == null) return headline;
    return '$headline · ${formatValue(MetricType.pulse, p)}';
  }

  double? valueOf(MetricType metric) => ZoneEngine.valueOf(this, metric);

  ReadingValues copyWith({double? systolic, double? diastolic, double? pulse, double? glucose}) =>
      ReadingValues(
        type: type,
        systolic: systolic ?? this.systolic,
        diastolic: diastolic ?? this.diastolic,
        pulse: pulse ?? this.pulse,
        glucose: glucose ?? this.glucose,
        contextId: contextId,
        note: note,
      );
}

/// Число без хвоста «.0», но с десятичной запятой там, где дробь есть:
/// 180.0 → «180», 3.9 → «3,9».
String trimNum(double v) {
  final s = v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  return s.replaceFirst('.', ',');
}

/// Формат значения метрики: целые для тонов, одна запятая для глюкозы.
String formatValue(MetricType metric, double? v) {
  if (v == null) return '—';
  if (metric.isInteger) return v.round().toString();
  return v.toStringAsFixed(1).replaceFirst('.', ',');
}
