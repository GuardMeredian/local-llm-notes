/// KPI отделения — экран роли «curator».
///
/// Три метрики заказчика крупно, операционные показатели обзвона и три
/// дневных графика. Все числа приходят с сервера уже посчитанными; экран
/// их показывает и объясняет, как читать.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';

import '../../core/launch_url.dart';
import '../../core/theme.dart';
import '../../state/stores.dart';
import '../../widgets/common.dart';
import '../../widgets/trend_chart.dart';

class KpiScreen extends StatelessWidget {
  const KpiScreen({super.key});

  // ------------------------------------------------------- чтение KPI

  static double _num(Map<String, Object?> kpi, String key) {
    final Object? v = kpi[key];
    return v is num ? v.toDouble() : 0;
  }

  static int _int(Map<String, Object?> kpi, String key) => _num(kpi, key).round();

  /// Дневной ряд из `List<Map>` с ключами 'day' (ISO) и 'value'.
  static List<ChartPoint> _points(Object? raw, {double scale = 1, bool skipZero = false}) {
    if (raw is! List) return const <ChartPoint>[];
    final List<ChartPoint> points = <ChartPoint>[];
    for (final Object? item in raw) {
      if (item is! Map) continue;
      final Object? day = item['day'];
      final Object? value = item['value'];
      if (day is! String || value is! num) continue;
      final DateTime? at = DateTime.tryParse(day);
      if (at == null) continue;
      final double v = value.toDouble() * scale;
      if (skipZero && v == 0) continue; // пустой день не «падение до нуля»
      points.add(ChartPoint(at, v));
    }
    points.sort((ChartPoint a, ChartPoint b) => a.at.compareTo(b.at));
    return points;
  }

  @override
  Widget build(BuildContext context) {
    final CuratorStore store = CuratorScope.of(context);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 66,
        titleSpacing: 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Text('KPI отделения'),
            const SizedBox(height: 2),
            ListenableBuilder(
              listenable: store,
              builder: (BuildContext context, Widget? _) => Text(
                _metaLine(store),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: DpColors.muted),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(tooltip: 'Обновить', onPressed: store.refresh, icon: const Icon(Icons.sync_rounded)),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (BuildContext context, Widget? _) => _body(context, store),
      ),
    );
  }

  static String _metaLine(CuratorStore store) {
    final int days = store.kpi.isEmpty ? 30 : _int(store.kpi, 'period_days');
    final DateTime? at = store.lastUpdateAt;
    final String updated = at == null ? 'ожидание данных' : 'обновлено ${relTime(at, DateTime.now())}';
    if (store.kpi.isEmpty) return 'период $days дн. · $updated';
    return 'период $days дн. · ${store.patients.length} пациентов · $updated';
  }

  Widget _body(BuildContext context, CuratorStore store) {
    if (store.error != null && store.kpi.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(2),
        child: ErrorPanel(message: store.error!, onRetry: () => store.refresh()),
      );
    }
    if (store.kpi.isEmpty) {
      if (store.loading) {
        return const Padding(
          padding: EdgeInsets.all(28),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return EmptyState(
        title: 'KPI ещё не загружены',
        message: 'Нажмите «Обновить» — показатели считаются на сервере за последние 30 дней',
        icon: Icons.insights_outlined,
        action: FilledButton(onPressed: () => store.refresh(), child: const Text('Обновить')),
      );
    }

    final Map<String, Object?> kpi = store.kpi;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
      children: <Widget>[
        if (store.error != null) ErrorPanel(message: store.error!, onRetry: () => store.refresh()),
        _orderKpiRow(context, kpi),
        const SectionHeader(
          'Нагрузка куратора и качество обзвона',
          subtitle: 'Скорость реакции на красный сигнал и надёжность сбора данных',
        ),
        _opsWrap(context, kpi),
        const SectionHeader(
          'Динамика за период',
          subtitle: 'По дням: сколько было красных сигналов, как шёл дневник, среднее САД',
        ),
        _chartsRow(context, kpi),
        const SizedBox(height: 18),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () => launchInNewTab(store.cohortReportUrl(days: 30)),
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 19),
            label: const Text('Сводка по когорте (PDF)'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          ),
        ),
        const SizedBox(height: 16),
        const DisclaimerNote(
          text: 'Метрики описательные: они показывают, как идёт наблюдение. '
              'Диагнозы и назначения приложение не формирует.',
        ),
      ],
    );
  }

  // ------------------------------------------------- три метрики заказчика

  Widget _orderKpiRow(BuildContext context, Map<String, Object?> kpi) {
    final List<Widget> cards = <Widget>[
      StatCard(
        label: 'Приверженность наблюдению',
        value: fmtPct(_num(kpi, 'adherence_avg')),
        note: 'ведут дневник регулярно: ${fmtPct(_num(kpi, 'regular_record_keepers'))} пациентов',
      ),
      StatCard(
        label: 'Достигли целевых значений врача',
        value: fmtPct(_num(kpi, 'at_target_share')),
        note: '${_int(kpi, 'at_target_count')} из ${_int(kpi, 'patients_total')}',
      ),
      _smpCard(kpi),
    ];
    if (!isWide(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final Widget c in cards)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: c),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (int i = 0; i < cards.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 12),
          Expanded(child: cards[i]),
        ],
      ],
    );
  }

  /// Вызовы СМП по профилю: снижение — хорошо, рост — тревожен.
  Widget _smpCard(Map<String, Object?> kpi) {
    final double delta = _num(kpi, 'smp_delta');
    final Color color = delta < 0 ? DpColors.green : (delta > 0 ? DpColors.red : DpColors.ink);
    final IconData arrow = delta < 0
        ? Icons.trending_down_rounded
        : (delta > 0 ? Icons.trending_up_rounded : Icons.trending_flat_rounded);
    return StatCard(
      label: 'Вызовы СМП по профилю',
      value: '${_int(kpi, 'smp_calls_30d')}',
      color: color,
      note: 'за предыдущие 30 дней — ${_int(kpi, 'smp_calls_prev_30d')}',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(arrow, size: 18, color: color),
          const SizedBox(width: 4),
          Text(
            delta == 0 ? 'без изменений' : fmtPct(delta.abs()),
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: color),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------- операционные показатели

  Widget _opsWrap(BuildContext context, Map<String, Object?> kpi) {
    final double withinSla = _num(kpi, 'call_within_sla_share');
    final int overdue = _int(kpi, 'overdue_alerts');
    final List<Widget> cards = <Widget>[
      StatCard(
        label: 'Красных сигналов за период',
        value: '${_int(kpi, 'red_alerts')}',
        note: 'жёлтых: ${_int(kpi, 'yellow_alerts')} · открыто сейчас: ${_int(kpi, 'open_red_alerts')}',
      ),
      StatCard(
        label: 'На 100 пациенто-дней',
        value: fmtNum(_num(kpi, 'red_per_100_patient_days'), decimals: 2),
        note: 'красных сигналов на 100 дней наблюдения',
      ),
      StatCard(
        label: 'Медиана времени до звонка',
        value: '${fmtNum(_num(kpi, 'median_call_minutes'), decimals: 0)} мин',
        note: 'от создания сигнала до первого набора',
      ),
      StatCard(
        label: 'В SLA ≤ 60 мин',
        value: fmtPct(withinSla),
        note: 'красных обзвонено вовремя',
        color: withinSla >= 0.9 ? DpColors.green : DpColors.amber,
      ),
      StatCard(
        label: 'Просрочено сейчас',
        value: '$overdue',
        note: 'ждут звонка дольше SLA',
        color: overdue > 0 ? DpColors.red : null,
      ),
      StatCard(
        label: 'Из офлайн-очередей',
        value: fmtPct(_num(kpi, 'offline_share')),
        note: 'записей, пришедших позже измерения',
      ),
    ];
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: <Widget>[
        for (final Widget c in cards)
          SizedBox(width: isWide(context) ? 232 : 250, child: c),
      ],
    );
  }

  // ------------------------------------------------------------ графики

  Widget _chartsRow(BuildContext context, Map<String, Object?> kpi) {
    final List<Widget> charts = <Widget>[
      _chartCard(
        context,
        title: 'Красные сигналы по дням',
        seriesLabel: 'красные',
        color: DpColors.red,
        raw: kpi['alerts_by_day'],
        note: 'Сколько значений в сутки выходило за красные границы врача.',
      ),
      _chartCard(
        context,
        title: 'Приверженность по дням',
        seriesLabel: 'вели дневник, %',
        color: DpColors.seed,
        raw: kpi['adherence_by_day'],
        unit: '%',
        scale: 100,
        note: 'Доля пациентов, внёсших запись в этот день.',
      ),
      _chartCard(
        context,
        title: 'Среднее САД по дням',
        seriesLabel: 'САД, мм рт. ст.',
        color: DpColors.bpLine,
        raw: kpi['avg_systolic_by_day'],
        unit: 'мм рт. ст.',
        skipZero: true,
        note: 'Среднее систолическое по всем записям дня; пустые дни не показаны.',
      ),
    ];
    if (!isWide(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final Widget c in charts)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: c),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (int i = 0; i < charts.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: 12),
          Expanded(child: charts[i]),
        ],
      ],
    );
  }

  /// Карточка одного дневного ряда: заголовок, график, легенда, пояснение.
  Widget _chartCard(
    BuildContext context, {
    required String title,
    required String seriesLabel,
    required Color color,
    required Object? raw,
    required String note,
    String? unit,
    double scale = 1,
    bool skipZero = false,
  }) {
    final List<ChartPoint> points = _points(raw, scale: scale, skipZero: skipZero);
    final TrendChart? chart = points.isEmpty
        ? null
        : TrendChart(
            series: <ChartSeries>[
              ChartSeries(label: seriesLabel, color: color, points: points),
            ],
            from: points.first.at, // первый день ряда
            to: points.last.at, // последний день ряда
            unit: unit,
            height: 170,
          );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: DpColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: DpColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: DpColors.ink),
          ),
          const SizedBox(height: 4),
          if (chart == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Text(
                'Данных за период нет',
                style: TextStyle(fontSize: 13, color: DpColors.muted),
              ),
            )
          else ...<Widget>[
            chart,
            const SizedBox(height: 6),
            chart.legend(context),
            const SizedBox(height: 6),
            Text(
              note,
              style: const TextStyle(fontSize: 11.5, color: DpColors.muted, height: 1.35),
            ),
          ],
        ],
      ),
    );
  }
}
