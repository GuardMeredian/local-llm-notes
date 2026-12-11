/// Модели данных, общие для клиента и сервера: пользователи, пациенты,
/// записи дневника, алерты («сигналы») и KPI.
library;

import 'json_utils.dart';
import 'metrics.dart';
import 'zone_engine.dart';

/// Роль в системе. Определяет, какие экраны и эндпоинты доступны.
enum Role {
  patient('Пациент', 'дневник'),
  curator('Куратор', 'панель красных зон'),
  doctor('Врач', 'пороги и наблюдения');

  const Role(this.label, this.blurb);

  final String label;
  final String blurb;

  static Role fromName(Object? v) => Role.values.firstWhere(
        (Role r) => r.name == v,
        orElse: () => Role.patient,
      );
}

/// Учётная запись.
class AppUser {
  const AppUser({
    required this.id,
    required this.login,
    required this.role,
    required this.name,
    this.phone,
    this.patientId,
    this.district,
  });

  final String id;
  final String login;
  final Role role;
  final String name;
  final String? phone;

  /// Для роли patient — id карточки пациента.
  final String? patientId;
  final String? district;

  bool get isPatient => role == Role.patient;
  bool get isCurator => role == Role.curator;
  bool get isDoctor => role == Role.doctor;

  Map<String, Object?> toJson() => {
        'id': id,
        'login': login,
        'role': role.name,
        'name': name,
        if (phone != null) 'phone': phone,
        if (patientId != null) 'patient_id': patientId,
        if (district != null) 'district': district,
      };

  static AppUser fromJson(Map<String, Object?> j) => AppUser(
        id: asString(j['id']),
        login: asString(j['login']),
        role: Role.fromName(j['role']),
        name: asString(j['name'], '—'),
        phone: asStringOrNull(j['phone']),
        patientId: asStringOrNull(j['patient_id']),
        district: asStringOrNull(j['district']),
      );
}

/// Группа риска по диспансерному учёту.
enum RiskGroup {
  one('I', 'низкий'),
  two('II', 'средний'),
  three('III', 'высокий');

  const RiskGroup(this.code, this.label);

  final String code;
  final String label;

  static RiskGroup fromCode(Object? v) {
    final c = v is num ? v.toInt() : int.tryParse('$v');
    return RiskGroup.values.firstWhere(
      (RiskGroup g) => g.index + 1 == c,
      orElse: () => RiskGroup.two,
    );
  }
}

/// Карточка пациента на диспансерном учёте.
class Patient {
  const Patient({
    required this.id,
    required this.fio,
    required this.birthDate,
    required this.sex,
    required this.cardNo,
    required this.icd10,
    required this.diagnosis,
    required this.riskGroup,
    required this.district,
    required this.phone,
    this.curatorId,
    this.doctorId,
    this.curatorName,
    this.doctorName,
    this.nextVisitAt,
    this.onAccountSince,
    this.preset = ThresholdPreset.hypertension,
    this.smpCalls30d = 0,
    this.smpCallsPrev30d = 0,
    this.note,
  });

  final String id;
  final String fio;
  final DateTime birthDate;
  final String sex; // 'M' | 'F'
  final String cardNo;
  final String icd10;
  final String diagnosis;
  final RiskGroup riskGroup;
  final String district;
  final String phone;
  final String? curatorId;
  final String? doctorId;
  final String? curatorName;
  final String? doctorName;
  final DateTime? nextVisitAt;
  final DateTime? onAccountSince;
  final ThresholdPreset preset;

  /// Вызовы СМП по профилю за последние 30 дней и за предыдущие — для KPI.
  final int smpCalls30d;
  final int smpCallsPrev30d;
  final String? note;

  int ageAt(DateTime now) {
    var age = now.year - birthDate.year;
    if (now.month < birthDate.month ||
        (now.month == birthDate.month && now.day < birthDate.day)) {
      age--;
    }
    return age;
  }

  String get initials {
    final parts = fio.split(RegExp(r'\s+')).where((String p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '—';
    if (parts.length == 1) return parts[0].substring(0, 1).toUpperCase();
    return (parts[0].substring(0, 1) + (parts.length > 2 ? parts[2] : parts[1]).substring(0, 1))
        .toUpperCase();
  }

  /// Фамилия и инициалы — компактный вид для таблиц.
  String get shortFio {
    final parts = fio.split(RegExp(r'\s+')).where((String p) => p.isNotEmpty).toList();
    if (parts.length <= 1) return fio;
    return '${parts[0]} ${parts[1].substring(0, 1)}.${parts.length > 2 ? '${parts[2].substring(0, 1)}.' : ''}';
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'fio': fio,
        'birth_date': fmtTime(birthDate),
        'sex': sex,
        'card_no': cardNo,
        'icd10': icd10,
        'diagnosis': diagnosis,
        'risk_group': riskGroup.index + 1,
        'district': district,
        'phone': phone,
        if (curatorId != null) 'curator_id': curatorId,
        if (doctorId != null) 'doctor_id': doctorId,
        if (curatorName != null) 'curator_name': curatorName,
        if (doctorName != null) 'doctor_name': doctorName,
        if (nextVisitAt != null) 'next_visit_at': fmtTime(nextVisitAt!),
        if (onAccountSince != null) 'on_account_since': fmtTime(onAccountSince!),
        'preset': preset.name,
        'smp_calls_30d': smpCalls30d,
        'smp_calls_prev_30d': smpCallsPrev30d,
        if (note != null) 'note': note,
      };

  static Patient fromJson(Map<String, Object?> j) => Patient(
        id: asString(j['id']),
        fio: asString(j['fio'], '—'),
        birthDate: parseTime(j['birth_date']) ?? DateTime.utc(1960, 1, 1),
        sex: asString(j['sex'], 'F'),
        cardNo: asString(j['card_no']),
        icd10: asString(j['icd10']),
        diagnosis: asString(j['diagnosis']),
        riskGroup: RiskGroup.fromCode(j['risk_group']),
        district: asString(j['district']),
        phone: asString(j['phone']),
        curatorId: asStringOrNull(j['curator_id']),
        doctorId: asStringOrNull(j['doctor_id']),
        curatorName: asStringOrNull(j['curator_name']),
        doctorName: asStringOrNull(j['doctor_name']),
        nextVisitAt: parseTime(j['next_visit_at']),
        onAccountSince: parseTime(j['on_account_since']),
        preset: ThresholdPreset.values.firstWhere(
          (ThresholdPreset p) => p.name == j['preset'],
          orElse: () => ThresholdPreset.hypertension,
        ),
        smpCalls30d: asIntOr(j['smp_calls_30d'], 0),
        smpCallsPrev30d: asIntOr(j['smp_calls_prev_30d'], 0),
        note: asStringOrNull(j['note']),
      );
}

/// Запись дневника. Один и тот же класс используется в API, в БД
/// и в офлайн-кэше браузера.
class Measurement {
  const Measurement({
    required this.id,
    required this.patientId,
    required this.clientId,
    required this.values,
    required this.takenAt,
    required this.createdAt,
    this.zone = Zone.green,
    this.exceedances = const <Exceedance>[],
    this.synced = true,
    this.source = 'manual',
  });

  final String id;
  final String patientId;

  /// Идентификатор, сгенерированный на устройстве: по нему сервер
  /// идемпотентно принимает повторные отправки из офлайн-очереди.
  final String clientId;
  final ReadingValues values;
  final DateTime takenAt;
  final DateTime createdAt;
  final Zone zone;
  final List<Exceedance> exceedances;

  /// false — запись живёт только в браузере и ждёт синхронизации.
  final bool synced;

  /// 'manual' | 'widget' | 'offline'
  final String source;

  ReadingType get type => values.type;
  bool get isRed => zone == Zone.red;
  bool get isOffThreshold => zone.isAlert;

  Measurement copyWith({Zone? zone, List<Exceedance>? exceedances, bool? synced, String? id}) =>
      Measurement(
        id: id ?? this.id,
        patientId: patientId,
        clientId: clientId,
        values: values,
        takenAt: takenAt,
        createdAt: createdAt,
        zone: zone ?? this.zone,
        exceedances: exceedances ?? this.exceedances,
        synced: synced ?? this.synced,
        source: source,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'patient_id': patientId,
        'client_id': clientId,
        'type': values.type.name,
        if (values.systolic != null) 'systolic': values.systolic,
        if (values.diastolic != null) 'diastolic': values.diastolic,
        if (values.pulse != null) 'pulse': values.pulse,
        if (values.glucose != null) 'glucose': values.glucose,
        if (values.contextId != null) 'context_id': values.contextId,
        if (values.note != null) 'note': values.note,
        'taken_at': fmtTime(takenAt),
        'created_at': fmtTime(createdAt),
        'zone': zone.name,
        'exceedances': exceedances.map((Exceedance e) => e.toJson()).toList(),
        'synced': synced,
        'source': source,
      };

  static Measurement fromJson(Map<String, Object?> j) => Measurement(
        id: asString(j['id']),
        patientId: asString(j['patient_id']),
        clientId: asString(j['client_id']),
        values: ReadingValues(
          type: ReadingType.values.firstWhere(
            (ReadingType t) => t.name == j['type'],
            orElse: () => ReadingType.bp,
          ),
          systolic: asDouble(j['systolic']),
          diastolic: asDouble(j['diastolic']),
          pulse: asDouble(j['pulse']),
          glucose: asDouble(j['glucose']),
          contextId: asStringOrNull(j['context_id']),
          note: asStringOrNull(j['note']),
        ),
        takenAt: parseTime(j['taken_at']) ?? DateTime.now().toUtc(),
        createdAt: parseTime(j['created_at']) ?? DateTime.now().toUtc(),
        zone: Zone.values.firstWhere(
          (Zone z) => z.name == j['zone'],
          orElse: () => Zone.green,
        ),
        exceedances: asMapList(j['exceedances'])
            .map((Map<String, Object?> e) => Exceedance.fromJson(e))
            .toList(growable: false),
        synced: asBool(j['synced'], true),
        source: asString(j['source'], 'manual'),
      );
}

/// Состояние обработки сигнала куратором.
enum AlertStatus {
  newAlert('new_alert', 'новый', 'ждёт звонка'),
  inCall('in_call', 'звоним', 'идёт обзвон'),
  routed('routed', 'маршрутизирован', 'передан по маршруту'),
  resolved('resolved', 'закрыт', 'разобран'),
  falseAlarm('false_alarm', 'ложный', 'ложное срабатывание');

  const AlertStatus(this.wire, this.label, this.hint);

  /// Имя в БД и в JSON. Не совпадает с [Enum.name] для составных значений,
  /// поэтому хранится явно: SQL-фильтры пишутся по этому полю.
  final String wire;

  final String label;
  final String hint;

  /// Сигнал в очереди обзвона: требует действия куратора прямо сейчас.
  /// «Маршрутизированный» уже обработан — пациент передан врачу или на приём,
  /// он виден в отдельной фильтрованной выборке, но не просрочивает SLA.
  bool get isOpen => this == AlertStatus.newAlert || this == AlertStatus.inCall;

  static AlertStatus fromName(Object? v) => AlertStatus.values.firstWhere(
        (AlertStatus s) => s.wire == v || s.name == v,
        orElse: () => AlertStatus.newAlert,
      );
}

/// Действие куратора по сигналу — из них состоит таймлайн и отчёт.
enum AlertEventKind {
  created('created', 'сигнал создан'),
  callAttempt('call_attempt', 'набор номера'),
  noAnswer('no_answer', 'не дозвонились'),
  reached('reached', 'пациент на связи'),
  advice('advice', 'дана памятка'),
  routedDoctor('routed_doctor', 'передан врачу'),
  extraVisit('extra_visit', 'внеочередной приём'),
  routedSmp('routed_smp', 'передан в СМП'),
  ambulance('ambulance', 'вызована скорая'),
  comment('comment', 'комментарий'),
  resolved('resolved', 'сигнал закрыт'),
  falseAlarm('false_alarm', 'ложное срабатывание'),
  syncedFromOffline('synced_from_offline', 'внесено офлайн');

  const AlertEventKind(this.wire, this.label);

  /// Имя в БД и JSON (см. [AlertStatus.wire]).
  final String wire;

  final String label;

  static AlertEventKind fromName(Object? v) => AlertEventKind.values.firstWhere(
        (AlertEventKind k) => k.wire == v || k.name == v,
        orElse: () => AlertEventKind.comment,
      );
}

class AlertEvent {
  const AlertEvent({
    required this.id,
    required this.alertId,
    required this.kind,
    required this.createdAt,
    this.actorName,
    this.note,
  });

  final String id;
  final String alertId;
  final AlertEventKind kind;
  final DateTime createdAt;
  final String? actorName;
  final String? note;

  Map<String, Object?> toJson() => {
        'id': id,
        'alert_id': alertId,
        'kind': kind.wire,
        'created_at': fmtTime(createdAt),
        if (actorName != null) 'actor_name': actorName,
        if (note != null) 'note': note,
      };

  static AlertEvent fromJson(Map<String, Object?> j) => AlertEvent(
        id: asString(j['id']),
        alertId: asString(j['alert_id']),
        kind: AlertEventKind.fromName(j['kind']),
        createdAt: parseTime(j['created_at']) ?? DateTime.now().toUtc(),
        actorName: asStringOrNull(j['actor_name']),
        note: asStringOrNull(j['note']),
      );
}

/// Сигнал «значение вне порогов врача» для панели куратора.
class Alert {
  const Alert({
    required this.id,
    required this.patientId,
    required this.patientFio,
    required this.patientPhone,
    required this.measurementId,
    required this.zone,
    required this.headline,
    required this.readingType,
    required this.createdAt,
    this.exceedances = const <Exceedance>[],
    this.status = AlertStatus.newAlert,
    this.assignedTo,
    this.assignedName,
    this.lastEventAt,
    this.resolvedAt,
    this.outcome,
    this.context,
    this.patientDistrict,
    this.riskGroup,
    this.wasOffline = false,
    this.events = const <AlertEvent>[],
  });

  final String id;
  final String patientId;
  final String patientFio;
  final String patientPhone;
  final String measurementId;
  final Zone zone;

  /// «АД 186/112» или «Глюкоза 13,4».
  final String headline;
  final ReadingType readingType;
  final DateTime createdAt;
  final List<Exceedance> exceedances;
  final AlertStatus status;
  final String? assignedTo;
  final String? assignedName;
  final DateTime? lastEventAt;
  final DateTime? resolvedAt;
  final String? outcome;
  final String? context;
  final String? patientDistrict;
  final RiskGroup? riskGroup;

  /// true — значение пришло из офлайн-очереди позже момента измерения.
  final bool wasOffline;
  final List<AlertEvent> events;

  bool get isOpen => status.isOpen;

  /// Сколько сигнал ждёт реакции (для таймера в панели куратора).
  Duration waitingFor(DateTime now) => (lastEventAt ?? createdAt).difference(now).abs();

  /// Просрочен ли SLA обзвона.
  bool isOverdue(DateTime now, {int minutes = 60}) =>
      isOpen && now.difference(createdAt).inMinutes > minutes;

  Alert copyWith({
    AlertStatus? status,
    String? assignedTo,
    String? assignedName,
    DateTime? lastEventAt,
    DateTime? resolvedAt,
    String? outcome,
    List<AlertEvent>? events,
  }) =>
      Alert(
        id: id,
        patientId: patientId,
        patientFio: patientFio,
        patientPhone: patientPhone,
        measurementId: measurementId,
        zone: zone,
        headline: headline,
        readingType: readingType,
        createdAt: createdAt,
        exceedances: exceedances,
        status: status ?? this.status,
        assignedTo: assignedTo ?? this.assignedTo,
        assignedName: assignedName ?? this.assignedName,
        lastEventAt: lastEventAt ?? this.lastEventAt,
        resolvedAt: resolvedAt ?? this.resolvedAt,
        outcome: outcome ?? this.outcome,
        context: context,
        patientDistrict: patientDistrict,
        riskGroup: riskGroup,
        wasOffline: wasOffline,
        events: events ?? this.events,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'patient_id': patientId,
        'patient_fio': patientFio,
        'patient_phone': patientPhone,
        'measurement_id': measurementId,
        'zone': zone.name,
        'headline': headline,
        'reading_type': readingType.name,
        'created_at': fmtTime(createdAt),
        'exceedances': exceedances.map((Exceedance e) => e.toJson()).toList(),
        'status': status.wire,
        if (assignedTo != null) 'assigned_to': assignedTo,
        if (assignedName != null) 'assigned_name': assignedName,
        if (lastEventAt != null) 'last_event_at': fmtTime(lastEventAt!),
        if (resolvedAt != null) 'resolved_at': fmtTime(resolvedAt!),
        if (outcome != null) 'outcome': outcome,
        if (context != null) 'context': context,
        if (patientDistrict != null) 'patient_district': patientDistrict,
        if (riskGroup != null) 'risk_group': riskGroup!.index + 1,
        'was_offline': wasOffline,
        'events': events.map((AlertEvent e) => e.toJson()).toList(),
      };

  static Alert fromJson(Map<String, Object?> j) => Alert(
        id: asString(j['id']),
        patientId: asString(j['patient_id']),
        patientFio: asString(j['patient_fio'], '—'),
        patientPhone: asString(j['patient_phone']),
        measurementId: asString(j['measurement_id']),
        zone: Zone.values.firstWhere(
          (Zone z) => z.name == j['zone'],
          orElse: () => Zone.yellow,
        ),
        headline: asString(j['headline']),
        readingType: ReadingType.values.firstWhere(
          (ReadingType t) => t.name == j['reading_type'],
          orElse: () => ReadingType.bp,
        ),
        createdAt: parseTime(j['created_at']) ?? DateTime.now().toUtc(),
        exceedances: asMapList(j['exceedances'])
            .map((Map<String, Object?> e) => Exceedance.fromJson(e))
            .toList(growable: false),
        status: AlertStatus.fromName(j['status']),
        assignedTo: asStringOrNull(j['assigned_to']),
        assignedName: asStringOrNull(j['assigned_name']),
        lastEventAt: parseTime(j['last_event_at']),
        resolvedAt: parseTime(j['resolved_at']),
        outcome: asStringOrNull(j['outcome']),
        context: asStringOrNull(j['context']),
        patientDistrict: asStringOrNull(j['patient_district']),
        riskGroup: j['risk_group'] == null ? null : RiskGroup.fromCode(j['risk_group']),
        wasOffline: asBool(j['was_offline']),
        events: asMapList(j['events'])
            .map((Map<String, Object?> e) => AlertEvent.fromJson(e))
            .toList(growable: false),
      );
}

/// Строка таблицы пациентов у куратора/врача: карточка + посчитанные
/// показатели приверженности и открытых сигналов.
class PatientSummary {
  const PatientSummary({
    required this.patient,
    required this.entries7d,
    required this.daysWithEntry7d,
    required this.lastTakenAt,
    required this.openAlerts,
    required this.redAlerts,
    required this.avgSystolic14d,
    required this.avgGlucose14d,
    required this.enteredToday,
    required this.droppedOut,
  });

  final Patient patient;
  final int entries7d;
  final int daysWithEntry7d;
  final DateTime? lastTakenAt;
  final int openAlerts;
  final int redAlerts;
  final double? avgSystolic14d;
  final double? avgGlucose14d;
  final bool enteredToday;
  final bool droppedOut;

  /// Приверженность наблюдению: доля дней недели, когда была хотя бы одна запись.
  double get adherence => daysWithEntry7d / 7.0;

  Map<String, Object?> toJson() => {
        'patient': patient.toJson(),
        'entries_7d': entries7d,
        'days_with_entry_7d': daysWithEntry7d,
        'adherence': adherence,
        if (lastTakenAt != null) 'last_taken_at': fmtTime(lastTakenAt!),
        'open_alerts': openAlerts,
        'red_alerts': redAlerts,
        'avg_systolic_14d': avgSystolic14d,
        'avg_glucose_14d': avgGlucose14d,
        'entered_today': enteredToday,
        'dropped_out': droppedOut,
      };

  static PatientSummary fromJson(Map<String, Object?> j) {
    // Сервер присылает плоский объект: поля пациента и показатели в одном уровне.
    return PatientSummary(
      patient: Patient.fromJson(j),
      entries7d: asIntOr(j['entries_7d'], 0),
      daysWithEntry7d: asIntOr(j['days_with_entry_7d'], 0),
      lastTakenAt: parseTime(j['last_taken_at']),
      openAlerts: asIntOr(j['open_alerts'], 0),
      redAlerts: asIntOr(j['red_alerts'], 0),
      avgSystolic14d: asDouble(j['avg_systolic_14d']),
      avgGlucose14d: asDouble(j['avg_glucose_14d']),
      enteredToday: asBool(j['entered_today']),
      droppedOut: asBool(j['dropped_out']),
    );
  }
}

/// Демо-доступ для кнопок быстрого входа на экране авторизации.
class DemoAccountInfo {
  const DemoAccountInfo({required this.role, required this.login, required this.name});

  final String role;
  final String login;
  final String name;

  static DemoAccountInfo fromJson(Map<String, Object?> j) => DemoAccountInfo(
        role: asString(j['role'], 'patient'),
        login: asString(j['login']),
        name: asString(j['name']),
      );
}
