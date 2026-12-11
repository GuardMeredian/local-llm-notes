/// Пациент и пороги — экран роли «doctor».
///
/// Это единственное место в продукте, где задаются правила: врач назначает
/// границы и целевые значения, а приложение дальше только сравнивает записи
/// дневника с ними и информирует куратора. Здесь нет диагнозов, дозировок
/// и рекомендаций по лечению.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../state/stores.dart';
import '../../widgets/common.dart';
import '../../widgets/trend_chart.dart';

/// Граница или цель, которую правят в черновике.
enum _Field {
  critLow,
  warnLow,
  warnHigh,
  critHigh,
  targetLow,
  targetHigh,
}

class DoctorPatientScreen extends StatefulWidget {
  const DoctorPatientScreen({required this.patientId, super.key});

  final String patientId;

  @override
  State<DoctorPatientScreen> createState() => _DoctorPatientScreenState();
}

class _DoctorPatientScreenState extends State<DoctorPatientScreen> {
  late final DoctorStore _store;

  /// Черновик плана врача: правим его локально, на сервер уходит одной кнопкой.
  ThresholdPlan _draft = ThresholdPlan.empty;

  /// Для какого пациента черновик уже заполнен из стора.
  String? _seededFor;

  final TextEditingController _comment = TextEditingController();

  /// Сколько глюкозных записей показывать вторым графиком.
  static const int _minGlucosePoints = 5;

  @override
  void initState() {
    super.initState();
    _store = DoctorScope.of(context);
    if (_store.patient?.id == widget.patientId) {
      _seed(_store.plan);
    } else {
      _store.open(widget.patientId);
    }
    _store.addListener(_onStore);
  }

  @override
  void didUpdateWidget(covariant DoctorPatientScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.patientId == widget.patientId) return;
    _seededFor = null;
    if (_store.patient?.id == widget.patientId) {
      _seed(_store.plan);
    } else {
      _store.open(widget.patientId);
    }
  }

  @override
  void dispose() {
    _store.removeListener(_onStore);
    _comment.dispose();
    super.dispose();
  }

  void _onStore() {
    if (_seededFor != widget.patientId && _store.patient?.id == widget.patientId) {
      _seed(_store.plan);
    }
    if (mounted) setState(() {});
  }

  void _seed(ThresholdPlan plan) {
    _seededFor = widget.patientId;
    _draft = plan;
    _comment.text = plan.comment ?? '';
  }

  // ------------------------------------------------------- правки черновика

  void _mutate(ThresholdPlan next) => setState(() => _draft = next);

  ThresholdPlan _withSettings(List<MetricSetting> settings) => _draft.withSettings(settings);

  void _setField(MetricType metric, _Field field, double? value) {
    final MetricSetting? cur = _draft.settingOf(metric);
    if (cur == null) return;
    final ThresholdRule r = cur.rule;
    final MetricSetting next = switch (field) {
      _Field.critLow => _withRule(
          cur,
          ThresholdRule(critLow: value, warnLow: r.warnLow, warnHigh: r.warnHigh, critHigh: r.critHigh),
        ),
      _Field.warnLow => _withRule(
          cur,
          ThresholdRule(critLow: r.critLow, warnLow: value, warnHigh: r.warnHigh, critHigh: r.critHigh),
        ),
      _Field.warnHigh => _withRule(
          cur,
          ThresholdRule(critLow: r.critLow, warnLow: r.warnLow, warnHigh: value, critHigh: r.critHigh),
        ),
      _Field.critHigh => _withRule(
          cur,
          ThresholdRule(critLow: r.critLow, warnLow: r.warnLow, warnHigh: r.warnHigh, critHigh: value),
        ),
      _Field.targetLow => MetricSetting(
          metric: metric,
          rule: r,
          targetLow: value,
          targetHigh: cur.targetHigh,
          enabled: cur.enabled,
        ),
      _Field.targetHigh => MetricSetting(
          metric: metric,
          rule: r,
          targetLow: cur.targetLow,
          targetHigh: value,
          enabled: cur.enabled,
        ),
    };
    _mutate(_withSettings(_replaced(metric, next)));
  }

  static MetricSetting _withRule(MetricSetting s, ThresholdRule rule) => MetricSetting(
        metric: s.metric,
        rule: rule,
        targetLow: s.targetLow,
        targetHigh: s.targetHigh,
        enabled: s.enabled,
      );

  List<MetricSetting> _replaced(MetricType metric, MetricSetting next) => <MetricSetting>[
        for (final MetricSetting s in _draft.settings)
          if (s.metric == metric) next else s,
      ];

  void _setEnabled(MetricType metric, bool enabled) {
    final MetricSetting? cur = _draft.settingOf(metric);
    if (cur == null) return;
    _mutate(_withSettings(_replaced(metric, cur.copyWith(enabled: enabled))));
  }

  /// Типовой пресет, из которого берём границы при добавлении метрики.
  static ThresholdPreset _presetFor(MetricType metric) =>
      metric == MetricType.glucose ? ThresholdPreset.diabetes : ThresholdPreset.hypertension;

  void _addMetric(MetricType metric) {
    final MetricSetting? src = ZoneEngine.presetPlan(_presetFor(metric)).settingOf(metric);
    if (src == null) return;
    _mutate(_withSettings(<MetricSetting>[..._draft.settings, src]));
  }

  void _removeMetric(MetricType metric) {
    _mutate(_withSettings(
      _draft.settings.where((MetricSetting s) => s.metric != metric).toList(),
    ));
  }

  /// Пресет подставляет типовые границы, комментарий врача сохраняем.
  void _applyPreset(ThresholdPreset preset) {
    final ThresholdPlan base = ZoneEngine.presetPlan(preset);
    _mutate(ThresholdPlan(
      settings: base.settings,
      preset: preset,
      updatedByName: _draft.updatedByName,
      comment: _draft.comment,
    ));
  }

  void _setComment(String text) {
    _mutate(ThresholdPlan(
      settings: _draft.settings,
      preset: _draft.preset,
      updatedAt: _draft.updatedAt,
      updatedByName: _draft.updatedByName,
      comment: text.trim().isEmpty ? null : text,
    ));
  }

  // ------------------------------------------------------------ проверка

  static String _key(MetricType metric, _Field field) => '${metric.name}:${field.name}';

  /// Локальная проверка порядка границ — та же логика, что на сервере.
  /// Источник истины всё равно сервер: он вернёт русское сообщение.
  Set<String> _localErrors() {
    final Set<String> bad = <String>{};
    for (final MetricSetting s in _draft.settings) {
      if (!s.enabled) continue;
      final ThresholdRule r = s.rule;
      final double? cl = r.critLow;
      final double? wl = r.warnLow;
      final double? wh = r.warnHigh;
      final double? ch = r.critHigh;
      if (cl != null && wl != null && wl < cl) {
        bad.add(_key(s.metric, _Field.critLow));
        bad.add(_key(s.metric, _Field.warnLow));
      }
      if (wl != null && wh != null && wh < wl) {
        bad.add(_key(s.metric, _Field.warnLow));
        bad.add(_key(s.metric, _Field.warnHigh));
      }
      if (wh != null && ch != null && ch < wh) {
        bad.add(_key(s.metric, _Field.warnHigh));
        bad.add(_key(s.metric, _Field.critHigh));
      }
      final double? tl = s.targetLow;
      final double? th = s.targetHigh;
      if (tl != null && th != null && th < tl) {
        bad.add(_key(s.metric, _Field.targetLow));
        bad.add(_key(s.metric, _Field.targetHigh));
      }
    }
    return bad;
  }

  Future<void> _save() async {
    if (_localErrors().isNotEmpty) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Проверьте порядок границ: красные должны быть крайними, '
              'жёлтые — ближе к цели.'),
        ),
      );
      return;
    }
    final bool ok = await _store.savePlan(_draft);
    if (!mounted) return;
    if (ok) {
      // Сервер вернул план с отметкой и подписью врача — берём его как основу
      // для дальнейших правок: серверный ответ точнее локального черновика.
      setState(() => _seed(_store.plan));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_store.savedInfo ?? 'Пороги сохранены.')),
      );
    }
  }

  // ---------------------------------------------------------------- kpi

  double _kpiNum(String key, {double fallback = 0}) {
    final Object? v = _store.kpi[key];
    return v is num ? v.toDouble() : fallback;
  }

  double? _kpiOpt(String key) {
    final Object? v = _store.kpi[key];
    return v is num ? v.toDouble() : null;
  }

  String get _avgBpText {
    final double? sad = _kpiOpt('avg_systolic');
    if (sad == null) return 'нет данных';
    final double? dad = _kpiOpt('avg_diastolic');
    final String s = formatValue(MetricType.bpSystolic, sad);
    return dad == null ? s : '$s/${formatValue(MetricType.bpDiastolic, dad)}';
  }

  @override
  Widget build(BuildContext context) {
    final DoctorStore store = _store;
    final Patient? patient = store.patient;
    final bool loaded = patient != null && patient.id == widget.patientId;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'К списку пациентов',
          onPressed: () => context.go('/doctor/patients'),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        titleSpacing: 0,
        title: Text(loaded ? patient.shortFio : 'Пациент и пороги'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Обновить данные',
            onPressed: () => store.open(widget.patientId),
            icon: const Icon(Icons.sync_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(child: loaded ? _content(store, patient) : _placeholder(store)),
          _footer(store, loaded),
        ],
      ),
    );
  }

  Widget _placeholder(DoctorStore store) {
    if (store.loading) {
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (store.error != null) {
      return SingleChildScrollView(
        child: ErrorPanel(message: store.error!, onRetry: () => store.open(widget.patientId)),
      );
    }
    return EmptyState(
      title: 'Карточка пациента не загружена',
      message: 'Проверьте связь и загрузите данные ещё раз.',
      icon: Icons.person_off_outlined,
      action: FilledButton(
        onPressed: () => store.open(widget.patientId),
        child: const Text('Загрузить'),
      ),
    );
  }

  // ------------------------------------------------------------- контент

  Widget _content(DoctorStore store, Patient patient) {
    final int gluCount =
        store.measurements.where((Measurement m) => m.values.glucose != null).length;
    final List<Widget> overview = <Widget>[
      _HeaderCard(patient: patient),
      const SectionHeader(
        'Показатели наблюдения',
        subtitle: 'Как пациент ведёт дневник и как его значения выглядят на фоне текущих порогов',
      ),
      _kpiCards(),
      const SectionHeader(
        'Динамика за 30 дней',
        subtitle: 'Полосы на графике — границы из черновика: правьте порог и полосы сдвигаются',
      ),
      _bpChart(store),
      if (gluCount >= _minGlucosePoints) ...<Widget>[
        const SizedBox(height: 12),
        _glucoseChart(store),
      ],
    ];
    final List<Widget> editor = <Widget>[
      const SectionHeader(
        'Пороги и целевые значения',
        subtitle: 'Единственная настройка в приложении: вы задаёте границы, по которым системе '
            'разрешено поднимать сигнал куратору',
      ),
      _presetBar(),
      const SizedBox(height: 12),
      for (final MetricType metric in MetricType.thresholded)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _metricBlock(metric),
        ),
      const SectionHeader(
        'Комментарий врача',
        subtitle: 'Текст виден куратору в карточке пациента и в PDF-отчёте',
      ),
      TextField(
        controller: _comment,
        minLines: 3,
        maxLines: 6,
        textInputAction: TextInputAction.newline,
        onChanged: _setComment,
        decoration: const InputDecoration(
          hintText: 'Например: верхнюю границу САД держим до конца сезона отопления',
          fillColor: DpColors.surface,
        ),
      ),
      const SizedBox(height: 16),
      const DisclaimerNote(
        text: 'Приложение не диагностирует и не назначает лечение: оно сравнивает значения '
            'пациента с границами, которые установил врач, и информирует куратора.',
      ),
      const SizedBox(height: 8),
    ];
    if (!isWide(context)) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
        children: <Widget>[...overview, ...editor],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          flex: 5,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 20),
            children: overview,
          ),
        ),
        Expanded(
          flex: 6,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(8, 12, 14, 20),
            children: editor,
          ),
        ),
      ],
    );
  }

  Widget _kpiCards() {
    final int daysWithEntry = _kpiNum('days_with_entry').round();
    final int periodDays = _kpiNum('period_days').round();
    final int redEvents = _kpiNum('red_events').round();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        const double gap = 10;
        final int cols = c.maxWidth >= 640 ? 4 : 2;
        final double w = (c.maxWidth - (cols - 1) * gap) / cols;
        final List<Widget> cards = <Widget>[
          StatCard(
            label: 'Приверженность',
            value: fmtPct(_kpiNum('adherence')),
            note: '$daysWithEntry из $periodDays дн. с записью',
          ),
          StatCard(
            label: 'В границах врача',
            value: fmtPct(_kpiNum('green_share')),
            note: 'доля записей в зелёной зоне',
          ),
          StatCard(label: 'Среднее АД', value: _avgBpText, note: 'среднее за период'),
          StatCard(
            label: 'Красных сигналов',
            value: '$redEvents',
            color: redEvents > 0 ? DpColors.red : null,
            note: 'за период наблюдения',
          ),
        ];
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: <Widget>[
            for (final Widget card in cards) SizedBox(width: w, child: card),
          ],
        );
      },
    );
  }

  DateTimeRange get _window {
    final DateTime to = DateTime.now();
    return DateTimeRange(start: to.subtract(const Duration(days: 30)), end: to);
  }

  Widget _chartCard({
    required String title,
    required TrendChart chart,
    String? hint,
  }) =>
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                title,
                style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: DpColors.ink),
              ),
              if (hint != null) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  hint,
                  style: const TextStyle(fontSize: 11.5, color: DpColors.muted, height: 1.3),
                ),
              ],
              const SizedBox(height: 10),
              chart,
              const SizedBox(height: 8),
              chart.legend(context),
            ],
          ),
        ),
      );

  Widget _bpChart(DoctorStore store) {
    final DateTimeRange w = _window;
    final MetricSetting? sad = _draft.settingOf(MetricType.bpSystolic);
    final List<ChartSeries> series = <ChartSeries>[
      ChartSeries(
        label: 'САД',
        color: DpColors.bpLine,
        points: dailyPoints(
          store.measurements,
          (Measurement m) => m.values.systolic,
          from: w.start,
          to: w.end,
        ),
      ),
      ChartSeries(
        label: 'ДАД',
        color: DpColors.bpLine2,
        points: dailyPoints(
          store.measurements,
          (Measurement m) => m.values.diastolic,
          from: w.start,
          to: w.end,
        ),
      ),
    ];
    final TrendChart chart = TrendChart(
      series: series,
      from: w.start,
      to: w.end,
      bands: sad?.rule,
      target: sad?.targetHigh,
      unit: 'мм рт. ст.',
      height: 190,
    );
    final bool empty = series.every((ChartSeries s) => s.points.isEmpty);
    return _chartCard(
      title: 'САД и ДАД',
      hint: empty
          ? 'за 30 дней записей давления не было'
          : sad == null
              ? 'САД пока не контролируется: пороги добавьте в редакторе ниже'
              : _targetHint(sad),
      chart: chart,
    );
  }

  /// Подпись цели врача под графиком — по обоим краям коридора или по одному.
  static String _targetHint(MetricSetting s) {
    final double? lo = s.targetLow;
    final double? hi = s.targetHigh;
    if (lo != null && hi != null) {
      return 'цель врача ${trimNum(lo)}–${trimNum(hi)} ${s.metric.unit} · полосы — границы сигнала';
    }
    if (hi != null) return 'цель врача — не выше ${trimNum(hi)} ${s.metric.unit}';
    if (lo != null) return 'цель врача — не ниже ${trimNum(lo)} ${s.metric.unit}';
    return 'целевое значение не задано · полосы — границы сигнала';
  }

  Widget _glucoseChart(DoctorStore store) {
    final DateTimeRange w = _window;
    final MetricSetting? glu = _draft.settingOf(MetricType.glucose);
    final List<ChartSeries> series = <ChartSeries>[
      ChartSeries(
        label: 'Глюкоза',
        color: DpColors.gluLine,
        points: dailyPoints(
          store.measurements,
          (Measurement m) => m.values.glucose,
          from: w.start,
          to: w.end,
        ),
      ),
    ];
    final TrendChart chart = TrendChart(
      series: series,
      from: w.start,
      to: w.end,
      bands: glu?.rule,
      target: glu?.targetHigh,
      unit: 'ммоль/л',
      height: 140,
    );
    return _chartCard(
      title: 'Глюкоза',
      hint: glu == null ? 'глюкоза не контролируется: пороги добавьте ниже' : _targetHint(glu),
      chart: chart,
    );
  }

  // ------------------------------------------------------ редактор порогов

  Widget _presetBar() {
    final String doctor = _draft.updatedByName ?? '—';
    final DateTime? at = _draft.updatedAt;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Готовые наборы границ: ${_draft.preset.label}',
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: DpColors.ink),
            ),
            const SizedBox(height: 3),
            Text(
              at == null
                  ? 'пороги ещё не сохранялись · подписал: $doctor'
                  : 'последнее сохранение: ${fmtDateNum(at.toLocal())} · $doctor',
              style: const TextStyle(fontSize: 11.5, color: DpColors.muted, height: 1.3),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final ThresholdPreset preset in ThresholdPreset.values)
                  if (preset == _draft.preset)
                    FilledButton(
                      onPressed: () => _applyPreset(preset),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        textStyle: const TextStyle(fontSize: 13.5),
                      ),
                      child: Text(preset.label),
                    )
                  else
                    OutlinedButton(
                      onPressed: () => _applyPreset(preset),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        textStyle: const TextStyle(fontSize: 13.5),
                      ),
                      child: Text(preset.label),
                    ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Подстановка заменяет все границы в черновике — сохранится только по кнопке внизу.',
              style: TextStyle(fontSize: 11.5, color: DpColors.muted, height: 1.3),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metricBlock(MetricType metric) {
    final MetricSetting? setting = _draft.settingOf(metric);
    if (setting == null) {
      return _NotControlledCard(metric: metric, onAdd: () => _addMetric(metric));
    }
    final MetricSetting s = setting;
    final Set<String> bad = _localErrors();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${metric.short} · ${metric.unit}',
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: DpColors.ink,
                    ),
                  ),
                ),
                const Text(
                  'контролировать',
                  style: TextStyle(fontSize: 12, color: DpColors.muted),
                ),
                Switch(
                  value: s.enabled,
                  onChanged: (bool v) => _setEnabled(metric, v),
                ),
              ],
            ),
            if (!s.enabled)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: Text(
                  'метрика выключена: по ней не будет ни сигналов, ни оценки «в границах»',
                  style: TextStyle(fontSize: 11.5, color: DpColors.amber, height: 1.3),
                ),
              ),
            Opacity(
              opacity: s.enabled ? 1 : 0.55,
              child: _fieldsGrid(metric, s, bad),
            ),
            const SizedBox(height: 12),
            _ZoneScale(rule: s.rule),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    s.rule.scaleText,
                    style: const TextStyle(fontSize: 11.5, color: DpColors.muted, height: 1.3),
                  ),
                ),
                TextButton(
                  onPressed: () => _removeMetric(metric),
                  child: const Text('Убрать метрику'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _fieldsGrid(MetricType metric, MetricSetting s, Set<String> bad) => LayoutBuilder(
        builder: (BuildContext context, BoxConstraints c) {
          const double gap = 10;
          final int cols = c.maxWidth >= 640 ? 3 : 2;
          final double w = (c.maxWidth - (cols - 1) * gap) / cols;
          final List<Widget> fields = <Widget>[
            _NumField(
              label: 'красное ниже',
              metric: metric,
              value: s.rule.critLow,
              error: bad.contains(_key(metric, _Field.critLow)),
              onChanged: (double? v) => _setField(metric, _Field.critLow, v),
            ),
            _NumField(
              label: 'наблюдение ниже',
              metric: metric,
              value: s.rule.warnLow,
              error: bad.contains(_key(metric, _Field.warnLow)),
              onChanged: (double? v) => _setField(metric, _Field.warnLow, v),
            ),
            _NumField(
              label: 'наблюдение выше',
              metric: metric,
              value: s.rule.warnHigh,
              error: bad.contains(_key(metric, _Field.warnHigh)),
              onChanged: (double? v) => _setField(metric, _Field.warnHigh, v),
            ),
            _NumField(
              label: 'красное выше',
              metric: metric,
              value: s.rule.critHigh,
              error: bad.contains(_key(metric, _Field.critHigh)),
              onChanged: (double? v) => _setField(metric, _Field.critHigh, v),
            ),
            _NumField(
              label: 'цель от',
              metric: metric,
              value: s.targetLow,
              error: bad.contains(_key(metric, _Field.targetLow)),
              onChanged: (double? v) => _setField(metric, _Field.targetLow, v),
            ),
            _NumField(
              label: 'цель до',
              metric: metric,
              value: s.targetHigh,
              error: bad.contains(_key(metric, _Field.targetHigh)),
              onChanged: (double? v) => _setField(metric, _Field.targetHigh, v),
            ),
          ];
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: <Widget>[
              for (final Widget f in fields) SizedBox(width: w, child: f),
            ],
          );
        },
      );

  // --------------------------------------------------------- нижняя панель

  Widget _footer(DoctorStore store, bool loaded) => Material(
        color: DpColors.card,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: DpColors.line)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (loaded && store.error != null) ...<Widget>[
                ErrorPanel(message: store.error!),
                const SizedBox(height: 6),
              ],
              if (loaded && store.savedInfo != null) ...<Widget>[
                _SavedPanel(text: store.savedInfo!),
                const SizedBox(height: 6),
              ],
              const Text(
                'Новые пороги действуют с момента сохранения. Уже внесённые значения не '
                'пересчитываются, а сигналы пойдут по новым границам. Изменение порогов — '
                'зона ответственности врача.',
                style: TextStyle(fontSize: 11.5, color: DpColors.muted, height: 1.35),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: (store.saving || !loaded) ? null : _save,
                child: store.saving
                    ? const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          ),
                          SizedBox(width: 10),
                          Text('Сохраняем…'),
                        ],
                      )
                    : const Text('Сохранить пороги'),
              ),
            ],
          ),
        ),
      );
}

/// Панель «успешно сохранено» — текст уже сформулирован стором.
class _SavedPanel extends StatelessWidget {
  const _SavedPanel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: DpColors.greenSoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: DpColors.green.withValues(alpha: 0.3)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Icon(Icons.check_circle_outline_rounded, size: 18, color: DpColors.green),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(fontSize: 12.5, color: DpColors.green, height: 1.35),
              ),
            ),
          ],
        ),
      );
}

/// Метрика без порогов: объясняем, что это значит, и предлагаем добавить.
class _NotControlledCard extends StatelessWidget {
  const _NotControlledCard({required this.metric, required this.onAdd});

  final MetricType metric;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Card(
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints c) {
            final List<Widget> text = <Widget>[
              Text(
                '${metric.short} · ${metric.unit}',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: DpColors.ink,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'не контролируется: границ нет, сигналов по этой метрике не будет',
                style: TextStyle(fontSize: 12.5, color: DpColors.muted, height: 1.35),
              ),
            ];
            final Widget button = OutlinedButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Добавить'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
                textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            );
            return Padding(
              padding: const EdgeInsets.all(14),
              child: c.maxWidth >= 460
                  ? Row(
                      children: <Widget>[
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: text)),
                        const SizedBox(width: 12),
                        button,
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        ...text,
                        const SizedBox(height: 10),
                        Align(alignment: Alignment.centerLeft, child: button),
                      ],
                    ),
            );
          },
        ),
      );
}

/// Пять участков шкалы: красное / наблюдение / в границах / наблюдение / красное.
class _ZoneScale extends StatelessWidget {
  const _ZoneScale({required this.rule});

  final ThresholdRule rule;

  static const List<Zone> _zones = <Zone>[
    Zone.red,
    Zone.yellow,
    Zone.green,
    Zone.yellow,
    Zone.red,
  ];

  @override
  Widget build(BuildContext context) {
    final List<String> labels = <String>[
      if (rule.critLow != null) '≤ ${trimNum(rule.critLow!)}' else '—',
      if (rule.warnLow != null) '≤ ${trimNum(rule.warnLow!)}' else '—',
      'в границах',
      if (rule.warnHigh != null) '≥ ${trimNum(rule.warnHigh!)}' else '—',
      if (rule.critHigh != null) '≥ ${trimNum(rule.critHigh!)}' else '—',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            for (final Zone z in _zones)
              Expanded(
                child: Container(
                  height: 12,
                  margin: const EdgeInsets.only(right: 2),
                  decoration: BoxDecoration(
                    color: z.bg,
                    border: Border.all(color: z.fg.withValues(alpha: 0.35)),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (final String label in labels)
              Expanded(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 10.5, color: DpColors.muted, height: 1.2),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Числовое поле границы. Своё состояние держит затем, чтобы не спорить
/// с курсором врача при вводе и при этом подхватывать значения пресета.
class _NumField extends StatefulWidget {
  const _NumField({
    required this.label,
    required this.metric,
    required this.value,
    required this.onChanged,
    this.error = false,
  });

  final String label;
  final MetricType metric;
  final double? value;
  final bool error;
  final void Function(double? value) onChanged;

  @override
  State<_NumField> createState() => _NumFieldState();
}

class _NumFieldState extends State<_NumField> {
  late final TextEditingController _field;
  late final FocusNode _focus;

  static String _textOf(double? value) => value == null ? '' : trimNum(value);

  static double? _parse(String raw) {
    final String t = raw.trim().replaceAll(',', '.');
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  @override
  void initState() {
    super.initState();
    _field = TextEditingController(text: _textOf(widget.value));
    _focus = FocusNode();
  }

  @override
  void didUpdateWidget(covariant _NumField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_focus.hasFocus) return;
    if (_parse(_field.text) != widget.value) {
      final String text = _textOf(widget.value);
      _field.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
  }

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String raw) {
    if (raw.trim().isEmpty) {
      widget.onChanged(null);
      return;
    }
    final double? parsed = _parse(raw);
    if (parsed != null) widget.onChanged(parsed);
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _field,
        focusNode: _focus,
        maxLines: 1,
        keyboardType: TextInputType.numberWithOptions(decimal: !widget.metric.isInteger),
        textInputAction: TextInputAction.next,
        onChanged: _onChanged,
        decoration: InputDecoration(
          isDense: true,
          labelText: widget.label,
          hintText: '—',
          errorText: widget.error ? 'не по порядку' : null,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        ),
      );
}

/// Шапка карточки пациента: то, что врачу нужно видеть рядом с порогами.
class _HeaderCard extends StatelessWidget {
  const _HeaderCard({required this.patient});

  final Patient patient;

  @override
  Widget build(BuildContext context) {
    final DateTime now = DateTime.now();
    final DateTime? visit = patient.nextVisitAt;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        patient.fio,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                          color: DpColors.ink,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${fmtAge(patient.ageAt(now))} · Карта №${patient.cardNo.isEmpty ? '—' : patient.cardNo}',
                        style: const TextStyle(fontSize: 12.5, color: DpColors.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: patient.riskGroup == RiskGroup.three
                        ? DpColors.redSoft
                        : patient.riskGroup == RiskGroup.two
                            ? DpColors.amberSoft
                            : DpColors.greenSoft,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: DpColors.line),
                  ),
                  child: Text(
                    'гр. ${patient.riskGroup.code} · ${patient.riskGroup.label}',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _InfoLine(
              icon: Icons.description_outlined,
              text: '${patient.icd10} ${patient.diagnosis}'.trim().isEmpty
                  ? 'диагноз не указан'
                  : '${patient.icd10} ${patient.diagnosis}'.trim(),
            ),
            _InfoLine(icon: Icons.map_outlined, text: 'Участок №${patient.district}'),
            _InfoLine(
              icon: Icons.support_agent_outlined,
              text: 'Куратор: ${patient.curatorName ?? 'не назначен'}',
            ),
            _InfoLine(
              icon: Icons.medical_services_outlined,
              text: 'Врач: ${patient.doctorName ?? 'не назначен'}',
            ),
            _InfoLine(
              icon: Icons.event_available_outlined,
              text: visit == null
                  ? 'следующий приём не назначен'
                  : 'следующий приём: ${fmtDateNum(visit.toLocal())}',
            ),
            if (patient.phone.isNotEmpty)
              _InfoLine(icon: Icons.phone_outlined, text: fmtPhone(patient.phone)),
          ],
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(icon, size: 16, color: DpColors.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(fontSize: 13, height: 1.35, color: DpColors.ink),
              ),
            ),
          ],
        ),
      );
}
