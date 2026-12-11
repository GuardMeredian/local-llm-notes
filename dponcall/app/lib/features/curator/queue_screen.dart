/// Красные зоны — главный экран медсестры-куратора.
///
/// Очередь сигналов «значение вне порогов, которые назначил врач»: обзвон по
/// SLA, маршрутизация (врач / внеочередной приём / СМП / скорая) и закрытие.
/// Экран ничего не диагностирует — он организует обзвон и фиксирует действия.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';

import '../../core/launch_url.dart';
import '../../core/theme.dart';
import '../../state/stores.dart';
import '../../widgets/common.dart';
import 'widgets/alert_sheet.dart';

/// Локальный фильтр очереди (фильтрация на клиенте, без новых запросов).
enum _QueueFilter {
  all('Все'),
  red('Красные'),
  watch('Наблюдение'),
  overdue('Просроченные');

  const _QueueFilter(this.title);

  final String title;
}

class RedZoneQueueScreen extends StatefulWidget {
  const RedZoneQueueScreen({super.key});

  @override
  State<RedZoneQueueScreen> createState() => _RedZoneQueueScreenState();
}

class _RedZoneQueueScreenState extends State<RedZoneQueueScreen> {
  final TextEditingController _search = TextEditingController();
  _QueueFilter _filter = _QueueFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Фильтр + поиск по ФИО. Порядок очереди (по свежести) сохраняем.
  List<Alert> _visible(List<Alert> queue, int slaMinutes) {
    final String query = _search.text.trim().toLowerCase();
    final DateTime now = DateTime.now();
    return queue.where((Alert a) {
      switch (_filter) {
        case _QueueFilter.all:
          break;
        case _QueueFilter.red:
          if (a.zone != Zone.red) return false;
        case _QueueFilter.watch:
          if (a.zone != Zone.yellow) return false;
        case _QueueFilter.overdue:
          if (!a.isOverdue(now, minutes: slaMinutes)) return false;
      }
      if (query.isEmpty) return true;
      return a.patientFio.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final CuratorStore store = CuratorScope.of(context);
    final int slaMinutes = SessionScope.of(context).slaMinutes;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 66,
        titleSpacing: 16,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Text('Красные зоны'),
            const SizedBox(height: 2),
            ListenableBuilder(
              listenable: store,
              builder: (BuildContext context, Widget? _) => Text(
                _syncLine(store),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: DpColors.muted),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: 'Обновить',
            onPressed: store.refresh,
            icon: const Icon(Icons.sync_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (BuildContext context, Widget? _) {
          final List<Alert> items = _visible(store.queue, slaMinutes);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _toolbar(store),
              Expanded(child: _queue(store, items, slaMinutes)),
            ],
          );
        },
      ),
    );
  }

  /// Подпись источника и свежести данных: живой канал или опрос, когда обновились.
  static String _syncLine(CuratorStore store) {
    final DateTime? at = store.lastUpdateAt;
    final String updated = at == null ? 'ожидание данных' : 'обновлено ${relTime(at, DateTime.now())}';
    if (!store.online) return 'сервер недоступен · $updated';
    return '${store.liveTransport} · $updated';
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
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  for (final _QueueFilter f in _QueueFilter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(_filterTitle(store, f)),
                        selected: _filter == f,
                        showCheckmark: false,
                        onSelected: (bool _) => setState(() => _filter = f),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _search,
              onChanged: (String _) => setState(() {}),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Поиск по ФИО пациента',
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
          ],
        ),
      );

  String _filterTitle(CuratorStore store, _QueueFilter f) => switch (f) {
        _QueueFilter.all => 'Все (${store.queue.length})',
        _QueueFilter.red => 'Красные (${store.queue.where((Alert a) => a.zone == Zone.red).length})',
        _QueueFilter.watch => 'Наблюдение (${store.queue.where((Alert a) => a.zone == Zone.yellow).length})',
        _QueueFilter.overdue => 'Просроченные (${store.overdueCount})',
      };

  // -------------------------------------------------------------- очередь

  Widget _queue(CuratorStore store, List<Alert> items, int slaMinutes) {
    if (store.error != null && store.queue.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ErrorPanel(message: store.error!, onRetry: () => store.refresh()),
            _statCards(store, slaMinutes),
          ],
        ),
      );
    }
    if (store.loading && store.queue.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (store.queue.isEmpty) {
      return const EmptyState(
        title: 'Красных зон нет',
        message: 'Очередь пуста: значения пациентов в границах, которые установил врач',
        icon: Icons.verified_user_outlined,
      );
    }

    // Первый элемент — карточки-счётчики, дальше сама очередь.
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 26),
      itemCount: items.length + 1,
      itemBuilder: (BuildContext context, int index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (store.error != null) ErrorPanel(message: store.error!, onRetry: () => store.refresh()),
              _statCards(store, slaMinutes),
              const SectionHeader(
                'Очередь обзвона',
                subtitle: 'Красный сигнал нужно обзвонить в пределах SLA и передать по маршруту',
              ),
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 26),
                  child: EmptyState(
                    title: 'Ничего не найдено',
                    message: 'Под текущий отбор и поиск сигналов нет',
                    icon: Icons.filter_alt_off_outlined,
                  ),
                ),
            ],
          );
        }
        final Alert alert = items[index - 1];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _AlertTile(
            key: ValueKey<String>(alert.id),
            alert: alert,
            store: store,
            slaMinutes: slaMinutes,
            highlighted: store.recentlyArrivedAlertId == alert.id,
          ),
        );
      },
    );
  }

  // ------------------------------------------------------- счётчики

  Widget _statCards(CuratorStore store, int slaMinutes) {
    final List<Widget> cards = <Widget>[
      StatCard(
        label: 'Новые сигналы',
        value: '${store.newCount}',
        note: 'ждут первого звонка',
        color: store.newCount > 0 ? DpColors.seed : null,
      ),
      StatCard(
        label: 'SLA просрочен',
        value: '${store.overdueCount}',
        note: 'не обзвонены за $slaMinutes мин',
        color: store.overdueCount > 0 ? DpColors.red : null,
      ),
      StatCard(
        label: 'Передано по маршруту',
        value: '${store.routed.length}',
        note: 'врач · внеочередной приём · СМП',
      ),
    ];
    if (isWide(context)) {
      return Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (int i = 0; i < cards.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: cards[i]),
            ],
          ],
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (int i = 0; i < cards.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 10),
            SizedBox(width: 208, child: cards[i]),
          ],
        ],
      ),
    );
  }
}

/// ---------------------------------------------------- карточка сигнала

class _AlertTile extends StatefulWidget {
  const _AlertTile({
    required this.alert,
    required this.store,
    required this.slaMinutes,
    required this.highlighted,
    super.key,
  });

  final Alert alert;
  final CuratorStore store;
  final int slaMinutes;
  final bool highlighted;

  @override
  State<_AlertTile> createState() => _AlertTileState();
}

class _AlertTileState extends State<_AlertTile> {
  bool _busy = false;

  /// Набор действия + короткая реакция на ошибку. Возвращает true, если сервер принял.
  Future<bool> _act(AlertEventKind kind, {String? note}) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final bool ok = await widget.store.act(widget.alert, kind, note: note);
    if (!mounted) return ok;
    setState(() => _busy = false);
    if (!ok) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(widget.store.error ?? 'Действие не выполнено: сервер недоступен'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    return ok;
  }

  Future<void> _call() async {
    final bool ok = await _act(AlertEventKind.callAttempt);
    if (!ok) return;
    await launchInNewTab('tel:${dialNumber(widget.alert.patientPhone)}');
  }

  Future<void> _addComment() async {
    final String? text = await promptComment(
      context,
      patientFio: widget.alert.patientFio,
    );
    if (text == null || text.isEmpty) return;
    await _act(AlertEventKind.comment, note: text);
  }

  void _openDetails() {
    if (widget.highlighted) widget.store.clearArrived();
    AlertDetailsSheet.show(context, alert: widget.alert, store: widget.store);
  }

  @override
  Widget build(BuildContext context) {
    final Alert a = widget.alert;
    final DateTime now = DateTime.now();
    return Material(
      // Фон — на Material, иначе он перекрывает ripple от InkWell.
      color: a.zone == Zone.red ? DpColors.redSoft.withValues(alpha: 0.35) : DpColors.card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: _openDetails,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.highlighted ? DpColors.red : DpColors.line,
              width: widget.highlighted ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          a.headline,
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w900,
                            height: 1.1,
                            color: a.zone.fg,
                          ),
                        ),
                        ZoneBadge(a.zone, compact: true),
                        if (a.wasOffline) const _OfflineChip(),
                        if (widget.highlighted)
                          Text(
                            'новый сигнал',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: DpColors.red,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  WaitingChip(
                    waiting: a.waitingFor(now),
                    overdue: a.isOverdue(now, minutes: widget.slaMinutes),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 10,
                runSpacing: 2,
                children: <Widget>[
                  Text(
                    a.patientFio,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  Text(
                    'Участок №${a.patientDistrict ?? '—'}',
                    style: const TextStyle(fontSize: 13, color: DpColors.muted),
                  ),
                  Text(
                    fmtPhone(a.patientPhone),
                    style: const TextStyle(fontSize: 13, color: DpColors.muted),
                  ),
                  if (a.riskGroup != null)
                    Text(
                      'гр. ${a.riskGroup!.code}',
                      style: const TextStyle(fontSize: 12.5, color: DpColors.muted),
                    ),
                  Text(
                    '${a.status.label} · ${fmtDateTime(a.createdAt.toLocal())}',
                    style: const TextStyle(fontSize: 12.5, color: DpColors.muted),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  _filledAction(
                    icon: Icons.call_rounded,
                    label: 'Позвонить',
                    onPressed: _busy ? null : _call,
                  ),
                  _action(
                    icon: Icons.call_missed_outlined,
                    label: 'Не дозвонились',
                    onPressed: _busy ? null : () => _act(AlertEventKind.noAnswer),
                  ),
                  _action(
                    icon: Icons.medical_services_outlined,
                    label: 'К врачу',
                    onPressed: _busy ? null : () => _act(AlertEventKind.routedDoctor),
                  ),
                  _action(
                    icon: Icons.event_available_outlined,
                    label: 'Внеочередной приём',
                    onPressed: _busy ? null : () => _act(AlertEventKind.extraVisit),
                  ),
                  PopupMenuButton<AlertEventKind>(
                    tooltip: 'Ещё маршруты',
                    enabled: !_busy,
                    offset: const Offset(0, 42),
                    onSelected: (AlertEventKind kind) async {
                      if (kind == AlertEventKind.comment) {
                        await _addComment();
                        return;
                      }
                      await _act(kind);
                    },
                    itemBuilder: (BuildContext context) => <PopupMenuEntry<AlertEventKind>>[
                      const PopupMenuItem<AlertEventKind>(
                        value: AlertEventKind.routedSmp,
                        child: Text('Передать в СМП'),
                      ),
                      const PopupMenuItem<AlertEventKind>(
                        value: AlertEventKind.ambulance,
                        child: Text('Вызвана скорая'),
                      ),
                      const PopupMenuItem<AlertEventKind>(
                        value: AlertEventKind.comment,
                        child: Text('Комментарий'),
                      ),
                    ],
                    child: Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: DpColors.line),
                      ),
                      child: const Icon(Icons.more_horiz_rounded, size: 20),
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

  static const ButtonStyle _actionStyle = ButtonStyle(
    minimumSize: WidgetStatePropertyAll<Size>(Size(0, 40)),
    padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(EdgeInsets.symmetric(horizontal: 12)),
    textStyle: WidgetStatePropertyAll<TextStyle>(TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
    iconSize: WidgetStatePropertyAll<double>(17),
  );

  static Widget _action({
    required IconData icon,
    required String label,
    VoidCallback? onPressed,
  }) =>
      OutlinedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label),
        style: _actionStyle.copyWith(
          foregroundColor: const WidgetStatePropertyAll<Color>(DpColors.ink),
        ),
      );

  static Widget _filledAction({
    required IconData icon,
    required String label,
    VoidCallback? onPressed,
  }) =>
      FilledButton.icon(
        onPressed: onPressed,
        icon: Icon(icon),
        label: Text(label),
        style: _actionStyle.copyWith(
          backgroundColor: const WidgetStatePropertyAll<Color>(DpColors.seed),
        ),
      );
}

/// Чип «внесено офлайн»: значение пришло из очереди устройства позже замера.
class _OfflineChip extends StatelessWidget {
  const _OfflineChip();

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
            Icon(Icons.cloud_upload_outlined, size: 12, color: DpColors.amber),
            SizedBox(width: 4),
            Text(
              'внесено офлайн',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: DpColors.amber),
            ),
          ],
        ),
      );
}

/// ------------------------------------------------------------- утилиты

/// Телефон для ссылки tel: — только цифры и ведущий «+».
String dialNumber(String raw) => raw.replaceAll(RegExp(r'[^\d+]'), '');

/// Диалог комментария куратора. Возвращает текст или null, если отменён.
Future<String?> promptComment(BuildContext context, {String? patientFio}) {
  final TextEditingController controller = TextEditingController();
  final NavigatorState navigator = Navigator.of(context);
  return showDialog<String>(
    context: context,
    builder: (BuildContext c) => AlertDialog(
      title: Text(patientFio == null ? 'Комментарий' : 'Комментарий · $patientFio'),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: controller,
          autofocus: true,
          minLines: 2,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText: 'Например: на связи, АД измерил повторно, пришёл к врачу в плановом порядке',
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => navigator.pop(), child: const Text('Отмена')),
        FilledButton(
          onPressed: () {
            final String text = controller.text.trim();
            if (text.isEmpty) return;
            navigator.pop(text);
          },
          child: const Text('Сохранить'),
        ),
      ],
    ),
  ).whenComplete(controller.dispose);
}
