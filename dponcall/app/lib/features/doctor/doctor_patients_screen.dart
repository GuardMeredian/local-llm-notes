/// Пациенты врача — экран роли «doctor».
///
/// Задача экрана одна: помочь врачу быстро открыть нужную карточку и
/// назначить (поправить) пороги. Здесь нет ни диагнозов, ни лечения —
/// только Attached-показатели дневника и вход в редактор порогов.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../state/stores.dart';
import '../../widgets/common.dart';

/// Фильтр списка: все / с сигналами / без регулярных записей.
enum _Filter {
  all('Все'),
  signals('Есть сигналы'),
  weak('Низкая приверженность');

  const _Filter(this.title);

  final String title;
}

class DoctorPatientsScreen extends StatefulWidget {
  const DoctorPatientsScreen({super.key});

  @override
  State<DoctorPatientsScreen> createState() => _DoctorPatientsScreenState();
}

class _DoctorPatientsScreenState extends State<DoctorPatientsScreen> {
  final TextEditingController _search = TextEditingController();
  _Filter _filter = _Filter.all;
  late final DoctorStore _store;

  @override
  void initState() {
    super.initState();
    _store = DoctorScope.of(context);
    // Оболочка уже может грузить список — тогда не дублируем запрос.
    if (_store.patients.isEmpty && !_store.loading) _store.loadList();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Локальный отбор: поиск по ФИО/номеру карты + сегменты-фильтры.
  List<PatientSummary> _visible(List<PatientSummary> source) {
    final String query = _search.text.trim().toLowerCase();
    final List<PatientSummary> list = source.where((PatientSummary s) {
      final bool matches = query.isEmpty ||
          s.patient.fio.toLowerCase().contains(query) ||
          s.patient.cardNo.toLowerCase().contains(query);
      if (!matches) return false;
      switch (_filter) {
        case _Filter.all:
          return true;
        case _Filter.signals:
          return s.redAlerts > 0 || s.openAlerts > 0;
        case _Filter.weak:
          return s.adherence < 0.5 || s.droppedOut;
      }
    }).toList();
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final DoctorStore store = _store;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        titleSpacing: 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Text('Прикреплённые пациенты'),
            const SizedBox(height: 2),
            ListenableBuilder(
              listenable: store,
              builder: (BuildContext context, Widget? _) => Text(
                _summaryLine(store),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: DpColors.muted,
                ),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Обновить список',
            onPressed: store.loadList,
            icon: const Icon(Icons.sync_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (BuildContext context, Widget? _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _toolbar(store),
            Expanded(child: _body(store)),
          ],
        ),
      ),
    );
  }

  static String _summaryLine(DoctorStore store) {
    if (store.patients.isEmpty) return 'данные не загружены';
    final int total = store.patients.length;
    final int red = store.patients.where((PatientSummary s) => s.redAlerts > 0).length;
    final String base = '$total на учёте · $red с красными сигналами';
    final int weak = store.patients.where((PatientSummary s) => s.adherence < 0.5).length;
    return weak == 0 ? base : '$base · $weak без регулярных записей';
  }

  // ------------------------------------------------------ панель отбора

  Widget _toolbar(DoctorStore store) => Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        decoration: const BoxDecoration(
          color: DpColors.card,
          border: Border(bottom: BorderSide(color: DpColors.line)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: _search,
              onChanged: (String _) => setState(() {}),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Поиск по ФИО или номеру карты',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Очистить',
                        onPressed: () {
                          _search.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close_rounded, size: 18),
                      ),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SegmentedButton<_Filter>(
                  showSelectedIcon: false,
                  segments: <ButtonSegment<_Filter>>[
                    for (final _Filter f in _Filter.values)
                      ButtonSegment<_Filter>(value: f, label: Text(f.title)),
                  ],
                  selected: <_Filter>{_filter},
                  onSelectionChanged: (Set<_Filter> next) =>
                      setState(() => _filter = next.first),
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    minimumSize: WidgetStatePropertyAll<Size>(Size(0, 40)),
                    textStyle: WidgetStatePropertyAll<TextStyle>(
                      TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );

  // ------------------------------------------------------------- контент

  Widget _body(DoctorStore store) {
    if (store.loading && store.patients.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (store.error != null && store.patients.isEmpty) {
      return SingleChildScrollView(
        child: ErrorPanel(message: store.error!, onRetry: store.loadList),
      );
    }
    if (store.patients.isEmpty) {
      return EmptyState(
        title: 'Список пациентов пуст',
        message: 'Обновите список — данные придут с сервера.',
        icon: Icons.groups_outlined,
        action: FilledButton.icon(
          onPressed: store.loadList,
          icon: const Icon(Icons.refresh_rounded, size: 18),
          label: const Text('Обновить'),
        ),
      );
    }
    final List<PatientSummary> items = _visible(store.patients);
    if (items.isEmpty) {
      return const EmptyState(
        title: 'Никого не найдено',
        message: 'Под текущий поиск и фильтр пациентов нет. Сбросьте фильтр «Все».',
        icon: Icons.person_search_outlined,
      );
    }
    final bool wide = isWide(context);
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 26),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: wide ? 2 : 1,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        mainAxisExtent: wide ? 172 : 186,
      ),
      itemCount: items.length,
      itemBuilder: (BuildContext context, int index) => _PatientTile(
        summary: items[index],
        onTap: () => context.go('/doctor/patient/${items[index].patient.id}'),
      ),
    );
  }
}

/// Строка (карточка) пациента: кто, как ведёт дневник, что с сигналами,
/// и вход в редактор порогов по тапу.
class _PatientTile extends StatelessWidget {
  const _PatientTile({required this.summary, required this.onTap});

  final PatientSummary summary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final Patient p = summary.patient;
    final bool red = summary.redAlerts > 0;
    final DateTime now = DateTime.now();
    return Material(
      color: red ? DpColors.redSoft.withValues(alpha: 0.4) : DpColors.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: red ? DpColors.red : DpColors.line),
          ),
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
                          p.fio,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                            color: DpColors.ink,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${fmtAge(p.ageAt(now))} · карта №${p.cardNo.isEmpty ? '—' : p.cardNo}'
                          ' · гр. ${p.riskGroup.code} (${p.riskGroup.label})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: DpColors.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _AlertsBadge(summary: summary),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '${p.icd10} ${p.diagnosis}'.trim().isEmpty
                    ? 'диагноз не указан'
                    : '${p.icd10} ${p.diagnosis}'.trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, height: 1.3, color: DpColors.ink),
              ),
              const SizedBox(height: 10),
              _AdherenceBar(summary: summary),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _muted(
                      summary.lastTakenAt == null
                          ? 'записей ещё не было'
                          : 'последняя запись: ${relTime(summary.lastTakenAt!.toLocal(), now)}',
                    ),
                  ),
                  if (summary.avgSystolic14d != null)
                    Text(
                      'САД 14 дн.: ${fmtNum(summary.avgSystolic14d!, decimals: 0)}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: DpColors.ink,
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _muted(String value) => Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 11.5, color: DpColors.muted),
      );
}

/// Приверженность: доля дней недели с записью. Это регулярность дневника,
/// а не состояние здоровья пациента.
class _AdherenceBar extends StatelessWidget {
  const _AdherenceBar({required this.summary});

  final PatientSummary summary;

  @override
  Widget build(BuildContext context) {
    final Color color = summary.adherence >= 0.7
        ? DpColors.green
        : summary.adherence >= 0.5
            ? DpColors.amber
            : DpColors.red;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            const Text(
              'Приверженность',
              style: TextStyle(fontSize: 11.5, color: DpColors.muted),
            ),
            const Spacer(),
            Text(
              summary.droppedOut
                  ? '${fmtPct(summary.adherence)} · нет записей 3+ дня'
                  : fmtPct(summary.adherence),
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: color),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: summary.adherence,
            minHeight: 4,
            backgroundColor: DpColors.line,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}

/// Счётчик открытых сигналов: красные — красным, остальные — нейтрально.
class _AlertsBadge extends StatelessWidget {
  const _AlertsBadge({required this.summary});

  final PatientSummary summary;

  @override
  Widget build(BuildContext context) {
    final bool red = summary.redAlerts > 0;
    if (!red && summary.openAlerts == 0) {
      return const Text(
        'сигналов нет',
        style: TextStyle(fontSize: 11.5, color: DpColors.muted),
      );
    }
    final Color fg = red ? DpColors.red : DpColors.amber;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: red ? DpColors.redSoft : DpColors.amberSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(red ? Icons.emergency_outlined : Icons.visibility_outlined, size: 13, color: fg),
          const SizedBox(width: 5),
          Text(
            red
                ? '${summary.redAlerts} красн. · откр. ${summary.openAlerts}'
                : 'откр. ${summary.openAlerts}',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: fg),
          ),
        ],
      ),
    );
  }
}
