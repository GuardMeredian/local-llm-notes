/// Доступ к данным: пользователи, пациенты, измерения, сигналы.
///
/// Все запросы — параметризованные. Тяжёлые агрегаты (приверженность,
/// средние значения, открытые сигналы) считаются одним SELECT с подзапросами:
/// для когорты в несколько сотен пациентов этого достаточно, а код остаётся
/// читаемым.
library;

import 'dart:convert';

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:sqlite3/sqlite3.dart';

import 'db.dart';

/// Строка таблицы пациентов у куратора/врача + посчитанные показатели.
class PatientRow {
  const PatientRow({
    required this.patient,
    required this.entries7d,
    required this.daysWithEntry7d,
    required this.lastTakenAt,
    required this.openAlerts,
    required this.redAlerts,
    required this.avgSystolic14d,
    required this.avgGlucose14d,
  });

  final Patient patient;
  final int entries7d;
  final int daysWithEntry7d;
  final DateTime? lastTakenAt;
  final int openAlerts;
  final int redAlerts;
  final double? avgSystolic14d;
  final double? avgGlucose14d;

  /// Приверженность наблюдению: доля дней за неделю, когда была запись.
  double get adherence => daysWithEntry7d / 7.0;

  bool get enteredToday {
    final at = lastTakenAt;
    if (at == null) return false;
    final now = DateTime.now().toUtc();
    return at.year == now.year && at.month == now.month && at.day == now.day;
  }

  bool get droppedOut =>
      lastTakenAt == null || DateTime.now().toUtc().difference(lastTakenAt!).inDays >= 3;

  Map<String, Object?> toJson() => {
        ...patient.toJson(),
        'entries_7d': entries7d,
        'days_with_entry_7d': daysWithEntry7d,
        'adherence': adherence,
        'last_taken_at': lastTakenAt == null ? null : fmtTime(lastTakenAt!),
        'open_alerts': openAlerts,
        'red_alerts': redAlerts,
        'avg_systolic_14d': avgSystolic14d,
        'avg_glucose_14d': avgGlucose14d,
        'entered_today': enteredToday,
        'dropped_out': droppedOut,
      };
}

class Repository {
  Repository(this.database);

  final AppDatabase database;

  Database get _db => database.db;

  // ------------------------------------------------------------------ users

  String insertUser({
    required String id,
    required String login,
    required Role role,
    required String name,
    required String passwordHash,
    required String salt,
    String? phone,
    String? district,
    String? patientId,
  }) {
    _db.execute(
      '''
      INSERT INTO users (id, login, role, name, phone, district, patient_id, pass_salt, pass_hash, created_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [id, login, role.name, name, phone, district, patientId, salt, passwordHash, fmtTime(DateTime.now().toUtc())],
    );
    return id;
  }

  Map<String, Object?>? userByLogin(String login) {
    final r = _db.select('SELECT * FROM users WHERE login = ?', [login]);
    return r.isEmpty ? null : _rowToMap(r.first);
  }

  Map<String, Object?>? userById(String id) {
    final r = _db.select('SELECT * FROM users WHERE id = ?', [id]);
    return r.isEmpty ? null : _rowToMap(r.first);
  }

  List<Map<String, Object?>> usersByRole(Role role) =>
      _db.select('SELECT * FROM users WHERE role = ? ORDER BY name', [role.name]).map(_rowToMap).toList();

  AppUser toUser(Map<String, Object?> row) => AppUser(
        id: row['id']! as String,
        login: row['login']! as String,
        role: Role.fromName(row['role']),
        name: row['name']! as String,
        phone: row['phone'] as String?,
        patientId: row['patient_id'] as String?,
        district: row['district'] as String?,
      );

  // --------------------------------------------------------------- sessions

  void saveSession(String token, String userId) => _db.execute(
        'INSERT OR REPLACE INTO sessions (token, user_id, created_at) VALUES (?, ?, ?)',
        [token, userId, fmtTime(DateTime.now().toUtc())],
      );

  String? sessionUser(String token) {
    final r = _db.select('SELECT user_id FROM sessions WHERE token = ?', [token]);
    return r.isEmpty ? null : r.first['user_id']! as String;
  }

  void dropSession(String token) => _db.execute('DELETE FROM sessions WHERE token = ?', [token]);

  // --------------------------------------------------------------- patients

  void insertPatient(
    Patient p, {
    String? planJson,
    DateTime? planUpdatedAt,
    String? planUpdatedBy,
    String? planComment,
  }) {
    _db.execute(
      '''
      INSERT INTO patients (id, fio, birth_date, sex, card_no, icd10, diagnosis, risk_group, district,
        phone, curator_id, doctor_id, next_visit_at, on_account_since, preset, plan_json, plan_updated_at,
        plan_updated_by, plan_comment, smp_calls_30d, smp_calls_prev_30d, note)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        p.id,
        p.fio,
        fmtTime(p.birthDate),
        p.sex,
        p.cardNo,
        p.icd10,
        p.diagnosis,
        p.riskGroup.index + 1,
        p.district,
        p.phone,
        p.curatorId,
        p.doctorId,
        p.nextVisitAt == null ? null : fmtTime(p.nextVisitAt!),
        p.onAccountSince == null ? null : fmtTime(p.onAccountSince!),
        p.preset.name,
        planJson,
        planUpdatedAt == null ? null : fmtTime(planUpdatedAt),
        planUpdatedBy,
        planComment,
        p.smpCalls30d,
        p.smpCallsPrev30d,
        p.note,
      ],
    );
  }

  /// Собирает [Patient] из строки результата (нужны колонки users для имён).
  Patient patientFromRow(Map<String, Object?> r) => Patient(
        id: r['id']! as String,
        fio: r['fio']! as String,
        birthDate: parseTime(r['birth_date']) ?? DateTime.utc(1960),
        sex: r['sex']! as String,
        cardNo: r['card_no']! as String,
        icd10: r['icd10']! as String,
        diagnosis: r['diagnosis']! as String,
        riskGroup: RiskGroup.fromCode(r['risk_group']),
        district: r['district']! as String,
        phone: r['phone']! as String,
        curatorId: r['curator_id'] as String?,
        doctorId: r['doctor_id'] as String?,
        curatorName: r['curator_name'] as String?,
        doctorName: r['doctor_name'] as String?,
        nextVisitAt: parseTime(r['next_visit_at']),
        onAccountSince: parseTime(r['on_account_since']),
        preset: ThresholdPreset.values.firstWhere(
          (ThresholdPreset p) => p.name == r['preset'],
          orElse: () => ThresholdPreset.hypertension,
        ),
        smpCalls30d: (r['smp_calls_30d'] as int?) ?? 0,
        smpCallsPrev30d: (r['smp_calls_prev_30d'] as int?) ?? 0,
        note: r['note'] as String?,
      );

  static const String _patientColumns = '''
    p.*,
    cur.name AS curator_name,
    doc.name AS doctor_name
  ''';

  static const String _patientJoins = '''
    LEFT JOIN users cur ON cur.id = p.curator_id
    LEFT JOIN users doc ON doc.id = p.doctor_id
  ''';

  Patient? patientById(String id) {
    final r = _db.select('SELECT $_patientColumns FROM patients p $_patientJoins WHERE p.id = ?', [id]);
    return r.isEmpty ? null : patientFromRow(_rowToMap(r.first));
  }

  /// Список пациентов с показателями недели.
  ///
  /// [curatorId] / [doctorId] — фильтрация по закреплению, [query] — поиск
  /// по ФИО, номеру карты и телефону.
  List<PatientRow> patientRows({
    String? curatorId,
    String? doctorId,
    String? district,
    String? query,
    int limit = 200,
  }) {
    final now = DateTime.now().toUtc();
    final weekAgo = now.subtract(const Duration(days: 7));
    final fortnightAgo = now.subtract(const Duration(days: 14));
    final where = <String>[];
    final args = <Object?>[];

    if (curatorId != null) {
      where.add('p.curator_id = ?');
      args.add(curatorId);
    }
    if (doctorId != null) {
      where.add('p.doctor_id = ?');
      args.add(doctorId);
    }
    if (district != null) {
      where.add('p.district = ?');
      args.add(district);
    }
    if (query != null && query.trim().isNotEmpty) {
      where.add('(p.fio LIKE ? OR p.card_no LIKE ? OR p.phone LIKE ?)');
      final like = '%${query.trim()}%';
      args.addAll([like, like, like]);
    }

    final sql = '''
      SELECT $_patientColumns,
        (SELECT COUNT(*) FROM measurements m
          WHERE m.patient_id = p.id AND m.taken_at >= ?) AS entries_7d,
        (SELECT COUNT(DISTINCT substr(m.taken_at, 1, 10)) FROM measurements m
          WHERE m.patient_id = p.id AND m.taken_at >= ?) AS days_7d,
        (SELECT MAX(m.taken_at) FROM measurements m WHERE m.patient_id = p.id) AS last_taken_at,
        (SELECT COUNT(*) FROM alerts a WHERE a.patient_id = p.id
          AND a.status IN ('new_alert', 'in_call')) AS open_alerts,
        (SELECT COUNT(*) FROM alerts a WHERE a.patient_id = p.id
          AND a.status IN ('new_alert', 'in_call') AND a.zone = 'red') AS red_alerts,
        (SELECT AVG(m.systolic) FROM measurements m WHERE m.patient_id = p.id
          AND m.type = 'bp' AND m.taken_at >= ?) AS avg_sys_14,
        (SELECT AVG(m.glucose) FROM measurements m WHERE m.patient_id = p.id
          AND m.type = 'glucose' AND m.taken_at >= ?) AS avg_glu_14
      FROM patients p $_patientJoins
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY red_alerts DESC, p.risk_group DESC, p.fio ASC
      LIMIT ?
    ''';
    final rows = _db.select(sql, [
      fmtTime(weekAgo),
      fmtTime(weekAgo),
      fmtTime(fortnightAgo),
      fmtTime(fortnightAgo),
      ...args,
      limit,
    ]);
    return rows.map((Row row) {
      final m = _rowToMap(row);
      return PatientRow(
        patient: patientFromRow(m),
        entries7d: (m['entries_7d'] as int?) ?? 0,
        daysWithEntry7d: (m['days_7d'] as int?) ?? 0,
        lastTakenAt: parseTime(m['last_taken_at']),
        openAlerts: (m['open_alerts'] as int?) ?? 0,
        redAlerts: (m['red_alerts'] as int?) ?? 0,
        avgSystolic14d: (m['avg_sys_14'] as num?)?.toDouble(),
        avgGlucose14d: (m['avg_glu_14'] as num?)?.toDouble(),
      );
    }).toList();
  }

  // -------------------------------------------------------------- thresholds

  /// План врача: хранится JSON-ом на карточке пациента.
  ThresholdPlan planFor(String patientId) {
    final r = _db.select(
      'SELECT preset, plan_json, plan_updated_at, plan_updated_by, plan_comment, doctor_id '
      'FROM patients WHERE id = ?',
      [patientId],
    );
    if (r.isEmpty) return ThresholdPlan.empty;
    final m = _rowToMap(r.first);
    final raw = m['plan_json'] as String?;
    if (raw == null || raw.isEmpty) {
      final preset = ThresholdPreset.values.firstWhere(
        (ThresholdPreset p) => p.name == m['preset'],
        orElse: () => ThresholdPreset.hypertension,
      );
      return ZoneEngine.presetPlan(preset, doctorName: m['plan_updated_by'] as String?);
    }
    return ThresholdPlan.fromJson(jsonDecode(raw) as Map<String, Object?>);
  }

  void savePlan(
    String patientId,
    ThresholdPlan plan, {
    required String updatedById,
    required String updatedByName,
  }) {
    final withMeta = ThresholdPlan(
      settings: plan.settings,
      preset: plan.preset,
      updatedAt: DateTime.now().toUtc(),
      updatedByName: updatedByName,
      comment: plan.comment,
    );
    _db.execute(
      'UPDATE patients SET plan_json = ?, plan_updated_at = ?, plan_updated_by = ?, plan_comment = ?, preset = ? WHERE id = ?',
      [
        jsonEncode(withMeta.toJson()),
        fmtTime(withMeta.updatedAt!),
        updatedByName,
        plan.comment,
        plan.preset.name,
        patientId,
      ],
    );
  }

  // ------------------------------------------------------------ measurements

  /// Вставка записи. Повторная отправка той же `client_id` (повтор из
  /// офлайн-очереди) не создаёт дубль и возвращает существующую запись.
  Measurement insertMeasurement(Measurement m) {
    final existing = _db.select('SELECT id FROM measurements WHERE client_id = ?', [m.clientId]);
    if (existing.isNotEmpty) {
      return measurementById(existing.first['id']! as String) ?? m;
    }
    _db.execute(
      '''
      INSERT INTO measurements (id, patient_id, client_id, type, systolic, diastolic, pulse, glucose,
        context_id, note, zone, exceedances, source, taken_at, created_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        m.id,
        m.patientId,
        m.clientId,
        m.values.type.name,
        m.values.systolic,
        m.values.diastolic,
        m.values.pulse,
        m.values.glucose,
        m.values.contextId,
        m.values.note,
        m.zone.name,
        jsonEncode(m.exceedances.map((Exceedance e) => e.toJson()).toList()),
        m.source,
        fmtTime(m.takenAt),
        fmtTime(m.createdAt),
      ],
    );
    return m;
  }

  /// Запись по клиентскому идентификатору — ответ на повтор из офлайн-очереди.
  Measurement? measurementByClient(String clientId) {
    final rows = _db.select('SELECT * FROM measurements WHERE client_id = ?', [clientId]);
    return rows.isEmpty ? null : measurementFromRow(_rowToMap(rows.first));
  }

  bool measurementExists(String clientId) =>
      _db.select('SELECT 1 FROM measurements WHERE client_id = ?', [clientId]).isNotEmpty;

  Measurement? measurementById(String id) {
    final r = _db.select('SELECT * FROM measurements WHERE id = ?', [id]);
    return r.isEmpty ? null : measurementFromRow(_rowToMap(r.first));
  }

  Measurement measurementFromRow(Map<String, Object?> r) => Measurement(
        id: r['id']! as String,
        patientId: r['patient_id']! as String,
        clientId: r['client_id']! as String,
        values: ReadingValues(
          type: ReadingType.values.firstWhere(
            (ReadingType t) => t.name == r['type'],
            orElse: () => ReadingType.bp,
          ),
          systolic: (r['systolic'] as num?)?.toDouble(),
          diastolic: (r['diastolic'] as num?)?.toDouble(),
          pulse: (r['pulse'] as num?)?.toDouble(),
          glucose: (r['glucose'] as num?)?.toDouble(),
          contextId: r['context_id'] as String?,
          note: r['note'] as String?,
        ),
        takenAt: parseTime(r['taken_at']) ?? DateTime.now().toUtc(),
        createdAt: parseTime(r['created_at']) ?? DateTime.now().toUtc(),
        zone: Zone.values.firstWhere(
          (Zone z) => z.name == r['zone'],
          orElse: () => Zone.green,
        ),
        exceedances: r['exceedances'] == null
            ? const <Exceedance>[]
            : asMapList(jsonDecode(r['exceedances']! as String))
                .map((Map<String, Object?> e) => Exceedance.fromJson(e))
                .toList(growable: false),
        source: r['source']! as String,
      );

  List<Measurement> measurementsFor(
    String patientId, {
    DateTime? from,
    DateTime? to,
    ReadingType? type,
    int limit = 500,
  }) {
    final where = <String>['patient_id = ?'];
    final args = <Object?>[patientId];
    if (from != null) {
      where.add('taken_at >= ?');
      args.add(fmtTime(from));
    }
    if (to != null) {
      where.add('taken_at <= ?');
      args.add(fmtTime(to));
    }
    if (type != null) {
      where.add('type = ?');
      args.add(type.name);
    }
    final rows = _db.select(
      'SELECT * FROM measurements WHERE ${where.join(' AND ')} ORDER BY taken_at DESC LIMIT ?',
      [...args, limit],
    );
    return rows.map((Row row) => measurementFromRow(_rowToMap(row))).toList();
  }

  // ----------------------------------------------------------------- alerts

  Alert? alertById(String id, {bool withEvents = true}) {
    final r = _db.select(_alertSql('WHERE a.id = ?'), [id]);
    if (r.isEmpty) return null;
    final alert = alertFromRow(_rowToMap(r.first));
    return withEvents ? alert.copyWith(events: alertEvents(alert.id)) : alert;
  }

  static const String _alertSqlBody = '''
    SELECT a.*, p.fio AS patient_fio, p.phone AS patient_phone,
           p.district AS patient_district, p.risk_group AS patient_risk
    FROM alerts a
    JOIN patients p ON p.id = a.patient_id
  ''';

  String _alertSql(String where) => '$_alertSqlBody $where ORDER BY a.created_at DESC';

  List<Alert> alerts({
    bool onlyOpen = false,
    Zone? zone,
    String? curatorId,
    String? district,
    String? query,
    int limit = 100,
  }) {
    final where = <String>[];
    final args = <Object?>[];
    if (onlyOpen) {
      where.add("a.status IN ('new_alert', 'in_call')");
    }
    if (zone != null) {
      where.add('a.zone = ?');
      args.add(zone.name);
    }
    if (curatorId != null) {
      where.add('p.curator_id = ?');
      args.add(curatorId);
    }
    if (district != null) {
      where.add('p.district = ?');
      args.add(district);
    }
    if (query != null && query.trim().isNotEmpty) {
      where.add('(p.fio LIKE ? OR p.card_no LIKE ?)');
      final like = '%${query.trim()}%';
      args.addAll([like, like]);
    }
    final rows = _db.select(
      '${_alertSql(where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}')} LIMIT ?',
      [...args, limit],
    );
    return rows.map((Row row) => alertFromRow(_rowToMap(row))).toList();
  }

  Alert alertFromRow(Map<String, Object?> r) => Alert(
        id: r['id']! as String,
        patientId: r['patient_id']! as String,
        patientFio: r['patient_fio']! as String,
        patientPhone: r['patient_phone']! as String,
        measurementId: r['measurement_id']! as String,
        zone: Zone.values.firstWhere(
          (Zone z) => z.name == r['zone'],
          orElse: () => Zone.yellow,
        ),
        headline: r['headline']! as String,
        readingType: ReadingType.values.firstWhere(
          (ReadingType t) => t.name == r['reading_type'],
          orElse: () => ReadingType.bp,
        ),
        createdAt: parseTime(r['created_at']) ?? DateTime.now().toUtc(),
        exceedances: r['exceedances'] == null
            ? const <Exceedance>[]
            : asMapList(jsonDecode(r['exceedances']! as String))
                .map((Map<String, Object?> e) => Exceedance.fromJson(e))
                .toList(growable: false),
        status: AlertStatus.fromName(r['status']),
        assignedTo: r['assigned_to'] as String?,
        assignedName: r['assigned_name'] as String?,
        lastEventAt: parseTime(r['last_event_at']),
        resolvedAt: parseTime(r['resolved_at']),
        outcome: r['outcome'] as String?,
        context: ReadingContext.labelOf(
          ReadingType.values.firstWhere(
            (ReadingType t) => t.name == r['reading_type'],
            orElse: () => ReadingType.bp,
          ),
          r['context_id'] as String?,
        ),
        patientDistrict: r['patient_district'] as String?,
        riskGroup: RiskGroup.fromCode(r['patient_risk']),
        wasOffline: ((r['was_offline'] as int?) ?? 0) == 1,
      );

  /// Когда у пациента был последний жёлтый сигнал.
  ///
  /// Нужен для правила «не плодить сигналы»: жёлтая зона — это наблюдение,
  /// и если пациент держится на плато, куратору не нужны 8 одинаковых карточек
  /// в сутки. Красная зона создаёт сигнал всегда.
  DateTime? lastYellowAlertAt(String patientId) {
    final r = _db.select(
      "SELECT MAX(created_at) AS at FROM alerts WHERE patient_id = ? AND zone = 'yellow'",
      [patientId],
    );
    final raw = r.isEmpty ? null : r.first['at'];
    return parseTime(raw);
  }

  String insertAlert(Alert a) {
    _db.execute(
      '''
      INSERT INTO alerts (id, patient_id, measurement_id, zone, headline, reading_type, exceedances,
        context_id, status, assigned_to, assigned_name, was_offline, created_at, last_event_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      ''',
      [
        a.id,
        a.patientId,
        a.measurementId,
        a.zone.name,
        a.headline,
        a.readingType.name,
        jsonEncode(a.exceedances.map((Exceedance e) => e.toJson()).toList()),
        a.context,
        a.status.wire,
        a.assignedTo,
        a.assignedName,
        a.wasOffline ? 1 : 0,
        fmtTime(a.createdAt),
        fmtTime(a.lastEventAt ?? a.createdAt),
      ],
    );
    return a.id;
  }

  void updateAlertStatus(
    String alertId, {
    required AlertStatus status,
    String? assignedTo,
    String? assignedName,
    DateTime? resolvedAt,
    String? outcome,
  }) {
    _db.execute(
      '''
      UPDATE alerts SET status = ?, last_event_at = ?,
        assigned_to = COALESCE(?, assigned_to),
        assigned_name = COALESCE(?, assigned_name),
        resolved_at = COALESCE(?, resolved_at),
        outcome = COALESCE(?, outcome)
      WHERE id = ?
      ''',
      [
        status.wire,
        fmtTime(DateTime.now().toUtc()),
        assignedTo,
        assignedName,
        resolvedAt == null ? null : fmtTime(resolvedAt),
        outcome,
        alertId,
      ],
    );
  }

  void insertAlertEvent(AlertEvent e) => _db.execute(
        'INSERT INTO alert_events (id, alert_id, kind, actor_id, actor_name, note, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          e.id,
          e.alertId,
          e.kind.wire,
          null,
          e.actorName,
          e.note,
          fmtTime(e.createdAt),
        ],
      );

  List<AlertEvent> alertEvents(String alertId) => _db
      .select('SELECT * FROM alert_events WHERE alert_id = ? ORDER BY created_at ASC', [alertId])
      .map((Row row) {
        final m = _rowToMap(row);
        return AlertEvent(
          id: m['id']! as String,
          alertId: m['alert_id']! as String,
          kind: AlertEventKind.fromName(m['kind']),
          createdAt: parseTime(m['created_at']) ?? DateTime.now().toUtc(),
          actorName: m['actor_name'] as String?,
          note: m['note'] as String?,
        );
      })
      .toList(growable: false);

  /// Сигналы пациента для карточки и отчёта.
  List<Alert> alertsForPatient(String patientId, {DateTime? from, DateTime? to, int limit = 100}) {
    final where = <String>['a.patient_id = ?'];
    final args = <Object?>[patientId];
    if (from != null) {
      where.add('a.created_at >= ?');
      args.add(fmtTime(from));
    }
    if (to != null) {
      where.add('a.created_at <= ?');
      args.add(fmtTime(to));
    }
    final rows = _db.select(
      '${_alertSql('WHERE ${where.join(' AND ')}')} LIMIT ?',
      [...args, limit],
    );
    return rows.map((Row row) => alertFromRow(_rowToMap(row))).toList();
  }

  // ------------------------------------------------------------------- meta

  String? metaValue(String key) {
    final r = _db.select('SELECT value FROM meta WHERE key = ?', [key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  /// Есть ли в базе пациенты — решение о сидировании принимается по этому признаку.
  bool get hasPatients =>
      (_db.select('SELECT COUNT(*) AS c FROM patients').first['c'] as int) > 0;

  void setMeta(String key, String value) =>
      _db.execute('INSERT OR REPLACE INTO meta (key, value) VALUES (?, ?)', [key, value]);

  // ------------------------------------------------------------- агрегаты KPI

  /// Лёгкая проекция измерений когорты за период — для расчёта KPI и графиков.
  List<KpiReading> readingsInRange(DateTime from, {String? curatorId, String? district}) {
    final where = <String>['m.taken_at >= ?'];
    final args = <Object?>[fmtTime(from)];
    if (curatorId != null) {
      where.add('p.curator_id = ?');
      args.add(curatorId);
    }
    if (district != null) {
      where.add('p.district = ?');
      args.add(district);
    }
    final rows = _db.select(
      '''
      SELECT m.patient_id, m.taken_at, m.type, m.systolic, m.diastolic, m.glucose, m.zone, m.source
      FROM measurements m JOIN patients p ON p.id = m.patient_id
      WHERE ${where.join(' AND ')}
      ''',
      args,
    );
    return rows
        .map((Row r) => KpiReading(
              patientId: r['patient_id']! as String,
              takenAt: parseTime(r['taken_at']) ?? DateTime.now().toUtc(),
              type: ReadingType.values.firstWhere(
                (ReadingType t) => t.name == r['type'],
                orElse: () => ReadingType.bp,
              ),
              systolic: (r['systolic'] as num?)?.toDouble(),
              diastolic: (r['diastolic'] as num?)?.toDouble(),
              glucose: (r['glucose'] as num?)?.toDouble(),
              zone: Zone.values.firstWhere(
                (Zone z) => z.name == r['zone'],
                orElse: () => Zone.green,
              ),
              source: r['source']! as String,
            ))
        .toList(growable: false);
  }

  /// Сигналы за период + время первой реакции куратора (для SLA-метрик).
  List<KpiAlert> alertResponsesInRange(DateTime from, {String? curatorId, String? district}) {
    final where = <String>['a.created_at >= ?'];
    final args = <Object?>[fmtTime(from)];
    if (curatorId != null) {
      where.add('p.curator_id = ?');
      args.add(curatorId);
    }
    if (district != null) {
      where.add('p.district = ?');
      args.add(district);
    }
    final rows = _db.select(
      '''
      SELECT a.id, a.created_at, a.status, a.zone, a.resolved_at,
             (SELECT MIN(e.created_at) FROM alert_events e
               WHERE e.alert_id = a.id AND e.kind IN
                 ('call_attempt', 'no_answer', 'reached', 'advice',
                  'routed_doctor', 'extra_visit', 'routed_smp', 'ambulance')) AS first_action_at
      FROM alerts a JOIN patients p ON p.id = a.patient_id
      WHERE ${where.join(' AND ')}
      ''',
      args,
    );
    return rows
        .map((Row r) => KpiAlert(
              id: r['id']! as String,
              createdAt: parseTime(r['created_at']) ?? DateTime.now().toUtc(),
              status: AlertStatus.fromName(r['status']),
              zone: Zone.values.firstWhere(
                (Zone z) => z.name == r['zone'],
                orElse: () => Zone.yellow,
              ),
              resolvedAt: parseTime(r['resolved_at']),
              firstActionAt: parseTime(r['first_action_at']),
            ))
        .toList(growable: false);
  }

  static Map<String, Object?> _rowToMap(Row row) {
    final cols = row.keys;
    return <String, Object?>{for (final c in cols) c: row[c]};
  }
}

/// Измерение в проекции для KPI-расчётов.
class KpiReading {
  const KpiReading({
    required this.patientId,
    required this.takenAt,
    required this.type,
    required this.systolic,
    required this.diastolic,
    required this.glucose,
    required this.zone,
    required this.source,
  });

  final String patientId;
  final DateTime takenAt;
  final ReadingType type;
  final double? systolic;
  final double? diastolic;
  final double? glucose;
  final Zone zone;

  /// 'manual' | 'widget' | 'offline' — откуда пришла запись.
  final String source;

  bool get cameFromOfflineQueue => source == 'offline';
}

/// Сигнал в проекции для SLA-метрик куратора.
class KpiAlert {
  const KpiAlert({
    required this.id,
    required this.createdAt,
    required this.status,
    required this.zone,
    required this.resolvedAt,
    required this.firstActionAt,
  });

  final String id;
  final DateTime createdAt;
  final AlertStatus status;
  final Zone zone;
  final DateTime? resolvedAt;
  final DateTime? firstActionAt;

  bool get isRed => zone == Zone.red;

  Duration? get responseTime => firstActionAt?.difference(createdAt);
}

