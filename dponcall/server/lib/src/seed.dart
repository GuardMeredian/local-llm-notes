/// Детерминированный генератор демо-данных.
///
/// Сид фиксирован, поэтому «красные зоны», приверженность и KPI на демо
/// выглядят одинаково при каждом запуске, но при этом правдоподобно:
/// утренние подъёмы давления, кризы у высокого риска, пациенты, которые
/// бросили вести дневник, и уже разобранные куратором сигналы.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dponcall_shared/dponcall_shared.dart';

import 'repository.dart';

/// Смещение местной зоны (Самара, UTC+4) при генерации времени замеров.
const Duration _zone = Duration(hours: 4);

class DemoAccount {
  const DemoAccount(this.role, this.login, this.name);
  final Role role;
  final String login;
  final String name;

  Map<String, String> toJson() => {
        'role': role.label,
        'login': login,
        'name': name,
      };
}

class SeedResult {
  const SeedResult({
    required this.patients,
    required this.measurements,
    required this.alerts,
    required this.accounts,
  });

  final int patients;
  final int measurements;
  final int alerts;
  final List<DemoAccount> accounts;
}

class Seeder {
  Seeder(this.repository, {this.seed = 20261210, this.days = 60, this.password = defaultPassword});

  /// Пароль всех демо-доступов.
  static const String defaultPassword = 'demo';

  final Repository repository;
  final int seed;
  final int days;

  /// Единый пароль для демо-доступа. В реальной системе — интеграция с IAM.
  final String password;

  static const List<String> _surnamesF = [
    'Иванова', 'Петрова', 'Смирнова', 'Кузнецова', 'Соколова', 'Попова', 'Лебедева',
    'Козлова', 'Новикова', 'Морозова', 'Волкова', 'Алексеева', 'Фёдорова', 'Павлова',
    'Семёнова', 'Голубева', 'Виноградова', 'Богданова', 'Тарасова', 'Громова',
  ];
  static const List<String> _surnamesM = [
    'Иванов', 'Петров', 'Смирнов', 'Кузнецов', 'Соколов', 'Попов', 'Лебедев',
    'Козлов', 'Новиков', 'Морозов', 'Волков', 'Алексеев', 'Фёдоров', 'Павлов',
    'Семёнов', 'Голубев', 'Виноградов', 'Богданов', 'Тарасов', 'Громов',
  ];
  static const List<String> _namesF = [
    'Анна', 'Ольга', 'Мария', 'Елена', 'Татьяна', 'Наталья', 'Ирина', 'Светлана',
    'Людмила', 'Галина', 'Вера', 'Надежда', 'Ксения', 'Дарья', 'Юлия', 'Оксана',
    'Валентина', 'Полина', 'Маргарита', 'Зоя',
  ];
  static const List<String> _namesM = [
    'Сергей', 'Андрей', 'Алексей', 'Дмитрий', 'Николай', 'Владимир', 'Михаил',
    'Юрий', 'Олег', 'Игорь', 'Виктор', 'Павел', 'Роман', 'Эдуард', 'Геннадий',
    'Анатолий', 'Борис', 'Виталий', 'Денис', 'Кирилл',
  ];
  static const List<String> _patroF = [
    'Александровна', 'Владимировна', 'Сергеевна', 'Николаевна', 'Алексеевна',
    'Петровна', 'Михайловна', 'Ивановна', 'Дмитриевна', 'Анатольевна',
  ];
  static const List<String> _patroM = [
    'Александрович', 'Владимирович', 'Сергеевич', 'Николаевич', 'Алексеевич',
    'Петрович', 'Михайлович', 'Иванович', 'Дмитриевич', 'Анатольевич',
  ];

  static const Map<String, String> _translit = {
    'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ё': 'e', 'ж': 'zh',
    'з': 'z', 'и': 'i', 'й': 'y', 'к': 'k', 'л': 'l', 'м': 'm', 'н': 'n', 'о': 'o',
    'п': 'p', 'р': 'r', 'с': 's', 'т': 't', 'у': 'u', 'ф': 'f', 'х': 'kh', 'ц': 'ts',
    'ч': 'ch', 'ш': 'sh', 'щ': 'shch', 'ъ': '', 'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu',
    'я': 'ya',
  };

  static String loginFor(String fio) {
    final surname = fio.split(' ').first.toLowerCase();
    final initial = fio.split(' ').length > 1 ? fio.split(' ')[1][0] : '';
    final sb = StringBuffer();
    for (final ch in surname.split('')) {
      sb.write(_translit[ch] ?? ch);
    }
    var ini = '';
    for (final ch in initial.toLowerCase().split('')) {
      ini += _translit[ch] ?? ch;
    }
    return '$sb.$ini';
  }

  SeedResult run() {
    final rng = Rng(seed);
    final now = DateTime.now().toUtc();

    // ----------------------------------------------------------- персонал
    final curators = <MapEntry<String, String>>[];
    const curatorNames = ['Медсестра-куратор Ирина Соколова', 'Медсестра-куратор Павел Громов'];
    for (var i = 0; i < curatorNames.length; i++) {
      final id = 'u_cur_${i + 1}';
      repository.insertUser(
        id: id,
        login: 'curator${i + 1}',
        role: Role.curator,
        name: curatorNames[i].replaceFirst('Медсестра-куратор ', ''),
        passwordHash: hashOf(password, 'salt_$id'),
        salt: 'salt_$id',
        district: '${i + 1}',
        phone: '+7927000000${i + 1}',
      );
      curators.add(MapEntry(id, curatorNames[i].replaceFirst('Медсестра-куратор ', '')));
    }

    final doctors = <MapEntry<String, String>>[];
    const doctorNames = ['Кардиолог Ольга Ветрова', 'Эндокринолог Андрей Логинов'];
    for (var i = 0; i < doctorNames.length; i++) {
      final id = 'u_doc_${i + 1}';
      repository.insertUser(
        id: id,
        login: 'doctor${i + 1}',
        role: Role.doctor,
        name: doctorNames[i].replaceFirst('Кардиолог ', '').replaceFirst('Эндокринолог ', ''),
        passwordHash: hashOf(password, 'salt_$id'),
        salt: 'salt_$id',
        district: '${i + 1}',
        phone: '+7927111000${i + 1}',
      );
      doctors.add(MapEntry(id, doctorNames[i].replaceFirst('Кардиолог ', '').replaceFirst('Эндокринолог ', '')));
    }

    // ---------------------------------------------------------- пациенты
    final usedLogins = <String>{'curator1', 'curator2', 'doctor1', 'doctor2'};
    var measurementCount = 0;
    var alertCount = 0;
    final accounts = <DemoAccount>[
      for (final c in curators) DemoAccount(Role.curator, 'curator${curators.indexOf(c) + 1}', c.value),
      for (final d in doctors) DemoAccount(Role.doctor, 'doctor${doctors.indexOf(d) + 1}', d.value),
    ];

    const cohort = 26;
    for (var i = 0; i < cohort; i++) {
      final isFemale = rng.chance(0.58);
      final surname = isFemale ? rng.pick(_surnamesF) : rng.pick(_surnamesM);
      final name = isFemale ? rng.pick(_namesF) : rng.pick(_namesM);
      final patro = isFemale ? rng.pick(_patroF) : rng.pick(_patroM);
      final fio = '$surname $name $patro';
      final patientId = 'p_${(i + 1).toString().padLeft(2, '0')}';
      final risk = switch (i % 5) {
        0 || 1 => RiskGroup.one,
        2 || 3 => RiskGroup.two,
        _ => RiskGroup.three,
      };
      final preset = switch (i % 7) {
        0 => ThresholdPreset.diabetes,
        1 || 2 => ThresholdPreset.combined,
        _ => ThresholdPreset.hypertension,
      };
      final birthYear = rng.intRange(1938, 1978);
      final birthDate = DateTime.utc(birthYear, rng.intRange(1, 12), rng.intRange(1, 28));
      final doctor = preset == ThresholdPreset.diabetes && i % 7 == 0 ? doctors[1] : doctors[i % 2];
      final curator = curators[i % curators.length];

      final patient = Patient(
        id: patientId,
        fio: fio,
        birthDate: birthDate,
        sex: isFemale ? 'F' : 'M',
        cardNo: '${400000 + i * 137}',
        icd10: switch (preset) {
          ThresholdPreset.hypertension => 'I10',
          ThresholdPreset.diabetes => 'E11',
          ThresholdPreset.combined => 'I10, E11',
        },
        diagnosis: switch (preset) {
          ThresholdPreset.hypertension => 'Гипертоническая болезнь',
          ThresholdPreset.diabetes => 'Сахарный диабет 2 типа',
          ThresholdPreset.combined => 'Гипертоническая болезнь, сахарный диабет 2 типа',
        },
        riskGroup: risk,
        district: '${(i % 8) + 1}',
        phone: '+7927${(1000000 + i * 3137).toString().padLeft(7, '0').substring(0, 7)}',
        curatorId: curator.key,
        doctorId: doctor.key,
        curatorName: curator.value,
        doctorName: doctor.value,
        onAccountSince: now.subtract(Duration(days: rng.intRange(70, 800))),
        nextVisitAt: now.add(Duration(days: rng.intRange(3, 70))),
        preset: preset,
        note: i % 9 == 0 ? 'Живёт один, доверенный телефон дочери указан в карте.' : null,
      );

      // План врача: базовый пресет, у части пациентов врач ужесточил цель.
      var plan = ZoneEngine.presetPlan(preset, doctorName: doctor.value);
      if (risk == RiskGroup.three && rng.chance(0.5)) {
        plan = ThresholdPlan(
          settings: [
            for (final s in plan.settings)
              s.metric == MetricType.bpSystolic
                  ? s.copyWith(rule: const ThresholdRule(warnLow: 105, critLow: 95, warnHigh: 135, critHigh: 170), targetHigh: 134)
                  : s,
          ],
          preset: preset,
          updatedByName: doctor.value,
          updatedAt: now.subtract(Duration(days: rng.intRange(10, 200))),
          comment: 'Ужесточены цели после перенесённого криза.',
        );
      }

      repository.insertPatient(
        patient,
        planJson: jsonEncodePlan(plan),
        planUpdatedAt: plan.updatedAt ?? now.subtract(Duration(days: rng.intRange(20, 300))),
        planUpdatedBy: doctor.value,
        planComment: plan.comment,
      );

      final userId = 'u_pt_${(i + 1).toString().padLeft(2, '0')}';
      final login = _uniqueLogin(loginFor(fio), usedLogins);
      repository.insertUser(
        id: userId,
        login: login,
        role: Role.patient,
        name: fio,
        passwordHash: hashOf(password, 'salt_$userId'),
        salt: 'salt_$userId',
        phone: patient.phone,
        patientId: patientId,
        district: patient.district,
      );
      accounts.add(DemoAccount(Role.patient, login, fio));

      // ---------------------------------------------- история дневника
      final diligence = switch (risk) {
        RiskGroup.one => rng.range(0.25, 0.8),
        RiskGroup.two => rng.range(0.4, 0.9),
        RiskGroup.three => rng.range(0.5, 0.95),
      };
      // Часть пациентов «отвалилась»: у них есть записи только за последние
      // dropoutAfterDays дней — это видно в приверженности куратору.
      final dropoutAfterDays = rng.chance(0.18) ? rng.intRange(6, 25) : days + 1;
      final baseSys = switch (risk) {
        RiskGroup.one => rng.gaussian(127, 5),
        RiskGroup.two => rng.gaussian(141, 6),
        RiskGroup.three => rng.gaussian(157, 8),
      };
      final baseGlu = rng.chance(0.5) ? rng.gaussian(6.3, 0.5) : rng.gaussian(8.6, 0.9);
      final crisisChance = switch (risk) {
        RiskGroup.one => 0.012,
        RiskGroup.two => 0.028,
        RiskGroup.three => 0.055,
      };

      var patientMeasurements = 0;
      for (var d = days; d >= 0; d--) {
        // d — сколько дней назад; всё, что старше срока отвала, пропускаем.
        if (d > dropoutAfterDays) continue;
        final dayDate = now.subtract(Duration(days: d));
        final localDay = DateTime.utc(dayDate.year, dayDate.month, dayDate.day);
        final entries = rng.chance(diligence) ? (rng.chance(0.42) ? 2 : 1) : 0;
        for (var e = 0; e < entries; e++) {
          final isMorning = e == 0;
          final hourLocal = isMorning ? rng.intRange(6, 9) : rng.intRange(19, 22);
          final minuteLocal = rng.intRange(0, 59);
          final takenLocal = localDay.add(Duration(hours: hourLocal, minutes: minuteLocal));
          final takenUtc = takenLocal.subtract(_zone);

          var sys = baseSys + (isMorning ? rng.range(2, 11) : rng.range(-6, 3));
          sys += rng.gaussian(0, 4.5);
          if (rng.chance(crisisChance)) sys += rng.range(28, 55);
          var dia = sys * 0.60 + rng.gaussian(0, 2.6);
          if (sys > 175) dia += rng.range(4, 14);
          final pulse = rng.gaussian(74, 8);

          final values = ReadingValues(
            type: ReadingType.bp,
            systolic: sys.roundToDouble().clamp(85, 235),
            diastolic: dia.roundToDouble().clamp(45, 135),
            pulse: pulse.roundToDouble().clamp(45, 150),
            contextId: sys > 175 ? rng.pick(['headache', 'dizzy', 'chest', 'meds_skipped']) : (isMorning ? 'morning' : null),
          );
          _saveReading(patient, plan, values, takenUtc, rng, source: 'manual');
          patientMeasurements++;
        }

        if (preset != ThresholdPreset.hypertension && rng.chance(diligence * 0.85)) {
          final takenLocal = localDay.add(Duration(hours: rng.intRange(6, 8), minutes: rng.intRange(0, 59)));
          final takenUtc = takenLocal.subtract(_zone);
          var g = baseGlu + rng.gaussian(0, 0.6);
          var ctx = 'fasting';
          if (rng.chance(0.25)) {
            g += rng.range(1.2, 3.2);
            ctx = 'after_meal';
          }
          if (rng.chance(0.03)) g = rng.range(12.6, 17.5); // гипергликемия
          if (rng.chance(0.025)) g = rng.range(2.8, 3.6); // гипогликемия — красная снизу
          final values = ReadingValues(
            type: ReadingType.glucose,
            glucose: double.parse(g.toStringAsFixed(1)),
            contextId: g < 4 ? 'shaky' : ctx,
          );
          _saveReading(patient, plan, values, takenUtc, rng, source: 'manual');
          patientMeasurements++;
        }
      }
      measurementCount += patientMeasurements;

      // ------------------------------------ вызовы СМП из медкарты
      final redLast30 = repository.alertsForPatient(patientId, from: now.subtract(const Duration(days: 30)))
          .where((Alert a) => a.zone == Zone.red)
          .length;
      final smp30 = switch (risk) {
        RiskGroup.one => rng.chance(0.06) ? 1 : 0,
        RiskGroup.two => rng.chance(0.16 + redLast30 * 0.05) ? 1 : 0,
        RiskGroup.three => rng.intRange(0, 2) + (redLast30 > 2 ? 1 : 0),
      };
      final smpPrev = (smp30 + (rng.chance(0.55) ? rng.intRange(0, 2) : 0)).clamp(0, 6);
      repository.database.db.execute(
        'UPDATE patients SET smp_calls_30d = ?, smp_calls_prev_30d = ? WHERE id = ?',
        [smp30, smpPrev, patientId],
      );
    }

    // --------------------------------- несколько «живых» сигналов на демо
    alertCount = _stageLiveAlerts(now);

    return SeedResult(
      patients: cohort,
      measurements: measurementCount,
      alerts: alertCount,
      accounts: accounts,
    );
  }

  /// Сохраняет запись, сама считает зону тем же движком, что и API.
  void _saveReading(
    Patient patient,
    ThresholdPlan plan,
    ReadingValues values,
    DateTime takenAt,
    Rng rng, {
    required String source,
  }) {
    final evaluation = ZoneEngine.instance.evaluate(values, plan);
    final measurement = Measurement(
      id: newId('m'),
      patientId: patient.id,
      clientId: newId('c'),
      values: values,
      takenAt: takenAt,
      createdAt: takenAt,
      zone: evaluation.zone,
      exceedances: evaluation.exceedances,
      source: source,
    );
    repository.insertMeasurement(measurement);
    if (!evaluation.needsAttention) return;
    // То же правило, что и в API: жёлтый сигнал не чаще раза в сутки.
    if (evaluation.zone == Zone.yellow) {
      final last = repository.lastYellowAlertAt(patient.id);
      if (last != null && takenAt.difference(last) < const Duration(hours: 24)) return;
    }

    final headline = values.type == ReadingType.bp
        ? 'АД ${values.headline}'
        : 'Глюкоза ${values.headline}';
    final alert = Alert(
      id: newId('al'),
      patientId: patient.id,
      patientFio: patient.fio,
      patientPhone: patient.phone,
      measurementId: measurement.id,
      zone: evaluation.zone,
      headline: headline,
      readingType: values.type,
      createdAt: takenAt,
      exceedances: evaluation.exceedances,
      status: AlertStatus.newAlert,
      context: values.contextId,
      patientDistrict: patient.district,
      riskGroup: patient.riskGroup,
    );
    repository.insertAlert(alert);
    repository.insertAlertEvent(AlertEvent(
      id: newId('ev'),
      alertId: alert.id,
      kind: AlertEventKind.created,
      createdAt: takenAt,
      actorName: 'Автоматически',
      note: evaluation.exceedances.map((Exceedance e) => e.explanation).join('; '),
    ));

    // Исторические сигналы куратор уже разобрал: у них есть таймлайн и исход.
    // Сигналы старше трёх часов куратор на демо уже отработал; свежее —
    // остаются в очереди, а несколько последних мы расставляем вручную.
    final ageMinutes = DateTime.now().toUtc().difference(takenAt).inMinutes;
    if (ageMinutes < 180) return;
    _simulateResponse(alert, patient, rng, evaluation.zone);
  }

  void _simulateResponse(Alert alert, Patient patient, Rng rng, Zone zone) {
    final curatorName = patient.curatorName ?? 'Куратор';
    final t0 = alert.createdAt;
    final delay = zone == Zone.red ? rng.intRange(2, 120) : rng.intRange(30, 60 * 8);

    if (rng.chance(0.14)) {
      repository.insertAlertEvent(AlertEvent(
        id: newId('ev'),
        alertId: alert.id,
        kind: AlertEventKind.callAttempt,
        createdAt: t0.add(Duration(minutes: delay)),
        actorName: curatorName,
      ));
      repository.insertAlertEvent(AlertEvent(
        id: newId('ev'),
        alertId: alert.id,
        kind: AlertEventKind.noAnswer,
        createdAt: t0.add(Duration(minutes: delay + 3)),
        actorName: curatorName,
        note: 'Первый набор, трубку не берут',
      ));
      repository.insertAlertEvent(AlertEvent(
        id: newId('ev'),
        alertId: alert.id,
        kind: AlertEventKind.callAttempt,
        createdAt: t0.add(Duration(minutes: delay + 25)),
        actorName: curatorName,
      ));
      repository.insertAlertEvent(AlertEvent(
        id: newId('ev'),
        alertId: alert.id,
        kind: AlertEventKind.reached,
        createdAt: t0.add(Duration(minutes: delay + 27)),
        actorName: curatorName,
        note: 'Сын перезвонил, пациент на связи',
      ));
      repository.updateAlertStatus(
        alert.id,
        status: AlertStatus.resolved,
        assignedName: curatorName,
        resolvedAt: t0.add(Duration(minutes: delay + 30)),
        outcome: 'Дозвонились со второго раза, днём измерение повторил в норме',
      );
      return;
    }

    repository.insertAlertEvent(AlertEvent(
      id: newId('ev'),
      alertId: alert.id,
      kind: AlertEventKind.callAttempt,
      createdAt: t0.add(Duration(minutes: delay)),
      actorName: curatorName,
    ));
    repository.insertAlertEvent(AlertEvent(
      id: newId('ev'),
      alertId: alert.id,
      kind: AlertEventKind.reached,
      createdAt: t0.add(Duration(minutes: delay + 2)),
      actorName: curatorName,
    ));

    if (zone == Zone.red && rng.chance(0.3)) {
      repository.insertAlertEvent(AlertEvent(
        id: newId('ev'),
        alertId: alert.id,
        kind: rng.chance(0.6) ? AlertEventKind.extraVisit : AlertEventKind.routedDoctor,
        createdAt: t0.add(Duration(minutes: delay + 8)),
        actorName: curatorName,
        note: rng.chance(0.5) ? 'Записан на внеочередной приём' : 'Сообщено лечащему врачу',
      ));
      repository.updateAlertStatus(
        alert.id,
        status: AlertStatus.routed,
        assignedName: curatorName,
        resolvedAt: t0.add(Duration(minutes: delay + 15)),
        outcome: 'Передан врачу, коррекция терапии на приёме',
      );
      return;
    }

    repository.insertAlertEvent(AlertEvent(
      id: newId('ev'),
      alertId: alert.id,
      kind: AlertEventKind.advice,
      createdAt: t0.add(Duration(minutes: delay + 5)),
      actorName: curatorName,
      note: 'Напомнили принять препарат и измерить через час',
    ));
    repository.updateAlertStatus(
      alert.id,
      status: AlertStatus.resolved,
      assignedName: curatorName,
      resolvedAt: t0.add(Duration(minutes: delay + 12)),
      outcome: rng.chance(0.5)
          ? 'Повторное измерение в границах, состояние удовлетворительное'
          : 'Пропущен приём таблетки, принял после звонка',
    );
  }

  /// Доводит часть сигналов до «живого» состояния панели куратора:
  /// свежий красный (ждёт звонка), красный с просроченным SLA, жёлтый на
  /// наблюдении и один уже взятый в работу.
  int _stageLiveAlerts(DateTime now) {
    final all = repository.alerts(onlyOpen: false, limit: 1000);
    if (all.isEmpty) return 0;

    final reds = [...all.where((Alert a) => a.zone == Zone.red)]
      ..sort((Alert a, Alert b) => b.createdAt.compareTo(a.createdAt));
    final yellows = [...all.where((Alert a) => a.zone == Zone.yellow)]
      ..sort((Alert a, Alert b) => b.createdAt.compareTo(a.createdAt));

    // Раскладываем так, чтобы у обоих кураторов была живая очередь:
    // у curator1 — свежий красный, просроченный красный и жёлтый,
    // у curator2 — красный в работе.
    final staged = <List<Object?>>[];
    final usedPatients = <String>{};
    String curatorOf(Alert a) => repository.patientById(a.patientId)?.curatorId ?? '';
    void take(List<Alert> pool, int minutesAgo, AlertStatus status, {String? curator}) {
      for (final a in pool) {
        if (usedPatients.contains(a.patientId)) continue;
        if (curator != null && curatorOf(a) != curator) continue;
        usedPatients.add(a.patientId);
        staged.add(<Object?>[a, minutesAgo, status]);
        return;
      }
    }

    take(reds, 8, AlertStatus.newAlert, curator: 'u_cur_1'); // свежий — «ждёт звонка»
    take(reds, 95, AlertStatus.newAlert, curator: 'u_cur_1'); // просрочен по SLA
    take(yellows, 26, AlertStatus.newAlert, curator: 'u_cur_1');
    take(reds, 41, AlertStatus.inCall, curator: 'u_cur_2'); // второй куратор набирает

    for (final entry in staged) {
      final a = entry[0]! as Alert;
      final at = now.subtract(Duration(minutes: entry[1]! as int));
      final status = entry[2]! as AlertStatus;
      repository.database.db.execute(
        'UPDATE alerts SET created_at = ?, last_event_at = ?, status = ?, resolved_at = NULL, outcome = NULL WHERE id = ?',
        [fmtTime(at), fmtTime(at), status.wire, a.id],
      );
      repository.database.db.execute(
        'UPDATE measurements SET taken_at = ?, created_at = ? WHERE id = ?',
        [fmtTime(at), fmtTime(at), a.measurementId],
      );
      repository.database.db.execute(
        'UPDATE alert_events SET created_at = ? WHERE alert_id = ? AND kind = ?',
        [fmtTime(at), a.id, AlertEventKind.created.wire],
      );
      if (status == AlertStatus.inCall) {
        repository.insertAlertEvent(AlertEvent(
          id: newId('ev'),
          alertId: a.id,
          kind: AlertEventKind.callAttempt,
          createdAt: at.add(const Duration(minutes: 3)),
          actorName: repository.patientById(a.patientId)?.curatorName ?? 'Куратор',
        ));
      }
    }

    // Часть записей пациент вносил без связи — это видно в метрике офлайна.
    final candidates = repository.database.db.select(
      "SELECT id FROM measurements WHERE taken_at >= ? AND zone = 'green' ORDER BY taken_at DESC LIMIT 40",
      [fmtTime(now.subtract(const Duration(days: 10)))],
    );
    var marked = 0;
    for (var i = 0; i < candidates.length && marked < 6; i += 7) {
      repository.database.db.execute(
        "UPDATE measurements SET source = 'offline' WHERE id = ?",
        [candidates[i]['id']],
      );
      marked++;
    }

    return repository.alerts(onlyOpen: false, limit: 2000).length;
  }

  /// Однофамильцы не должны получать один логин.
  static String _uniqueLogin(String base, Set<String> used) {
    var candidate = base;
    var n = 2;
    while (used.contains(candidate)) {
      candidate = '$base$n';
      n++;
    }
    used.add(candidate);
    return candidate;
  }

  /// Совпадает с AuthService.hashPassword: соль + SHA-256.
  static String hashOf(String password, String salt) =>
      sha256.convert(utf8.encode('$salt:$password')).toString();

}

String jsonEncodePlan(ThresholdPlan plan) => jsonEncode(plan.toJson());

