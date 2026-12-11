/// HTTP API «Диспансер на связи».
///
/// Роль-модель:
///   patient  — свои данные: план врача, дневник, отправка записей (офлайн-очередь
///              приходит сюда же после восстановления связи);
///   curator  — чужие данные в объёме закреплённых пациентов: сигналы, обзвон,
///              маршрутизация, KPI, отчёт;
///   doctor   — назначение порогов и целевых + просмотр динамики.
///
/// Приложение не ставит диагнозы: сервер лишь сравнивает значение с порогами,
/// сохранёнными врачом, и создаёт сигнал.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';

import 'auth.dart';
import 'events.dart';
import 'kpi.dart';
import 'report_pdf.dart';
import 'repository.dart';

/// Исключение с HTTP-кодом для единообразных ответов об ошибках.
class ApiException implements Exception {
  ApiException(this.status, this.message);
  final int status;
  final String message;
}

class Api {
  Api({
    required this.repository,
    required this.auth,
    required this.hub,
    required this.kpiService,
    required this.reports,
    this.staticDir,
    this.orgName = 'Кардиологический диспансер',
    this.exposeDemoAccounts = true,
  });

  final Repository repository;
  final AuthService auth;
  final EventHub hub;
  final KpiService kpiService;
  final ReportBuilder reports;
  final String? staticDir;
  final String orgName;

  /// Показать на экране входа готовые демо-доступы (только для демо-сборки).
  final bool exposeDemoAccounts;

  static const String _tokenParam = 'access_token';

  /// Основной обработчик: API + раздача собранного клиента.
  Handler get handler {
    final r = Router();

    // ------------------------------------------------------------- служебное
    r.get('/api/health', (Request req) => _json({'ok': true, 'time': fmtTime(DateTime.now().toUtc())}));

    /// Метаданные для экрана входа: название учреждения и демо-доступы.
    /// В боевом контуре `exposeDemoAccounts` обязан быть выключен.
    r.get('/api/meta', (Request req) => _json({
          'org': orgName,
          'sla_minutes': KpiService.slaMinutes,
          'demo_accounts': exposeDemoAccounts ? _demoAccounts() : const <Object?>[],
          'disclaimer': 'Приложение фиксирует значения и сравнивает их с порогами врача. '
              'Не является диагностикой.',
        }));

    // ---------------------------------------------------------------- auth
    r.post('/api/auth/login', (Request req) async {
      final body = await _body(req);
      final login = asString(body['login']).trim().toLowerCase();
      final password = asString(body['password']);
      if (login.isEmpty || password.isEmpty) {
        throw ApiException(400, 'Укажите логин и пароль');
      }
      try {
        final session = auth.login(login, password);
        return _json({
          'token': session.token,
          'user': session.user.toJson(),
          'server_time': fmtTime(DateTime.now().toUtc()),
        });
      } on AuthError catch (e) {
        throw ApiException(401, e.message);
      }
    });

    r.post('/api/auth/logout', (Request req) {
      auth.logout(_tokenOf(req));
      return _json({'ok': true});
    });

    r.get('/api/auth/me', (Request req) {
      final ctx = _require(req);
      return _json({
        'user': ctx.user.toJson(),
        'server_time': fmtTime(DateTime.now().toUtc()),
        if (ctx.patient != null) 'patient': ctx.patient!.toJson(),
      });
    });

    // ------------------------------------------------------- пациент: дневник
    r.get('/api/patient/bootstrap', (Request req) async {
      final ctx = _require(req, roles: {Role.patient});
      final patientId = ctx.user.patientId!;
      final from = DateTime.now().toUtc().subtract(const Duration(days: 60));
      final measurements = repository.measurementsFor(patientId, from: from, limit: 200);
      final alerts = repository.alertsForPatient(patientId, limit: 20);
      final plan = repository.planFor(patientId);
      return _json({
        'patient': ctx.patient!.toJson(),
        'plan': plan.toJson(),
        'measurements': measurements.map((Measurement m) => m.toJson()).toList(),
        'alerts': alerts.map((Alert a) => a.toJson()).toList(),
        'server_time': fmtTime(DateTime.now().toUtc()),
      });
    });

    /// Приём записи дневника. Идемпотентность по `client_id` — повторная
    /// отправка из офлайн-очереди не создаёт дубль и не поднимает второй сигнал.
    r.post('/api/patient/measurements', (Request req) async {
      final ctx = _require(req, roles: {Role.patient});
      final body = await _body(req);
      final patientId = ctx.user.patientId!;
      final clientId = asStringOrNull(body['client_id']);
      if (clientId == null) throw ApiException(400, 'Нет client_id');

      final existing = repository.measurementExists(clientId);
      if (existing) {
        final m = _findByClient(clientId);
        return _json({
          'measurement': m?.toJson(),
          'duplicated': true,
          'server_time': fmtTime(DateTime.now().toUtc()),
        });
      }

      final type = ReadingType.values.firstWhere(
        (ReadingType t) => t.name == body['type'],
        orElse: () => ReadingType.bp,
      );
      final values = ReadingValues(
        type: type,
        systolic: _sanitize(MetricType.bpSystolic, asDouble(body['systolic'])),
        diastolic: _sanitize(MetricType.bpDiastolic, asDouble(body['diastolic'])),
        pulse: _sanitize(MetricType.pulse, asDouble(body['pulse'])),
        glucose: _sanitize(MetricType.glucose, asDouble(body['glucose'])),
        contextId: asStringOrNull(body['context_id']),
        note: asStringOrNull(body['note']),
      );
      if (values.isEmpty) throw ApiException(400, 'Запись пустая');

      final takenAt = parseTime(body['taken_at']) ?? DateTime.now().toUtc();
      // Опоздавшая из офлайна запись не должна приходить «из будущего».
      if (takenAt.isAfter(DateTime.now().toUtc().add(const Duration(minutes: 5)))) {
        throw ApiException(400, 'Время записи в будущем');
      }
      final wasOffline = DateTime.now().toUtc().difference(takenAt) > const Duration(minutes: 20);

      final plan = repository.planFor(patientId);
      final evaluation = ZoneEngine.instance.evaluate(values, plan);
      final now = DateTime.now().toUtc();
      final measurement = Measurement(
        id: newId('m'),
        patientId: patientId,
        clientId: clientId,
        values: values,
        takenAt: takenAt,
        createdAt: now,
        zone: evaluation.zone,
        exceedances: evaluation.exceedances,
        source: wasOffline ? 'offline' : asString(body['source'], 'manual'),
      );
      final saved = repository.insertMeasurement(measurement);

      Alert? alert;
      if (_shouldSignal(patientId, evaluation.zone)) {
        alert = _createAlert(ctx.patient!, saved, evaluation, wasOffline: wasOffline);
      }
      hub.publish(
        LiveEventKind.measurementCreated,
        {'patient_id': patientId, 'measurement': saved.toJson()},
      );
      return _json({
        'measurement': saved.toJson(),
        'evaluation': evaluation.toJson(),
        'alert': alert?.toJson(),
        'server_time': fmtTime(now),
      }, status: 201);
    });

    r.get('/api/patient/measurements', (Request req) {
      final ctx = _require(req, roles: {Role.patient});
      final q = req.url.queryParameters;
      final ms = repository.measurementsFor(
        ctx.user.patientId!,
        from: parseTime(q['from']),
        to: parseTime(q['to']),
        type: q['type'] == null ? null : ReadingType.values.firstWhere(
          (ReadingType t) => t.name == q['type'],
          orElse: () => ReadingType.bp,
        ),
        limit: asIntOr(q['limit'], 300),
      );
      return _json({
        'measurements': ms.map((Measurement m) => m.toJson()).toList(),
        'server_time': fmtTime(DateTime.now().toUtc()),
      });
    });

    // ------------------------------------------------------ куратор: сигналы
    r.get('/api/alerts', (Request req) {
      final ctx = _require(req, roles: {Role.curator, Role.doctor});
      final q = req.url.queryParameters;
      final alerts = repository.alerts(
        onlyOpen: q['open'] == '1' || q['open'] == 'true',
        zone: q['zone'] == null || q['zone'] == 'all'
            ? null
            : Zone.values.firstWhere((Zone z) => z.name == q['zone'], orElse: () => Zone.red),
        curatorId: _scopeCurator(ctx.user),
        district: asStringOrNull(q['district']),
        query: asStringOrNull(q['q']),
        limit: asIntOr(q['limit'], 100),
      );
      final now = DateTime.now().toUtc();
      return _json({
        'alerts': alerts.map((Alert a) => a.toJson()).toList(),
        'now': fmtTime(now),
        'sla_minutes': KpiService.slaMinutes,
      });
    });

    r.get('/api/alerts/<id>', (Request req, String id) {
      final ctx = _require(req, roles: {Role.curator, Role.doctor});
      final alert = repository.alertById(id);
      if (alert == null) throw ApiException(404, 'Сигнал не найден');
      _ensureCuratorSees(ctx.user, alert.patientId);
      return _json({
        'alert': alert.toJson(),
        'measurement': repository.measurementById(alert.measurementId)?.toJson(),
        'patient': repository.patientById(alert.patientId)?.toJson(),
        'plan': repository.planFor(alert.patientId).toJson(),
      });
    });

    /// Действие куратора по сигналу: набор, дозвон, маршрутизация, закрытие.
    r.post('/api/alerts/<id>/events', (Request req, String id) async {
      final ctx = _require(req, roles: {Role.curator, Role.doctor});
      final alert = repository.alertById(id);
      if (alert == null) throw ApiException(404, 'Сигнал не найден');
      _ensureCuratorSees(ctx.user, alert.patientId);
      final body = await _body(req);
      final kind = AlertEventKind.fromName(body['kind']);
      final note = asStringOrNull(body['note']);

      repository.insertAlertEvent(AlertEvent(
        id: newId('ev'),
        alertId: alert.id,
        kind: kind,
        createdAt: DateTime.now().toUtc(),
        actorName: ctx.user.name,
        note: note,
      ));
      final next = _statusForKind(kind, alert.status);
      repository.updateAlertStatus(
        alert.id,
        status: next,
        assignedTo: ctx.user.id,
        assignedName: ctx.user.name,
        resolvedAt: next.isOpen ? null : DateTime.now().toUtc(),
        outcome: note ?? kind.label,
      );
      final updated = repository.alertById(alert.id)!;
      hub.publish(LiveEventKind.alertUpdated, updated.toJson());
      return _json({'alert': updated.toJson()});
    });

    // ------------------------------------------------------- пациенты/когорта
    r.get('/api/patients', (Request req) {
      final ctx = _require(req, roles: {Role.curator, Role.doctor});
      final q = req.url.queryParameters;
      final rows = repository.patientRows(
        curatorId: _scopeCurator(ctx.user),
        doctorId: ctx.user.isDoctor ? ctx.user.id : null,
        district: asStringOrNull(q['district']),
        query: asStringOrNull(q['q']),
        limit: asIntOr(q['limit'], 200),
      );
      return _json({
        'patients': rows.map((PatientRow r) => r.toJson()).toList(),
        'server_time': fmtTime(DateTime.now().toUtc()),
      });
    });

    r.get('/api/patients/<id>', (Request req, String id) {
      final ctx = _require(req, roles: {Role.curator, Role.doctor});
      final patient = repository.patientById(id);
      if (patient == null) throw ApiException(404, 'Пациент не найден');
      _ensureCuratorSees(ctx.user, id);
      final plan = repository.planFor(id);
      final days = asIntOr(req.url.queryParameters['days'], 30);
      final from = DateTime.now().toUtc().subtract(Duration(days: days));
      final rows = repository
          .patientRows(query: patient.cardNo, limit: 1)
          .where((PatientRow r) => r.patient.id == id)
          .toList();
      return _json({
        'patient': patient.toJson(),
        'plan': plan.toJson(),
        'measurements': repository
            .measurementsFor(id, from: from, limit: 1000)
            .map((Measurement m) => m.toJson())
            .toList(),
        'alerts': repository
            .alertsForPatient(id, from: from, limit: 100)
            .map((Alert a) => a.toJson())
            .toList(),
        'kpi': kpiService.forPatient(id, from: from, to: DateTime.now().toUtc(), plan: plan).toJson(),
        'week': rows.isEmpty ? null : rows.first.toJson(),
      });
    });

    // ------------------------------------------------------- врач: пороги
    r.put('/api/patients/<id>/plan', (Request req, String id) async {
      final ctx = _require(req, roles: {Role.doctor});
      final patient = repository.patientById(id);
      if (patient == null) throw ApiException(404, 'Пациент не найден');
      final body = await _body(req);
      final incoming = ThresholdPlan.fromJson(body);
      final validated = _validatePlan(incoming);
      repository.savePlan(
        id,
        validated,
        updatedById: ctx.user.id,
        updatedByName: ctx.user.name,
      );
      final plan = repository.planFor(id);
      hub.publish(LiveEventKind.planUpdated, {'patient_id': id, 'plan': plan.toJson()});
      return _json({'plan': plan.toJson(), 'patient': repository.patientById(id)!.toJson()});
    });

    // ---------------------------------------------------------------- KPI
    r.get('/api/kpi', (Request req) {
      final ctx = _require(req, roles: {Role.curator, Role.doctor});
      final days = asIntOr(req.url.queryParameters['days'], 30).clamp(7, 180);
      final kpi = kpiService.compute(
        days: days,
        curatorId: _scopeCurator(ctx.user),
        district: asStringOrNull(req.url.queryParameters['district']),
      );
      return _json(kpi.toJson());
    });

    // ------------------------------------------------------------- отчёты
    r.get('/api/patients/<id>/report.pdf', (Request req, String id) async {
      final ctx = _require(req, roles: {Role.curator, Role.doctor});
      final patient = repository.patientById(id);
      if (patient == null) throw ApiException(404, 'Пациент не найден');
      _ensureCuratorSees(ctx.user, id);
      final days = asIntOr(req.url.queryParameters['days'], 30).clamp(7, 180);
      final to = DateTime.now().toUtc();
      final from = to.subtract(Duration(days: days));
      final bytes = await reports.patientReport(
        patient: patient,
        plan: repository.planFor(id),
        from: from,
        to: to,
        generatedBy: '${ctx.user.role.label} ${ctx.user.name}',
      );
      return Response(
        200,
        body: bytes,
        headers: {
          'content-type': 'application/pdf; charset=utf-8',
          'content-disposition':
              'inline; filename="report_${_ascii(patient.cardNo)}_${days}d.pdf"',
        },
      );
    });

    r.get('/api/kpi/report.pdf', (Request req) async {
      final ctx = _require(req, roles: {Role.curator, Role.doctor});
      final days = asIntOr(req.url.queryParameters['days'], 30).clamp(7, 180);
      final kpi = kpiService.compute(
        days: days,
        curatorId: _scopeCurator(ctx.user),
        district: asStringOrNull(req.url.queryParameters['district']),
      );
      final rows = repository.patientRows(curatorId: _scopeCurator(ctx.user), limit: 500);
      final bytes = await cohortReport(kpi: kpi, rows: rows, orgName: orgName);
      return Response(200, body: bytes, headers: {
        'content-type': 'application/pdf; charset=utf-8',
        'content-disposition': 'inline; filename="cohort_${days}d.pdf"',
      });
    });

    // ---------------------------------------------------------- SSE-поток
    r.get('/api/events', _events);

    // ------------------------------------------------------------- статика
    final dir = staticDir;
    Handler handler = r.call;
    if (dir != null && Directory(dir).existsSync()) {
      final staticHandler = createStaticHandler(
        dir,
        defaultDocument: 'index.html',
        serveFilesOutsidePath: false,
      );
      handler = (Request req) async {
        final path = '/${req.url.path}';
        if (path.startsWith('/api/')) return r.call(req);
        final response = await staticHandler(req);
        // SPA: неизвестные пути отдаём index.html, чтобы работал прямой вход
        // на /curator, /patient и т.п.
        if (response.statusCode == 404) {
          final index = File('$dir/index.html');
          if (index.existsSync()) {
            return Response.ok(index.readAsBytesSync(), headers: {
              'content-type': 'text/html; charset=utf-8',
            });
          }
        }
        return response;
      };
    }

    return staticCacheControl()(handler);
  }

  // ------------------------------------------------------------- кэширование

  /// Политика кэширования для пути.
  ///
  /// Это не косметика, а вторая половина корня 401. Без `Cache-Control`
  /// браузер применяет «эвристическую» свежесть (RFC 9111 §4.2.2) и вообще не
  /// обращается на сервер: `main.dart.js` отдавался только с Last-Modified и
  /// слабым ETag, поэтому вкладка исполняла старый бандл, а фикс токена в неё
  /// не попадал. Ответы API тоже обязаны не кэшироваться: URL списка всегда
  /// один и тот же (`/api/patients?limit=200`), и закешированный 401
  /// воспроизводился бы в консоли даже после починки клиента.
  static String cachePolicyFor(String path) {
    if (path == '/api' || path.startsWith('/api/')) return _noStore;
    // CanvasKit и шрифты версионируются вместе со сборкой, их можно отдавать
    // надолго.
    if (path.startsWith('/canvaskit/')) return _immutable;
    if (_immutableExtensions.any(path.endsWith)) return _immutable;
    // Assets и иконки: долго, но не «век» — манифесты ассетов меняются.
    if (path.startsWith('/assets/') || path.startsWith('/icons/')) return _shortCache;
    // Всё, что участвует в загрузке приложения (index.html,
    // flutter_bootstrap.js, flutter.js, main.dart.js, manifest.json,
    // flutter_service_worker.js, version.json) и SPA-fallback на путь роли:
    // обязательная ревалидация. Дешевый 304 по ETag/Last-Modified делает
    // shelf_static, поэтому «no-cache» не означает повторную отдачу 3 МБ.
    return _mustRevalidate;
  }

  // ------------------------------------------------------------- вспомогательное

  /// Контекст запроса: пользователь + (для пациента) его карточка.
  ({AppUser user, Patient? patient}) _require(Request req, {Set<Role>? roles}) {
    final user = auth.userByToken(_tokenOf(req));
    if (user == null) throw ApiException(401, 'Нужна авторизация');
    if (roles != null && !roles.contains(user.role)) {
      throw ApiException(403, 'Роль «${user.role.label}» не имеет доступа');
    }
    Patient? patient;
    if (user.patientId != null) patient = repository.patientById(user.patientId!);
    if (user.isPatient && patient == null) throw ApiException(409, 'Карточка пациента не найдена');
    return (user: user, patient: patient);
  }

  /// Куратор видит только закреплённых за ним пациентов.
  String? _scopeCurator(AppUser user) => user.isCurator ? user.id : null;

  void _ensureCuratorSees(AppUser ctx, String patientId) {
    if (!ctx.isCurator) return;
    final patient = repository.patientById(patientId);
    if (patient == null) throw ApiException(404, 'Пациент не найден');
    if (patient.curatorId != ctx.id) {
      throw ApiException(403, 'Пациент закреплён за другим куратором');
    }
  }

  String? _tokenOf(Request req) {
    final header = req.headers['authorization'];
    if (header != null && header.toLowerCase().startsWith('bearer ')) {
      return header.substring(7).trim();
    }
    // EventSource и ссылка на PDF не могут отправить заголовок —
    // разрешаем токен в query, но только для GET.
    return req.url.queryParameters[_tokenParam];
  }

  Future<Map<String, Object?>> _body(Request req) async {
    final raw = await req.readAsString();
    if (raw.trim().isEmpty) return <String, Object?>{};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, Object?>.from(decoded) : <String, Object?>{};
    } on FormatException {
      throw ApiException(400, 'Ожидался JSON');
    }
  }

  Response _json(Object? data, {int status = 200}) => Response(
        status,
        body: jsonEncode(data),
        headers: {'content-type': 'application/json; charset=utf-8'},
      );

  Measurement? _findByClient(String clientId) => repository.measurementByClient(clientId);

  /// Защита от опечатки: значение не может выйти за физиологический предел
  /// ввода. Это валидация формы, а не медицинская оценка.
  static double? _sanitize(MetricType metric, double? v) {
    if (v == null || !v.isFinite) return null;
    final (lo, hi) = metric.inputRange;
    return v.clamp(lo, hi);
  }

  /// Границы врача должны быть упорядочены, иначе зоны теряют смысл.
  static ThresholdPlan _validatePlan(ThresholdPlan plan) {
    final settings = <MetricSetting>[];
    for (final s in plan.settings) {
      final r = s.rule;
      final critLow = r.critLow;
      final warnLow = r.warnLow;
      final warnHigh = r.warnHigh;
      final critHigh = r.critHigh;
      if (critLow != null && warnLow != null && warnLow < critLow) {
        throw ApiException(400, '${s.metric.short}: нижняя жёлтая граница не может быть ниже красной');
      }
      if (warnHigh != null && critHigh != null && critHigh < warnHigh) {
        throw ApiException(400, '${s.metric.short}: красная граница не может быть ниже жёлтой');
      }
      final tl = s.targetLow;
      final th = s.targetHigh;
      if (tl != null && th != null && th < tl) {
        throw ApiException(400, '${s.metric.short}: целевой коридор перевёрнут');
      }
      settings.add(s);
    }
    return ThresholdPlan(
      settings: settings,
      preset: plan.preset,
      comment: plan.comment,
      updatedByName: plan.updatedByName,
    );
  }

  /// Красная зона сигналит всегда. Жёлтая — не чаще одного раза в сутки,
  /// иначе панель куратора тонет в повторяющихся «наблюдениях».
  bool _shouldSignal(String patientId, Zone zone) {
    if (zone == Zone.red) return true;
    if (zone != Zone.yellow) return false;
    final last = repository.lastYellowAlertAt(patientId);
    return last == null ||
        DateTime.now().toUtc().difference(last) > const Duration(hours: 24);
  }

  Alert _createAlert(Patient patient, Measurement m, ReadingEvaluation e, {required bool wasOffline}) {
    final headline = switch (m.values.type) {
      ReadingType.bp => 'АД ${m.values.headline}',
      ReadingType.glucose => 'Глюкоза ${m.values.headline}',
    };
    final alert = Alert(
      id: newId('al'),
      patientId: patient.id,
      patientFio: patient.fio,
      patientPhone: patient.phone,
      measurementId: m.id,
      zone: e.zone,
      headline: headline,
      readingType: m.values.type,
      createdAt: m.createdAt,
      exceedances: e.exceedances,
      status: AlertStatus.newAlert,
      context: m.values.contextId,
      patientDistrict: patient.district,
      riskGroup: patient.riskGroup,
      wasOffline: wasOffline,
    );
    repository.insertAlert(alert);
    repository.insertAlertEvent(AlertEvent(
      id: newId('ev'),
      alertId: alert.id,
      kind: wasOffline ? AlertEventKind.syncedFromOffline : AlertEventKind.created,
      createdAt: m.createdAt,
      actorName: 'Автоматически',
      note: e.exceedances.map((Exceedance x) => x.explanation).join('; '),
    ));
    final withEvents = repository.alertById(alert.id)!;
    hub.publish(LiveEventKind.alertCreated, withEvents.toJson());
    return withEvents;
  }

  /// Отображение действия куратора в статус сигнала.
  static AlertStatus _statusForKind(AlertEventKind kind, AlertStatus current) {
    switch (kind) {
      case AlertEventKind.resolved:
        return AlertStatus.resolved;
      case AlertEventKind.falseAlarm:
        return AlertStatus.falseAlarm;
      case AlertEventKind.routedDoctor:
      case AlertEventKind.extraVisit:
      case AlertEventKind.routedSmp:
      case AlertEventKind.ambulance:
        return AlertStatus.routed;
      case AlertEventKind.created:
        return current;
      case AlertEventKind.callAttempt:
      case AlertEventKind.noAnswer:
      case AlertEventKind.reached:
      case AlertEventKind.advice:
      case AlertEventKind.comment:
      case AlertEventKind.syncedFromOffline:
        return AlertStatus.inCall;
    }
  }

  /// SSE: новые сигналы приходят в панель без перезагрузки страницы.
  Response _events(Request req) {
    final user = auth.userByToken(_tokenOf(req));
    if (user == null) throw ApiException(401, 'Нужна авторизация');
    final controller = StreamController<List<int>>();
    StreamSubscription<LiveEvent>? sub;
    Timer? heartbeat;

    controller.onListen = () {
      sub = hub.stream.listen((LiveEvent e) {
        // Куратору — только его пациенты; врачу — все (он назначает пороги).
        if (user.isCurator && !_belongsToCurator(e.data, user.id)) return;
        controller.add(utf8.encode(e.toSseFrame()));
      });
      controller.add(utf8.encode(': connected\n\n'));
      heartbeat = Timer.periodic(const Duration(seconds: 25), (_) {
        controller.add(utf8.encode(': ping\n\n'));
      });
    };
    controller.onCancel = () async {
      heartbeat?.cancel();
      await sub?.cancel();
    };

    return Response(
      200,
      body: controller.stream,
      // Без этого dart:io буферизует поток, и браузер не видит ни одного
      // кадра, пока не накопится несколько килобайт: сигнализация молчит.
      context: <String, Object>{'shelf.io.buffer_output': false},
      headers: <String, String>{
        'content-type': 'text/event-stream; charset=utf-8',
        'cache-control': 'no-cache, no-transform',
        'connection': 'keep-alive',
        'x-accel-buffering': 'no',
      },
    );
  }

  /// Список аккаунтов для кнопок быстрого входа: персонал + пара пациентов.
  List<Map<String, Object?>> _demoAccounts() {
    final staff = <Map<String, Object?>>[
      for (final u in repository.usersByRole(Role.curator))
        {'role': 'curator', 'login': u['login'], 'name': u['name']},
      for (final u in repository.usersByRole(Role.doctor))
        {'role': 'doctor', 'login': u['login'], 'name': u['name']},
    ];
    final patients = <Map<String, Object?>>[
      for (final u in repository.usersByRole(Role.patient).take(2))
        {'role': 'patient', 'login': u['login'], 'name': u['name']},
    ];
    return [...staff, ...patients];
  }

  /// Проверка «видит ли куратор этот сигнал» по payload события.
  bool _belongsToCurator(Object? data, String curatorId) {
    if (data is! Map) return true;
    final pid = data['patient_id'];
    if (pid is! String) return true;
    final patient = repository.patientById(pid);
    return patient?.curatorId == curatorId;
  }

  static String _ascii(String s) =>
      s.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
}

/// Ответы API и ошибки не должны попадать в кэш вообще.
const String _noStore = 'no-store';

/// Обязательная ревалидация на каждый запрос (дешёвый 304 по ETag).
const String _mustRevalidate = 'no-cache';

/// Год: годные только ресурсы, меняющиеся вместе со сборкой.
const String _immutable = 'public, max-age=31536000, immutable';

/// Суточное кэширование для ассетов и иконок.
const String _shortCache = 'public, max-age=86400';

/// Расширения статики, которую можно кэшировать надолго.
const List<String> _immutableExtensions = <String>[
  '.woff', '.woff2', '.ttf', '.otf', '.wasm',
];

/// Промежуточный слой `Cache-Control`.
///
/// Отвечает за заголовок на ВСЕЙ статике и на API. Не перетирает явный
/// `cache-control` самого обработчика (SSE сам знает, что ему нужно).
Middleware staticCacheControl() => (Handler inner) {
      return (Request req) async {
        final response = await inner(req);
        if (response.headers.containsKey('cache-control')) return response;
        return response.change(
          headers: <String, String>{
            'cache-control': Api.cachePolicyFor('/${req.url.path}'),
          },
        );
      };
    };

/// Промежуточный слой: CORS для режимов разработки и единообразные ошибки.
Middleware errorAndCorsMiddleware() => (Handler inner) {
      return (Request req) async {
        if (req.method == 'OPTIONS') {
          return Response(204, headers: <String, String>{
            ..._corsHeaders,
            // Preflight тоже не кэшируем сверх max-age: он без авторизации.
            'cache-control': _noStore,
          });
        }
        try {
          final response = await inner(req);
          return response.change(headers: _corsHeaders);
        } on ApiException catch (e) {
          return Response(
            e.status,
            body: jsonEncode({'error': e.message, 'status': e.status}),
            headers: {
              'content-type': 'application/json; charset=utf-8',
              // 401/403 в кэше — это «призрак» ошибки: тот же URL списка
              // (`/api/patients?limit=200`) браузер повторял бы без запроса на
              // сервер, и симптом переживал бы починку токена.
              'cache-control': _noStore,
              ..._corsHeaders,
            },
          );
        } on FileSystemException catch (e) {
          return Response.internalServerError(
            body: jsonEncode({'error': 'Файл недоступен: ${e.osError?.message ?? e.message}'}),
            headers: {
              'content-type': 'application/json; charset=utf-8',
              'cache-control': _noStore,
              ..._corsHeaders,
            },
          );
        } catch (e, st) {
          stderr.writeln('API error: $e\n$st');
          return Response.internalServerError(
            body: jsonEncode({'error': 'Внутренняя ошибка сервера'}),
            headers: {
              'content-type': 'application/json; charset=utf-8',
              'cache-control': _noStore,
              ..._corsHeaders,
            },
          );
        }
      };
    };

const Map<String, String> _corsHeaders = <String, String>{
  'access-control-allow-origin': '*',
  'access-control-allow-headers': 'authorization, content-type',
  'access-control-allow-methods': 'GET, POST, PUT, DELETE, OPTIONS',
  'access-control-max-age': '600',
};
