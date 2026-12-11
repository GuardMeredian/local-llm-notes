/// Дневник пациента — главный экран роли «patient».
///
/// Работает офлайн: запись сначала ложится в локальную очередь. Формулировки
/// зон — только строки модели, никаких текстов про диагноз и лечение.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../state/stores.dart';
import '../../widgets/common.dart';

class DiaryScreen extends StatelessWidget {
  const DiaryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = PatientScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Дневник')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: <Widget>[
          _Header(store: store),
          if (store.loading && store.history.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (store.error != null && store.history.isEmpty)
            ErrorPanel(message: store.error!, onRetry: store.load)
          else ...<Widget>[
            _EntryButtons(store: store),
            if (store.history.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: EmptyState(
                  title: 'Записей пока нет',
                  message: 'Нажмите «Давление» или «Сахар» и внесите значения. '
                      'Это займёт около десяти секунд и работает без интернета.',
                  icon: Icons.edit_note_rounded,
                ),
              )
            else
              _TodayBlock(store: store),
          ],
        ],
      ),
    );
  }
}

/// Шапка: имя пациента и честный статус синхронизации.
class _Header extends StatelessWidget {
  const _Header({required this.store});

  final PatientStore store;

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            store.patient?.fio ?? 'Дневник',
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: DpColors.ink),
          ),
          SyncPill(
            pending: store.pendingCount,
            online: store.online,
            lastSyncAt: store.lastSyncAt,
            onTap: store.syncQueue,
          ),
        ],
      );
}

/// Две крупные кнопки входа в ввод + последняя запись каждого типа.
class _EntryButtons extends StatelessWidget {
  const _EntryButtons({required this.store});

  final PatientStore store;

  @override
  Widget build(BuildContext context) {
    final lastBp = store.lastOf(ReadingType.bp);
    final lastGlu = store.lastOf(ReadingType.glucose);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: 18),
        _BigTypeButton(
          title: 'Давление',
          hint: 'САД / ДАД + пульс',
          icon: Icons.favorite_rounded,
          accent: DpColors.bpLine,
          onTap: () => _openEntry(context, ReadingType.bp),
        ),
        _LastLine(label: 'последнее измерение', last: lastBp),
        const SizedBox(height: 12),
        _BigTypeButton(
          title: 'Сахар',
          hint: 'капиллярная кровь',
          icon: Icons.bloodtype_rounded,
          accent: DpColors.gluLine,
          onTap: () => _openEntry(context, ReadingType.glucose),
        ),
        _LastLine(label: 'последнее измерение', last: lastGlu),
      ],
    );
  }

  void _openEntry(BuildContext context, ReadingType type) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => _EntryScreen(type: type, store: store)),
    );
  }
}

class _BigTypeButton extends StatelessWidget {
  const _BigTypeButton({
    required this.title,
    required this.hint,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String hint;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 84,
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: <Widget>[
                  Icon(icon, size: 32, color: accent),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: DpColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hint,
                          style: const TextStyle(fontSize: 12.5, color: DpColors.muted),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.add_circle_outline_rounded, size: 26, color: DpColors.muted),
                ],
              ),
            ),
          ),
        ),
      );
}

class _LastLine extends StatelessWidget {
  const _LastLine({required this.label, required this.last});

  final String label;
  final Measurement? last;

  @override
  Widget build(BuildContext context) {
    final m = last;
    if (m == null) return const SizedBox(height: 6);
    return Padding(
      padding: const EdgeInsets.only(top: 6, left: 4),
      child: Text(
        '$label: ${m.values.headline} · ${fmtClock(m.takenAt.toLocal())}',
        style: const TextStyle(fontSize: 12.5, color: DpColors.muted),
      ),
    );
  }
}

/// Записи за текущий локальный день.
class _TodayBlock extends StatelessWidget {
  const _TodayBlock({required this.store});

  final PatientStore store;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = store.history
        .where((Measurement m) {
          final t = m.takenAt.toLocal();
          return t.year == now.year && t.month == now.month && t.day == now.day;
        })
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SectionHeader(
          'Сегодня',
          subtitle: today.isEmpty
              ? null
              : countPlural(today.length, 'запись', 'записи', 'записей'),
        ),
        if (today.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text(
              'Сегодня записей ещё не было.',
              style: TextStyle(fontSize: 13, color: DpColors.muted),
            ),
          )
        else
          Card(
            child: Column(
              children: <Widget>[
                for (final m in today)
                  MeasurementRow(measurement: m, showDate: false),
              ],
            ),
          ),
      ],
    );
  }
}

/// Строка записи: время, значение, зона, признак офлайна.
class MeasurementRow extends StatelessWidget {
  const MeasurementRow({
    required this.measurement,
    super.key,
    this.showDate = true,
  });

  final Measurement measurement;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final m = measurement;
    final offline = !m.synced || m.source == 'offline';
    final time = showDate ? fmtDateTime(m.takenAt.toLocal()) : fmtClock(m.takenAt.toLocal());
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 60,
            child: Text(
              time,
              style: const TextStyle(fontSize: 13, color: DpColors.muted),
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
                    fontSize: 16,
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
    );
  }
}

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

/// ------------------------------------------------------------------ ввод

/// Экран одной записи: крупные степперы, чипы обстоятельств, «Сохранить».
class _EntryScreen extends StatefulWidget {
  const _EntryScreen({required this.type, required this.store});

  final ReadingType type;
  final PatientStore store;

  @override
  State<_EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<_EntryScreen> {
  late final Map<MetricType, TextEditingController> _fields;
  String? _contextId;
  bool _busy = false;

  static const Map<MetricType, double> _defaults = <MetricType, double>{
    MetricType.bpSystolic: 120,
    MetricType.bpDiastolic: 80,
    MetricType.pulse: 70,
    MetricType.glucose: 5.5,
  };

  @override
  void initState() {
    super.initState();
    final last = widget.store.lastOf(widget.type);
    _fields = <MetricType, TextEditingController>{
      for (final MetricType m in MetricType.ofReading(widget.type))
        m: TextEditingController(text: formatValue(m, last?.values.valueOf(m) ?? _defaults[m])),
    };
    for (final TextEditingController c in _fields.values) {
      c.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    for (final TextEditingController c in _fields.values) {
      c.removeListener(_onChanged);
      c.dispose();
    }
    super.dispose();
  }

  void _onChanged() => setState(() {});

  double? _parse(MetricType m) {
    final field = _fields[m];
    if (field == null) return null; // метрика не относится к этому типу записи
    final raw = field.text.trim().replaceAll(',', '.');
    if (raw.isEmpty) return null;
    final v = double.tryParse(raw);
    if (v == null) return null;
    final (double lo, double hi) = m.inputRange;
    return v.clamp(lo, hi);
  }

  void _step(MetricType m, int sign) {
    final base = _parse(m) ?? _defaults[m]!;
    var next = base + sign * m.step;
    if (!m.isInteger) next = (next * 10).roundToDouble() / 10;
    final (double lo, double hi) = m.inputRange;
    next = next.clamp(lo, hi);
    _fields[m]!.text = formatValue(m, next);
  }

  ReadingValues _buildValues() => ReadingValues(
        type: widget.type,
        systolic: _parse(MetricType.bpSystolic),
        diastolic: _parse(MetricType.bpDiastolic),
        pulse: _parse(MetricType.pulse),
        glucose: _parse(MetricType.glucose),
        contextId: _contextId,
      );

  Future<void> _save() async {
    if (_busy) return;
    final values = _buildValues();
    if (values.isEmpty) return;
    setState(() => _busy = true);
    final outcome = await widget.store.saveReading(values);
    if (!mounted) return;
    setState(() => _busy = false);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => _SavedScreen(outcome: outcome, type: widget.type, store: widget.store),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final metrics = MetricType.ofReading(widget.type);
    final ready = !_busy && !_buildValues().isEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.type == ReadingType.bp ? 'Новое давление' : 'Новый сахар'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: <Widget>[
          for (final MetricType m in metrics)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _MetricStepper(
                metric: m,
                controller: _fields[m]!,
                compact: m == MetricType.pulse,
                autofocus: m == metrics.first,
                rule: widget.store.plan.settingOf(m)?.rule,
                onStep: (int sign) => _step(m, sign),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            'обстоятельства (необязательно)',
            style: const TextStyle(fontSize: 12.5, color: DpColors.muted),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final ReadingContext c in ReadingContext.ofReading(widget.type))
                ChoiceChip(
                  label: Text(c.label),
                  labelStyle: const TextStyle(fontSize: 13.5),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  selected: _contextId == c.id,
                  onSelected: (bool on) => setState(() => _contextId = on ? c.id : null),
                ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          onPressed: ready ? _save : null,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          child: Text(_busy ? 'Сохраняем…' : 'Сохранить'),
        ),
      ),
    );
  }
}

/// Одна метрика: подписи, кнопки «−/+» по краям и крупное поле по центру.
class _MetricStepper extends StatelessWidget {
  const _MetricStepper({
    required this.metric,
    required this.controller,
    required this.onStep,
    required this.compact,
    required this.rule,
    this.autofocus = false,
  });

  final MetricType metric;
  final TextEditingController controller;
  final ValueChanged<int> onStep;
  final bool compact;
  final ThresholdRule? rule;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final fontSize = compact ? 22.0 : 30.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          metric == MetricType.pulse
              ? '${metric.short} · пульс (можно не заполнять)'
              : '${metric.short} · ${metric.unit}',
          style: TextStyle(
            fontSize: compact ? 12.5 : 14,
            fontWeight: FontWeight.w700,
            color: compact ? DpColors.muted : DpColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            _RoundStepButton(icon: Icons.remove_rounded, onTap: () => onStep(-1)),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: TextField(
                  controller: controller,
                  autofocus: autofocus,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.numberWithOptions(decimal: !metric.isInteger),
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w800,
                    color: DpColors.ink,
                  ),
                  decoration: InputDecoration(
                    hintText: metric == MetricType.pulse ? '—' : null,
                    suffixText: compact ? metric.unit : null,
                    contentPadding: EdgeInsets.symmetric(vertical: compact ? 12 : 16),
                  ),
                ),
              ),
            ),
            _RoundStepButton(icon: Icons.add_rounded, onTap: () => onStep(1)),
          ],
        ),
        if (rule != null && !rule!.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              rule!.scaleText,
              style: const TextStyle(fontSize: 11.5, color: DpColors.muted),
            ),
          ),
      ],
    );
  }
}

class _RoundStepButton extends StatelessWidget {
  const _RoundStepButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 52,
        height: 52,
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(52, 52),
            side: const BorderSide(color: DpColors.line, width: 1.2),
            shape: const CircleBorder(),
          ),
          child: Icon(icon, size: 26, color: DpColors.ink),
        ),
      );
}

/// ------------------------------------------------------------- результат

class _SavedScreen extends StatelessWidget {
  const _SavedScreen({
    required this.outcome,
    required this.type,
    required this.store,
  });

  final SaveOutcome outcome;
  final ReadingType type;
  final PatientStore store;

  @override
  Widget build(BuildContext context) {
    final evaluation = outcome.evaluation;
    final m = outcome.savedLocally;
    return Scaffold(
      appBar: AppBar(title: const Text('Записано')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: <Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: ZoneBadge(evaluation.zone),
          ),
          const SizedBox(height: 12),
          Text(
            evaluation.headline,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: DpColors.ink),
          ),
          const SizedBox(height: 8),
          Text(
            evaluation.nextStep,
            style: const TextStyle(fontSize: 15, height: 1.4, color: DpColors.ink),
          ),
          const SizedBox(height: 10),
          Text(
            '${m.values.headline} · ${fmtDateTime(m.takenAt.toLocal())}',
            style: const TextStyle(fontSize: 13.5, color: DpColors.muted),
          ),
          if (evaluation.exceedances.isNotEmpty) ...<Widget>[
            const SizedBox(height: 16),
            for (final Exceedance e in evaluation.exceedances)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  e.explanation,
                  style: const TextStyle(fontSize: 12, height: 1.35, color: DpColors.muted),
                ),
              ),
          ],
          if (!outcome.synced) ...<Widget>[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DpColors.amberSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: <Widget>[
                  Icon(Icons.save_rounded, size: 18, color: DpColors.amber),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Сохранено на устройстве: отправим, когда появится связь.',
                      style: TextStyle(fontSize: 13, height: 1.35, color: DpColors.amber),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Готово'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(builder: (_) => _EntryScreen(type: type, store: store)),
            ),
            child: const Text('Добавить ещё'),
          ),
          const SizedBox(height: 20),
          const DisclaimerNote(),
        ],
      ),
    );
  }
}
