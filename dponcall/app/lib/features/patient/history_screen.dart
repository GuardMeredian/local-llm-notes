/// История наблюдений пациента: график, три показателя и список записей.
///
/// Всё считается из локального стора, поэтому экран открывается и без сети.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../state/stores.dart';
import '../../widgets/common.dart';
import '../../widgets/trend_chart.dart';

class PatientHistoryScreen extends StatefulWidget {
  const PatientHistoryScreen({super.key});

  @override
  State<PatientHistoryScreen> createState() => _PatientHistoryScreenState();
}

/// Доступные периоды наблюдения: значение в днях и подпись на кнопке.
const List<(int, String)> _periods = <(int, String)>[
  (7, '7 дн.'),
  (14, '14 дн.'),
  (30, '30 дн.'),
  (60, '60 дн.'),
];

class _PatientHistoryScreenState extends State<PatientHistoryScreen> {
  int _days = 7;
  ReadingType _type = ReadingType.bp;

  @override
  Widget build(BuildContext context) {
    final store = PatientScope.of(context);
    final glucoseAvailable = _hasGlucose(store);
    final type = (_type == ReadingType.glucose && !glucoseAvailable)
        ? ReadingType.bp
        : _type;
    final period = store.recent(_days, type: type);

    return Scaffold(
      appBar: AppBar(title: const Text('История')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: <Widget>[
          _Controls(
            days: _days,
            type: type,
            showGlucose: glucoseAvailable,
            onDays: (int d) => setState(() => _days = d),
            onType: (ReadingType t) => setState(() => _type = t),
          ),
          if (period.isEmpty)
            const EmptyState(
              title: 'За этот период записей нет',
              message: 'Выберите другой период или внесите новое измерение в дневнике.',
              icon: Icons.show_chart_rounded,
            )
          else ...<Widget>[
            const SizedBox(height: 14),
            _ChartCard(store: store, days: _days, type: type, period: period),
            const SizedBox(height: 14),
            _SummaryRow(type: type, period: period, days: _days),
            SectionHeader(
              'Записи',
              subtitle: countPlural(period.length, 'запись', 'записи', 'записей'),
            ),
            Card(
              child: Column(
                children: <Widget>[
                  for (final Measurement m in period.reversed) _HistoryRow(measurement: m),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Вкладку «Сахар» показываем, только если есть глюкозные измерения или
  /// врач назначил порог по глюкозе.
  static bool _hasGlucose(PatientStore store) {
    if (store.plan.settingOf(MetricType.glucose) != null) return true;
    return store.history.any((Measurement m) => m.values.type == ReadingType.glucose);
  }
}

/// Переключатели периода и типа записей.
class _Controls extends StatelessWidget {
  const _Controls({
    required this.days,
    required this.type,
    required this.showGlucose,
    required this.onDays,
    required this.onType,
  });

  final int days;
  final ReadingType type;
  final bool showGlucose;
  final ValueChanged<int> onDays;
  final ValueChanged<ReadingType> onType;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SegmentedButton<ReadingType>(
            segments: <ButtonSegment<ReadingType>>[
              ButtonSegment<ReadingType>(
                value: ReadingType.bp,
                label: const Text('Давление'),
                icon: const Icon(Icons.favorite_rounded, size: 18),
              ),
              if (showGlucose)
                ButtonSegment<ReadingType>(
                  value: ReadingType.glucose,
                  label: const Text('Сахар'),
                  icon: const Icon(Icons.bloodtype_rounded, size: 18),
                ),
            ],
            selected: <ReadingType>{type},
            showSelectedIcon: false,
            onSelectionChanged: (Set<ReadingType> s) => onType(s.first),
          ),
          const SizedBox(height: 10),
          SegmentedButton<int>(
            segments: <ButtonSegment<int>>[
              for (final (int d, String label) in _periods)
                ButtonSegment<int>(value: d, label: Text(label)),
            ],
            selected: <int>{days},
            showSelectedIcon: false,
            onSelectionChanged: (Set<int> s) => onDays(s.first),
          ),
        ],
      );
}

/// График динамики с порогами врача и легендой.
class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.store,
    required this.days,
    required this.type,
    required this.period,
  });

  final PatientStore store;
  final int days;
  final ReadingType type;
  final List<Measurement> period;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final from = now.subtract(Duration(days: days));
    final List<ChartSeries> series;
    ThresholdRule? bands;
    double? target;
    if (type == ReadingType.bp) {
      series = <ChartSeries>[
        ChartSeries(
          label: 'САД',
          color: DpColors.bpLine,
          points: dailyPoints(period, (Measurement m) => m.values.systolic),
        ),
        ChartSeries(
          label: 'ДАД',
          color: DpColors.bpLine2,
          points: dailyPoints(period, (Measurement m) => m.values.diastolic),
        ),
      ];
      bands = store.plan.settingOf(MetricType.bpSystolic)?.rule;
      target = store.plan.settingOf(MetricType.bpSystolic)?.targetHigh;
    } else {
      series = <ChartSeries>[
        ChartSeries(
          label: 'Глюкоза',
          color: DpColors.gluLine,
          points: dailyPoints(period, (Measurement m) => m.values.glucose),
        ),
      ];
      bands = store.plan.settingOf(MetricType.glucose)?.rule;
      target = store.plan.settingOf(MetricType.glucose)?.targetHigh;
    }

    // Порогов может и не быть (врач ещё не назначил) — тогда без полос.
    if (bands != null && bands.isEmpty) bands = null;
    final chart = TrendChart(
      series: series,
      from: from,
      to: now,
      bands: bands,
      unit: type == ReadingType.bp ? 'мм рт. ст.' : 'ммоль/л',
      target: target,
      height: 200,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            chart,
            const SizedBox(height: 8),
            chart.legend(context),
          ],
        ),
      ),
    );
  }
}

/// Три показателя периода.
class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.type, required this.period, required this.days});

  final ReadingType type;
  final List<Measurement> period;
  final int days;

  @override
  Widget build(BuildContext context) {
    final daysWithEntries = <String>{
      for (final Measurement m in period)
        () {
          final t = m.takenAt.toLocal();
          return '${t.year}-${t.month}-${t.day}';
        }(),
    }.length;

    final green = period.where((Measurement m) => m.zone == Zone.green).length;
    final share = period.isEmpty ? 0.0 : green / period.length;

    final metric = type == ReadingType.bp ? MetricType.bpSystolic : MetricType.glucose;
    final avg = ZoneEngine.instance.averageOf(metric, period.map((Measurement m) => m.values));

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Expanded(
          child: StatCard(
            label: 'дней с записями',
            value: '$daysWithEntries',
            note: 'из $days',
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: StatCard(
            label: 'в границах врача',
            value: period.isEmpty ? '—' : fmtPct(share),
            note: '$green из ${period.length}',
            color: Zone.green.fg,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: StatCard(
            label: type == ReadingType.bp ? 'среднее САД' : 'средняя глюкоза',
            value: formatValue(metric, avg),
            note: metric.unit,
          ),
        ),
      ],
    );
  }
}

/// Метка «эта запись пока только на устройстве».
class _OfflineChip extends StatelessWidget {
  const _OfflineChip();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: DpColors.amberSoft,
          borderRadius: BorderRadius.circular(6),
        ),
        child: const Text(
          'офлайн',
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: DpColors.amber),
        ),
      );
}

/// Строка списка: дата, значение, зона, признак офлайна и граница.
class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.measurement});

  final Measurement measurement;

  @override
  Widget build(BuildContext context) {
    final m = measurement;
    final offline = !m.synced || m.source == 'offline';
    final exceedance = m.exceedances.isNotEmpty ? m.exceedances.first : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: 96,
                child: Text(
                  fmtDateTime(m.takenAt.toLocal()),
                  style: const TextStyle(fontSize: 12.5, color: DpColors.muted),
                ),
              ),
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(
                      m.values.withPulse,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: DpColors.ink,
                      ),
                    ),
                    if (offline) const _OfflineChip(),
                    ZoneBadge(m.zone, compact: true),
                  ],
                ),
              ),
            ],
          ),
          if (exceedance != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 96),
              child: Text(
                '${exceedance.metric.short} ${exceedance.valueText} · '
                'граница ${exceedance.boundText} ${exceedance.metric.unit}',
                style: const TextStyle(fontSize: 11.5, color: DpColors.muted),
              ),
            ),
          if (m.values.contextId != null)
            Padding(
              padding: const EdgeInsets.only(top: 2, left: 96),
              child: Text(
                ReadingContext.labelOf(m.values.type, m.values.contextId) ?? '',
                style: const TextStyle(fontSize: 11.5, color: DpColors.muted),
              ),
            ),
        ],
      ),
    );
  }
}
