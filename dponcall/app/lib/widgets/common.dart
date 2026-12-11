/// Общие кирпичики интерфейса: бейджи зон, карточки показателя, статус
/// синхронизации, заглушки и ошибки.
///
/// `use_null_aware_elements` гасится по файлу: там, где по условию добавляется
/// несколько виджетов подряд (отступ + подпись), null-aware элемент не выразителен.
library;

// ignore_for_file: use_null_aware_elements

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Цветная метка зоны: «в ваших границах» / «наблюдение» / «вне порогов».
class ZoneBadge extends StatelessWidget {
  const ZoneBadge(this.zone, {super.key, this.text, this.compact = false});

  final Zone zone;
  final String? text;
  final bool compact;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 3 : 5),
        decoration: BoxDecoration(
          color: zone.bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: zone.fg.withValues(alpha: 0.25)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(zone.icon, size: compact ? 13 : 15, color: zone.fg),
            SizedBox(width: compact ? 4 : 6),
            // В узкой колонке карточки сигнатуры место ограничено Wrap'ом:
            // без Flexible подпись «вне порогов» вылезала за край (жёлто-чёрные
            // полосы в панели куратора).
            Flexible(
              child: Text(
                text ?? zone.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: zone.fg,
                  fontWeight: FontWeight.w700,
                  fontSize: compact ? 11.5 : 13,
                ),
              ),
            ),
          ],
        ),
      );
}

/// Крупная карточка показателя для KPI и шапки пациента.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    this.note,
    this.color,
    this.trailing,
    this.onTap,
  });

  final String label;
  final String value;
  final String? note;
  final Color? color;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Подпись под значением: null — и виджета нет вовсе.
  Widget? get noteWidget => note == null
      ? null
      : Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(note!, style: const TextStyle(fontSize: 11.5, color: DpColors.muted)),
        );

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: DpColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: DpColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(fontSize: 12.5, color: DpColors.muted, height: 1.25),
                    ),
                  ),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 6),
              Text(
                value,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  height: 1.05,
                  color: color ?? DpColors.ink,
                ),
              ),
              ?noteWidget,
            ],
          ),
        ),
      );
}

/// Заголовок раздела экрана.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.subtitle});

  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: DpColors.ink),
                  ),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        subtitle!,
                        style: const TextStyle(fontSize: 12, color: DpColors.muted, height: 1.3),
                      ),
                    ),
                ],
              ),
            ),
            if (action != null) action!,
          ],
        ),
      );
}

/// Плашка «нет интернета / ждёт отправки» — честный статус для пациента.
class SyncPill extends StatelessWidget {
  const SyncPill({
    super.key,
    required this.pending,
    required this.online,
    this.lastSyncAt,
    this.onTap,
  });

  final int pending;
  final bool online;
  final DateTime? lastSyncAt;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData icon, String text) = !online
        ? (DpColors.amberSoft, DpColors.amber, Icons.wifi_off_rounded, pending > 0
            ? 'Офлайн: $pending ждёт отправки'
            : 'Офлайн: данные из памяти устройства')
        : pending > 0
            ? (DpColors.amberSoft, DpColors.amber, Icons.sync_rounded, 'Отправляем: $pending')
            : (DpColors.greenSoft, DpColors.green, Icons.cloud_done_rounded, lastSyncAt == null
                ? 'Синхронизировано'
                : 'Синхронизировано в ${fmtClock(lastSyncAt!.toLocal())}');

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 6),
              Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Пустое состояние с понятным следующим шагом.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.title, this.message, this.icon, this.action});

  final String title;
  final String? message;
  final IconData? icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon ?? Icons.inbox_outlined, size: 40, color: DpColors.muted.withValues(alpha: 0.6)),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: DpColors.ink),
              ),
              if (message != null) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 13, color: DpColors.muted, height: 1.4),
                ),
              ],
              if (action != null) ...<Widget>[const SizedBox(height: 14), action!],
            ],
          ),
        ),
      );
}

/// Ошибка + кнопка повтора (сеть отваливается в демо нарочно часто).
class ErrorPanel extends StatelessWidget {
  const ErrorPanel({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: DpColors.redSoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: DpColors.red.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: <Widget>[
            const Icon(Icons.error_outline_rounded, color: DpColors.red),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: const TextStyle(fontSize: 13, color: DpColors.red, height: 1.35),
              ),
            ),
            if (onRetry != null)
              TextButton(onPressed: onRetry, child: const Text('Повторить')),
          ],
        ),
      );
}

/// Маленькая подпись «N мин назад» с просветкой к порогу SLA.
class WaitingChip extends StatelessWidget {
  const WaitingChip({super.key, required this.waiting, required this.overdue});

  final Duration waiting;
  final bool overdue;

  @override
  Widget build(BuildContext context) {
    final fg = overdue ? DpColors.red : DpColors.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: overdue ? DpColors.redSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: overdue ? DpColors.red.withValues(alpha: 0.3) : DpColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.schedule_rounded, size: 12, color: fg),
          const SizedBox(width: 4),
          Text(
            overdue ? 'SLA просрочен · ${fmtDuration(waiting)}' : fmtDuration(waiting),
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg),
          ),
        ],
      ),
    );
  }
}

/// Дисклеймер «не диагностика» — обязателен и на экране, и в отчёте.
class DisclaimerNote extends StatelessWidget {
  const DisclaimerNote({super.key, this.text});

  final String? text;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFEEF3F7),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Icon(Icons.info_outline_rounded, size: 15, color: DpColors.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text ??
                    'Приложение фиксирует значения и сравнивает их с порогами, которые '
                    'установил врач. Оно не ставит диагнозы и не назначает лечение.',
                style: const TextStyle(fontSize: 11.5, color: DpColors.muted, height: 1.35),
              ),
            ),
          ],
        ),
      );
}
