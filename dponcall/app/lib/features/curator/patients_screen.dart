/// Пациенты под наблюдением — экран роли «curator».
///
/// Плотная таблица приверженности: кто ведёт дневник, у кого открытые красные
/// сигналы, когда была последняя запись. Показатели приходят из стора
/// посчитанными, экран только отбирает, сортирует и рисует.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';

import '../../core/launch_url.dart';
import '../../core/theme.dart';
import '../../state/stores.dart';
import '../../widgets/common.dart';

/// Порядок строк таблицы.
enum _Sort {
  signal('По сигналу'),
  name('По ФИО'),
  adherence('По приверженности');

  const _Sort(this.title);

  final String title;
}

class CuratorPatientsScreen extends StatefulWidget {
  const CuratorPatientsScreen({super.key});

  @override
  State<CuratorPatientsScreen> createState() => _CuratorPatientsScreenState();
}

class _CuratorPatientsScreenState extends State<CuratorPatientsScreen> {
  final TextEditingController _search = TextEditingController();
  _Sort _sort = _Sort.signal;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Отбор по ФИО или номеру карты + сортировка.
  List<PatientSummary> _visible(List<PatientSummary> source) {
    final String query = _search.text.trim().toLowerCase();
    final List<PatientSummary> list = source
        .where((PatientSummary s) =>
            query.isEmpty ||
            s.patient.fio.toLowerCase().contains(query) ||
            s.patient.cardNo.toLowerCase().contains(query))
        .toList();
    switch (_sort) {
      case _Sort.signal:
        break; // как прислал сервер: сначала самые тревожные
      case _Sort.name:
        list.sort((PatientSummary a, PatientSummary b) => a.patient.fio.compareTo(b.patient.fio));
      case _Sort.adherence:
        list.sort((PatientSummary a, PatientSummary b) => b.adherence.compareTo(a.adherence));
    }
    return list;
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
            const Text('Пациенты под наблюдением'),
            const SizedBox(height: 2),
            ListenableBuilder(
              listenable: store,
              builder: (BuildContext context, Widget? _) => Text(
                _summaryLine(store),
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
        builder: (BuildContext context, Widget? _) {
          final List<PatientSummary> items = _visible(store.patients);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _toolbar(store),
              Expanded(child: _body(store, items)),
            ],
          );
        },
      ),
    );
  }

  static String _summaryLine(CuratorStore store) {
    if (store.patients.isEmpty) return 'данные не загружены';
    final int red = store.patients.where((PatientSummary s) => s.redAlerts > 0).length;
    final int dropped = store.patients.where((PatientSummary s) => s.droppedOut).length;
    final String base = '${store.patients.length} на учёте · $red с красными сигналами';
    return dropped == 0 ? base : '$base · $dropped без записей 3+ дня';
  }

  // ------------------------------------------------------ панель отбора

  Widget _toolbar(CuratorStore store) => Container(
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
                child: SegmentedButton<_Sort>(
                  showSelectedIcon: false,
                  segments: <ButtonSegment<_Sort>>[
                    for (final _Sort s in _Sort.values)
                      ButtonSegment<_Sort>(value: s, label: Text(s.title)),
                  ],
                  selected: <_Sort>{_sort},
                  onSelectionChanged: (Set<_Sort> next) => setState(() => _sort = next.first),
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 40)),
                    textStyle: const WidgetStatePropertyAll<TextStyle>(
                      TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ),
            if (store.error != null) ...<Widget>[
              const SizedBox(height: 8),
              ErrorPanel(message: store.error!, onRetry: () => store.refresh()),
            ],
          ],
        ),
      );

  // ------------------------------------------------------------- контент

  Widget _body(CuratorStore store, List<PatientSummary> items) {
    if (store.error != null && store.patients.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(2),
        child: ErrorPanel(message: store.error!, onRetry: () => store.refresh()),
      );
    }
    if (store.loading && store.patients.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (store.patients.isEmpty) {
      return const EmptyState(
        title: 'Список пациентов пуст',
        message: 'Обновите данные кнопкой «Обновить» — список придёт с сервера',
        icon: Icons.groups_outlined,
      );
    }
    if (items.isEmpty) {
      return const EmptyState(
        title: 'Никого не найдено',
        message: 'Под этот поиск пациентов нет',
        icon: Icons.person_search_outlined,
      );
    }
    return isWide(context) ? _table(store, items) : _cards(store, items);
  }

  // ------------------------------------------------------- широкая таблица

  /// Заголовки и ширины колонок: рабочее место десктопное, таблицы плотные.
  static const List<(String, double)> _columns = <(String, double)>[
    ('ФИО', 186),
    ('Возраст', 74),
    ('Гр. риска', 78),
    ('Карта', 104),
    ('Приверженность', 150),
    ('За 7 дн.', 74),
    ('Сегодня', 74),
    ('Сигналы', 118),
    ('Последняя запись', 152),
    ('САД 14 дн.', 92),
    ('Отчёт', 56),
  ];

  static double get _tableWidth =>
      _columns.fold<double>(14, (double acc, (String label, double width) c) => acc + c.$2);

  Widget _table(CuratorStore store, List<PatientSummary> items) {
    final DateTime now = DateTime.now();
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 26),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Container(
          constraints: BoxConstraints(minWidth: _tableWidth),
          decoration: BoxDecoration(
            color: DpColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: DpColors.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                color: const Color(0xFFF0F4F7),
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: <Widget>[
                    const SizedBox(width: 14),
                    for (final (String label, double width) in _columns)
                      SizedBox(
                        width: width,
                        child: Text(
                          label,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: DpColors.muted,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              for (final PatientSummary s in items) _tableRow(store, s, now),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tableRow(CuratorStore store, PatientSummary s, DateTime now) {
    final Patient p = s.patient;
    final bool red = s.redAlerts > 0;
    return Container(
      constraints: const BoxConstraints(minHeight: 46),
      decoration: BoxDecoration(
        color: red ? DpColors.redSoft.withValues(alpha: 0.45) : null,
        border: const Border(bottom: BorderSide(color: DpColors.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          // 10 + 4 = те же 14 px отступа, что и в шапке: колонки совпадают.
          const SizedBox(width: 10),
          Container(width: 4, height: 46, color: red ? DpColors.red : Colors.transparent),
          _cell(186, <Widget>[
            Text(
              p.shortFio,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            _muted(p.doctorName == null || p.doctorName!.isEmpty
                ? 'участок №${p.district.isEmpty ? '—' : p.district}'
                : 'врач ${p.doctorName}'),
          ]),
          _cell(74, <Widget>[_text(fmtAge(p.ageAt(now)))]),
          _cell(78, <Widget>[_text(p.riskGroup.code)]),
          _cell(104, <Widget>[_text(p.cardNo.isEmpty ? '—' : p.cardNo)]),
          _cell(150, <Widget>[_adherence(s)]),
          _cell(74, <Widget>[_text('${s.entries7d}')]),
          _cell(74, <Widget>[
            Icon(
              s.enteredToday ? Icons.check_circle_rounded : Icons.remove_rounded,
              size: 16,
              color: s.enteredToday ? DpColors.green : DpColors.line,
            ),
          ]),
          _cell(118, <Widget>[
            if (red)
              Text(
                '${s.redAlerts} красн',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: DpColors.red),
              )
            else
              _text('—'),
            if (s.openAlerts > 0) _muted('откр. ${s.openAlerts}'),
            if (s.droppedOut) const Padding(
              padding: EdgeInsets.only(top: 2),
              child: _DroppedChip(),
            ),
          ]),
          _cell(152, <Widget>[
            _text(s.lastTakenAt == null ? 'нет записей' : relTime(s.lastTakenAt!.toLocal(), now)),
          ]),
          _cell(92, <Widget>[
            _text(s.avgSystolic14d == null ? '—' : fmtNum(s.avgSystolic14d!, decimals: 0)),
          ]),
          SizedBox(
            width: 56,
            child: IconButton(
              tooltip: 'PDF-отчёт пациента',
              onPressed: () => launchInNewTab(store.reportUrl(p.id, days: 30)),
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
              visualDensity: VisualDensity.compact,
              constraints: BoxConstraints.tightFor(width: 40, height: 40),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _cell(double width, List<Widget> lines) => SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 7, 6, 7),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: lines),
        ),
      );

  static Widget _text(String value) => Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12.5, height: 1.25),
      );

  static Widget _muted(String value) => Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 11, color: DpColors.muted, height: 1.25),
      );

  /// Приверженность: доля дней недели, когда была хотя бы одна запись.
  /// Пороги описательные — они показывают регулярность дневника,
  /// а не состояние здоровья пациента.
  Widget _adherence(PatientSummary s) {
    final Color color = s.adherence >= 0.7
        ? DpColors.green
        : s.adherence >= 0.4
            ? DpColors.amber
            : DpColors.red;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          fmtPct(s.adherence),
          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: color),
        ),
        const SizedBox(height: 3),
        LinearProgressIndicator(
          value: s.adherence,
          minHeight: 4,
          backgroundColor: DpColors.line,
          valueColor: AlwaysStoppedAnimation<Color>(color),
        ),
      ],
    );
  }

  // --------------------------------------------------- узкий экран: карточки

  Widget _cards(CuratorStore store, List<PatientSummary> items) {
    final DateTime now = DateTime.now();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 26),
      itemCount: items.length,
      itemBuilder: (BuildContext context, int index) {
        final PatientSummary s = items[index];
        final Patient p = s.patient;
        final bool red = s.redAlerts > 0;
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(12, 11, 8, 12),
          decoration: BoxDecoration(
            color: red ? DpColors.redSoft.withValues(alpha: 0.45) : DpColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border(
              top: const BorderSide(color: DpColors.line),
              right: const BorderSide(color: DpColors.line),
              bottom: const BorderSide(color: DpColors.line),
              left: BorderSide(color: red ? DpColors.red : DpColors.line, width: red ? 4 : 1),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      p.fio,
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, height: 1.25),
                    ),
                  ),
                  IconButton(
                    tooltip: 'PDF-отчёт пациента',
                    onPressed: () => launchInNewTab(store.reportUrl(p.id, days: 30)),
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
                    visualDensity: VisualDensity.compact,
                    constraints: BoxConstraints.tightFor(width: 40, height: 40),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 10,
                runSpacing: 3,
                children: <Widget>[
                  _text('${fmtAge(p.ageAt(now))} · гр. ${p.riskGroup.code}'),
                  _text('карта ${p.cardNo.isEmpty ? '—' : p.cardNo}'),
                  _text('участок №${p.district.isEmpty ? '—' : p.district}'),
                  _text('за 7 дн.: ${s.entries7d}'),
                  _text(s.enteredToday ? 'сегодня внесено' : 'сегодня пусто'),
                  _text(
                    s.lastTakenAt == null
                        ? 'последняя: —'
                        : 'последняя: ${relTime(s.lastTakenAt!.toLocal(), now)}',
                  ),
                  _text(
                    s.avgSystolic14d == null
                        ? 'САД 14 дн.: —'
                        : 'САД 14 дн.: ${fmtNum(s.avgSystolic14d!, decimals: 0)}',
                  ),
                  if (red)
                    Text(
                      '${s.redAlerts} красн',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: DpColors.red),
                    ),
                  if (s.openAlerts > 0) _text('открытых: ${s.openAlerts}'),
                ],
              ),
              if (s.droppedOut) ...<Widget>[
                const SizedBox(height: 6),
                const _DroppedChip(),
              ],
              const SizedBox(height: 8),
              _adherence(s),
            ],
          ),
        );
      },
    );
  }
}

/// Чип «нет записей 3+ дня» — повод напомнить пациенту о дневнике.
class _DroppedChip extends StatelessWidget {
  const _DroppedChip();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: DpColors.amberSoft,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: DpColors.amber.withValues(alpha: 0.3)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.notifications_off_outlined, size: 12, color: DpColors.amber),
            SizedBox(width: 4),
            Text(
              'нет записей 3+ дня',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: DpColors.amber),
            ),
          ],
        ),
      );
}
