/// Экран «Пороги и цели врача» для пациента: что назначил врач, карточка
/// учёта и список сигналов. Приложение не диагностирует — здесь только
/// пороги врача и факт их пересечения.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../state/stores.dart';
import '../../widgets/common.dart';

class PatientPlanScreen extends StatelessWidget {
  const PatientPlanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = PatientScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Пороги и цели врача')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: <Widget>[
          if (store.loading && store.patient == null)
            const Padding(
              padding: EdgeInsets.only(top: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (store.error != null && store.patient == null)
            ErrorPanel(message: store.error!, onRetry: store.load)
          else ...<Widget>[
            _PlanIntro(plan: store.plan),
            const SectionHeader('Мои пороги'),
            if (store.plan.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text(
                    'Порогов пока нет. Как только лечащий врач их назначит, '
                    'они появятся здесь и дневник начнёт подсвечивать границы.',
                    style: TextStyle(fontSize: 13.5, height: 1.4, color: DpColors.muted),
                  ),
                ),
              )
            else
              for (final MetricSetting s in store.plan.settings)
                if (s.enabled) _MetricCard(setting: s),
            if (store.patient != null) ...<Widget>[
              const SectionHeader('Карточка учёта'),
              _PatientCard(patient: store.patient!),
            ],
            const SectionHeader('Мои сигналы'),
            _AlertsList(alerts: store.myAlerts),
            const SizedBox(height: 16),
            const Text(
              'PDF-отчёт к приёму формирует куратор.',
              style: TextStyle(fontSize: 12, color: DpColors.muted),
            ),
            const SizedBox(height: 12),
            const DisclaimerNote(),
          ],
        ],
      ),
    );
  }
}

/// Пресет и подпись врача, который его назначил.
class _PlanIntro extends StatelessWidget {
  const _PlanIntro({required this.plan});

  final ThresholdPlan plan;

  @override
  Widget build(BuildContext context) {
    final doctor = plan.updatedByName;
    final updatedAt = plan.updatedAt;
    final String subtitle;
    if (doctor != null) {
      subtitle = updatedAt == null
          ? 'установил(а): $doctor'
          : 'установил(а): $doctor, ${fmtDate(updatedAt.toLocal())}';
    } else {
      subtitle = 'пороги назначит лечащий врач';
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            plan.preset.label,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: DpColors.ink),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 13, color: DpColors.muted),
          ),
          if (plan.comment != null) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: DpColors.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: DpColors.line),
              ),
              child: Text(
                plan.comment!,
                style: const TextStyle(fontSize: 13, height: 1.4, color: DpColors.ink),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Карточка одной метрики: цели, шкала границ и цветовая полоса.
class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.setting});

  final MetricSetting setting;

  String get _targetText {
    final low = setting.targetLow;
    final high = setting.targetHigh;
    if (low == null && high == null) return 'не задано';
    if (low != null && high != null) {
      return '${formatValue(setting.metric, low)}–${formatValue(setting.metric, high)}';
    }
    if (high != null) return 'до ${formatValue(setting.metric, high)}';
    return 'от ${formatValue(setting.metric, low)}';
  }

  @override
  Widget build(BuildContext context) {
    final metric = setting.metric;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '${metric.short} · ${metric.unit}',
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: DpColors.ink),
            ),
            const SizedBox(height: 10),
            Text(
              'Целевое: $_targetText ${metric.unit}',
              style: const TextStyle(fontSize: 13.5, color: DpColors.ink),
            ),
            const SizedBox(height: 4),
            Text(
              setting.rule.scaleText,
              style: const TextStyle(fontSize: 12, height: 1.35, color: DpColors.muted),
            ),
            const SizedBox(height: 12),
            _ScaleBar(rule: setting.rule),
          ],
        ),
      ),
    );
  }
}

/// Пять полос: красная / жёлтая / зелёная / жёлтая / красная с подписями.
class _ScaleBar extends StatelessWidget {
  const _ScaleBar({required this.rule});

  final ThresholdRule rule;

  @override
  Widget build(BuildContext context) {
    const List<Zone> zones = <Zone>[Zone.red, Zone.yellow, Zone.green, Zone.yellow, Zone.red];
    final List<String> labels = <String>[
      if (rule.critLow != null) '≤ ${trimNum(rule.critLow!)}' else '—',
      if (rule.warnLow != null) '≤ ${trimNum(rule.warnLow!)}' else '—',
      Zone.green.label,
      if (rule.warnHigh != null) '≥ ${trimNum(rule.warnHigh!)}' else '—',
      if (rule.critHigh != null) '≥ ${trimNum(rule.critHigh!)}' else '—',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            for (final Zone z in zones)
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

/// Данные диспансерного учёта — то, что видит пациент о своей карте.
class _PatientCard extends StatelessWidget {
  const _PatientCard({required this.patient});

  final Patient patient;

  @override
  Widget build(BuildContext context) {
    final visit = patient.nextVisitAt;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              patient.fio,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: DpColors.ink),
            ),
            const SizedBox(height: 8),
            _InfoLine(
              icon: Icons.cake_outlined,
              text: fmtAge(patient.ageAt(DateTime.now())),
            ),
            _InfoLine(icon: Icons.map_outlined, text: 'Участок №${patient.district}'),
            _InfoLine(
              icon: Icons.description_outlined,
              text: patient.diagnosis.isEmpty
                  ? patient.icd10
                  : '${patient.icd10} ${patient.diagnosis}'.trim(),
            ),
            _InfoLine(
              icon: Icons.event_available_outlined,
              text: visit == null
                  ? 'следующий приём не назначен'
                  : 'следующий приём: ${fmtDateNum(visit.toLocal())}',
            ),
            if (patient.curatorName != null)
              _InfoLine(icon: Icons.support_agent_outlined, text: 'куратор: ${patient.curatorName}'),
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
                style: const TextStyle(fontSize: 13.5, height: 1.35, color: DpColors.ink),
              ),
            ),
          ],
        ),
      );
}

/// Сигналы пациента: значение вышло за пороги врача, куратор уведомлён.
class _AlertsList extends StatelessWidget {
  const _AlertsList({required this.alerts});

  final List<Alert> alerts;

  @override
  Widget build(BuildContext context) {
    if (alerts.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(14),
          child: Text(
            'Сигналов не было.',
            style: TextStyle(fontSize: 13.5, color: DpColors.muted),
          ),
        ),
      );
    }
    return Card(
      child: Column(
        children: <Widget>[
          for (final Alert a in alerts)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 96,
                    child: Text(
                      fmtDateTime(a.createdAt.toLocal()),
                      style: const TextStyle(fontSize: 12.5, color: DpColors.muted),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          a.headline,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: DpColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          a.status.label,
                          style: const TextStyle(fontSize: 12, color: DpColors.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  ZoneBadge(a.zone, compact: true),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
