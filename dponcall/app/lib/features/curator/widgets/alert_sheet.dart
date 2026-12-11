/// Шторка деталей сигнала: что именно вышло за границы врача, контекст записи,
/// таймлайн действий куратора и закрытие сигнала.
///
/// Шторка слушает стор: после каждого действия сервер возвращает обновлённый
/// сигнал, и таймлайн перерисовывается без закрытия экрана.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';

import '../../../core/launch_url.dart';
import '../../../core/theme.dart';
import '../../../state/stores.dart';
import '../../../widgets/common.dart';

class AlertDetailsSheet extends StatefulWidget {
  const AlertDetailsSheet({required this.alert, required this.store, super.key});

  final Alert alert;
  final CuratorStore store;

  /// Открывает шторку поверх рабочего экрана куратора.
  static Future<void> show(
    BuildContext context, {
    required Alert alert,
    required CuratorStore store,
  }) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: DpColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
        builder: (BuildContext c) => AlertDetailsSheet(alert: alert, store: store),
      );

  @override
  State<AlertDetailsSheet> createState() => _AlertDetailsSheetState();
}

class _AlertDetailsSheetState extends State<AlertDetailsSheet> {
  final TextEditingController _comment = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Полные детали (таймлайн, контекст) тянутся отдельно от карточки очереди.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.store.openDetail(widget.alert);
    });
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  /// Серверная версия сигнала, если она уже загружена для этого id.
  Alert get _current {
    final Alert? selected = widget.store.selected;
    return (selected != null && selected.id == widget.alert.id) ? selected : widget.alert;
  }

  Future<void> _act(AlertEventKind kind, {String? note, bool closeSheet = false}) async {
    final NavigatorState navigator = Navigator.of(context);
    setState(() => _busy = true);
    final bool ok = await widget.store.act(_current, kind, note: note);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok && closeSheet) navigator.pop();
  }

  Future<void> _addComment() async {
    final String text = _comment.text.trim();
    if (text.isEmpty) return;
    await _act(AlertEventKind.comment, note: text);
    if (!mounted) return;
    _comment.clear();
  }

  Future<void> _openReport(Alert alert) async {
    await launchInNewTab(widget.store.reportUrl(alert.patientId, days: 30));
  }

  @override
  Widget build(BuildContext context) {
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: ListenableBuilder(
        listenable: widget.store,
        builder: (BuildContext context, Widget? _) {
          final Alert alert = _current;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _header(alert),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      _readingCard(alert),
                      _patientCard(alert),
                      _exceedances(alert),
                      if (alert.context != null) _contextBlock(alert.context!),
                      if (alert.outcome != null) _outcomeBlock(alert.outcome!),
                      _timeline(alert),
                      if (widget.store.error != null)
                        ErrorPanel(message: widget.store.error!),
                      const SizedBox(height: 6),
                      const DisclaimerNote(
                        text: 'Приложение фиксирует значения и сравнивает их с порогами врача. '
                            'Решения о маршруте и лечении принимает медицинский работник.',
                      ),
                    ],
                  ),
                ),
              ),
              _footer(alert),
            ],
          );
        },
      ),
    );
  }

  // ------------------------------------------------------------- шапка

  Widget _header(Alert alert) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    alert.patientFio,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${alert.status.label} · ${alert.status.hint}',
                    style: const TextStyle(fontSize: 12.5, color: DpColors.muted),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Закрыть',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
      );

  /// Значение, вынесшее сигнал в красную зону, и сколько оно ждёт.
  Widget _readingCard(Alert alert) {
    final DateTime now = DateTime.now();
    final int slaMinutes = SessionScope.of(context).slaMinutes;
    final bool overdue = alert.isOverdue(now, minutes: slaMinutes);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: alert.zone.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: alert.zone.fg.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  alert.headline,
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    height: 1.1,
                    color: alert.zone.fg,
                  ),
                ),
              ),
              ZoneBadge(alert.zone, compact: true),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: <Widget>[
              Text(
                'Сигнал создан ${fmtDateTime(alert.createdAt.toLocal())}',
                style: const TextStyle(fontSize: 12.5, color: DpColors.muted),
              ),
              Text(
                overdue
                    ? 'Ждёт ${fmtDuration(alert.waitingFor(now))} · SLA $slaMinutes мин просрочен'
                    : 'Ждёт ${fmtDuration(alert.waitingFor(now))} · SLA $slaMinutes мин',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: overdue ? DpColors.red : DpColors.muted,
                ),
              ),
              if (alert.wasOffline)
                const Text(
                  'внесено офлайн',
                  style: TextStyle(fontSize: 12.5, color: DpColors.amber, fontWeight: FontWeight.w700),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _patientCard(Alert alert) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: DpColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: DpColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _kv('Телефон пациента', fmtPhone(alert.patientPhone)),
              _kv('Участок', alert.patientDistrict == null ? '—' : '№${alert.patientDistrict}'),
              _kv('Карта пациента', alert.patientId),
              if (alert.riskGroup != null)
                _kv('Группа риска', '${alert.riskGroup!.code} · ${alert.riskGroup!.label}'),
            ],
          ),
        ),
      );

  Widget _kv(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: 140,
              child: Text(
                label,
                style: const TextStyle(fontSize: 12.5, color: DpColors.muted, height: 1.3),
              ),
            ),
            Expanded(
              child: Text(
                value,
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.3),
              ),
            ),
          ],
        ),
      );

  /// Построчное объяснение: какие границы врача нарушены.
  Widget _exceedances(Alert alert) {
    if (alert.exceedances.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const SectionHeader(
            'Что вышло за границы врача',
            subtitle: 'Пороги назначает врач по каждому пациенту; приложение только сравнивает.',
          ),
          for (final Exceedance e in alert.exceedances)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Icon(Icons.circle, size: 8, color: e.zone.fg),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      e.explanation,
                      style: const TextStyle(fontSize: 13.5, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _contextBlock(String contextText) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SectionHeader('Контекст записи'),
            Text(contextText, style: const TextStyle(fontSize: 13.5, height: 1.4)),
          ],
        ),
      );

  Widget _outcomeBlock(String outcome) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const SectionHeader('Итог обработки'),
            Text(outcome, style: const TextStyle(fontSize: 13.5, height: 1.4)),
          ],
        ),
      );

  // --------------------------------------------------------- таймлайн

  Widget _timeline(Alert alert) {
    final List<AlertEvent> events = alert.events.toList(growable: false)
      ..sort((AlertEvent a, AlertEvent b) => a.createdAt.compareTo(b.createdAt));
    if (events.isEmpty) return const SizedBox.shrink();
    final DateTime now = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SectionHeader('История обработки'),
        for (final AlertEvent e in events)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Column(
                  children: <Widget>[
                    Icon(
                      _eventIcon(e.kind),
                      size: 16,
                      color: _eventColor(e.kind),
                    ),
                  ],
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${e.kind.label} · ${relTime(e.createdAt.toLocal(), now)}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.3),
                      ),
                      Text(
                        e.actorName == null
                            ? fmtDateTime(e.createdAt.toLocal())
                            : '${e.actorName!} · ${fmtDateTime(e.createdAt.toLocal())}',
                        style: const TextStyle(fontSize: 12, color: DpColors.muted, height: 1.3),
                      ),
                      if (e.note != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            e.note!,
                            style: const TextStyle(fontSize: 13, height: 1.35, color: DpColors.ink),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  static IconData _eventIcon(AlertEventKind kind) => switch (kind) {
        AlertEventKind.created => Icons.flag_outlined,
        AlertEventKind.callAttempt => Icons.call_outlined,
        AlertEventKind.noAnswer => Icons.call_missed_outlined,
        AlertEventKind.reached => Icons.phone_in_talk_outlined,
        AlertEventKind.advice => Icons.menu_book_outlined,
        AlertEventKind.routedDoctor => Icons.medical_services_outlined,
        AlertEventKind.extraVisit => Icons.event_available_outlined,
        AlertEventKind.routedSmp => Icons.local_hospital_outlined,
        AlertEventKind.ambulance => Icons.emoji_transportation_outlined,
        AlertEventKind.resolved => Icons.task_alt_rounded,
        AlertEventKind.falseAlarm => Icons.report_gmailerrorred_outlined,
        AlertEventKind.syncedFromOffline => Icons.cloud_upload_outlined,
        AlertEventKind.comment => Icons.chat_bubble_outline_rounded,
      };

  static Color _eventColor(AlertEventKind kind) => switch (kind) {
        AlertEventKind.resolved => DpColors.green,
        AlertEventKind.falseAlarm => DpColors.muted,
        AlertEventKind.ambulance || AlertEventKind.routedSmp => DpColors.red,
        _ => DpColors.seed,
      };

  // ------------------------------------------------------------ подвал

  Widget _footer(Alert alert) {
    final bool closed = !alert.status.isOpen;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
      decoration: const BoxDecoration(
        color: DpColors.card,
        border: Border(top: BorderSide(color: DpColors.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TextField(
            controller: _comment,
            minLines: 1,
            maxLines: 3,
            textInputAction: TextInputAction.newline,
            decoration: const InputDecoration(
              hintText: 'Комментарий куратора (что сказал пациенту, договорённости)',
              isDense: true,
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _addComment,
                  icon: const Icon(Icons.note_add_outlined, size: 18),
                  label: const Text('Комментарий'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => _openReport(alert),
                  icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                  label: const Text('PDF-отчёт пациента'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  onPressed: (_busy || closed) ? null : () => _act(AlertEventKind.resolved, closeSheet: true),
                  icon: const Icon(Icons.task_alt_rounded, size: 18),
                  label: const Text('Закрыт: разобран'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    backgroundColor: DpColors.green,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: (_busy || closed) ? null : () => _act(AlertEventKind.falseAlarm, closeSheet: true),
                  icon: const Icon(Icons.report_gmailerrorred_outlined, size: 18),
                  label: const Text('Ложная тревога'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    foregroundColor: DpColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
