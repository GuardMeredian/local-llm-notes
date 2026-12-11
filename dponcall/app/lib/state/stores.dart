/// Состояние экранов: пациент (офлайн-первый), куратор (очередь сигналов),
/// врач (пороги). Простые ChangeNotifier — без внешних библиотек состояний.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/widgets.dart';

import '../core/api_client.dart';
import '../core/live_channel.dart';
import '../core/offline_store.dart';
import '../core/session.dart';

/// --------------------------------------------------------------- пациент

class PatientStore extends ChangeNotifier {
  PatientStore({
    required this.api,
    required this.session,
    required PatientOfflineStore offline,
  }) : _offline = offline; // ignore: prefer_initializing_formals

  final ApiClient api;
  final Session session;
  final PatientOfflineStore _offline;


  Patient? patient;
  ThresholdPlan plan = ThresholdPlan.empty;
  List<Measurement> history = <Measurement>[]; // синхронные + локальные, по убыванию
  List<Alert> myAlerts = <Alert>[];

  bool loading = false;
  String? error;
  bool online = true;
  DateTime? lastSyncAt;

  int get pendingCount => _offline.queue().length;
  bool get hasPending => pendingCount > 0;

  /// Измерения за последние [days] дней, по возрастанию — для графика.
  List<Measurement> recent(int days, {ReadingType? type}) {
    final from = DateTime.now().toUtc().subtract(Duration(days: days));
    final list = history.where((Measurement m) => m.takenAt.isAfter(from));
    final filtered = type == null ? list : list.where((Measurement m) => m.values.type == type);
    return filtered.toList()..sort((Measurement a, Measurement b) => a.takenAt.compareTo(b.takenAt));
  }

  Measurement? lastOf(ReadingType type) {
    for (final m in history) {
      if (m.values.type == type) return m;
    }
    return null;
  }

  /// Первый экран: сразу из локального кэша (работает без сети),
  /// затем дозагружаем с сервера, если он доступен.
  Future<void> load() async {
    loading = true;
    error = null;
    notifyListeners();

    final cached = _offline.readCache();
    if (cached != null) {
      plan = cached.plan;
      patient ??= cached.patient;
      history = _merge(cached.measurements, _offline.queue());
      lastSyncAt = cached.syncedAt;
      notifyListeners();
    }

    try {
      final data = await api.bootstrap();
      patient = Patient.fromJson(asMap(data['patient']));
      plan = ThresholdPlan.fromJson(asMap(data['plan']));
      final serverList = asMapList(data['measurements']).map(Measurement.fromJson).toList();
      myAlerts = asMapList(data['alerts']).map(Alert.fromJson).toList();
      online = true;
      lastSyncAt = parseTime(data['server_time']) ?? DateTime.now().toUtc();
      history = _merge(serverList, _offline.queue());
      await _offline.cacheSnapshot(
        plan: plan,
        measurements: serverList,
        serverTime: lastSyncAt!,
        patient: patient,
      );
    } on ApiFailure catch (e) {
      online = false;
      if (e.isUnauthorized) {
        loading = false;
        error = 'Сессия истекла, войдите снова.';
        notifyListeners();
        session.handleAuthFailure();
        return;
      }
      // Офлайн — не авария: показываем кэш. Авария — только когда кэша нет.
      if (cached == null) error = e.message;
    }

    loading = false;
    notifyListeners();
    // Есть очередь — пробуем отправить (например, связь вернулась).
    if (hasPending) await syncQueue();
  }

  /// Сохранение записи: мгновенно локально с локальной оценкой зоны,
  /// затем — попытка отправить. Пациент не ждёт сеть.
  Future<SaveOutcome> saveReading(ReadingValues values, {DateTime? takenAt}) async {
    final local = await _offline.enqueue(values, takenAt: takenAt);
    final evaluation = ZoneEngine.instance.evaluate(values, plan);
    final stamped = local.copyWith(zone: evaluation.zone, exceedances: evaluation.exceedances);
    await _offline.replaceQueued(stamped);
    history = _merge(
      history.where((Measurement m) => m.clientId != stamped.clientId).toList(),
      <Measurement>[stamped],
    );
    notifyListeners();

    if (!online) return SaveOutcome(savedLocally: stamped, evaluation: evaluation, synced: false);

    try {
      final response = await api.pushMeasurement(stamped);
      await _offline.removeQueued(stamped.clientId);
      final confirmed = Measurement.fromJson(asMap(response['measurement'])).copyWith(synced: true);
      final serverZone = asMap(response['evaluation']);
      history = _merge(
        history.where((Measurement m) => m.clientId != confirmed.clientId).toList(),
        <Measurement>[confirmed],
      );
      final alertJson = response['alert'];
      if (alertJson != null) {
        myAlerts = <Alert>[Alert.fromJson(asMap(alertJson)), ...myAlerts];
      }
      lastSyncAt = DateTime.now().toUtc();
      error = null;
      notifyListeners();
      return SaveOutcome(
        savedLocally: confirmed,
        evaluation: ReadingEvaluation(
          zone: Zone.values.firstWhere(
            (Zone z) => z.name == serverZone['zone'],
            orElse: () => evaluation.zone,
          ),
          exceedances: asMapList(serverZone['exceedances'])
              .map((Map<String, Object?> e) => Exceedance.fromJson(e))
              .toList(growable: false),
        ),
        synced: true,
      );
    } on ApiFailure catch (e) {
      if (e.isUnauthorized) {
        session.handleAuthFailure();
        return SaveOutcome(savedLocally: stamped, evaluation: evaluation, synced: false);
      }
      online = false; // запись осталась в очереди
      notifyListeners();
      return SaveOutcome(savedLocally: stamped, evaluation: evaluation, synced: false);
    }
  }

  /// Принудительная отправка очереди (кнопка в статусе и при возврате связи).
  Future<void> syncQueue() async {
    if (!hasPending) return;
    try {
      final result = await _offline.flush();
      online = result.online;
      if (result.sent > 0) {
        lastSyncAt = DateTime.now().toUtc();
        // Догружаем подтверждённые сервером значения с зонами.
        final serverList = await api.measurements(limit: 200);
        history = _merge(serverList, _offline.queue());
        notifyListeners();
      }
    } on ApiFailure catch (e) {
      if (e.isUnauthorized) {
        session.handleAuthFailure();
        return;
      }
      online = false;
    }
    notifyListeners();
  }

  static List<Measurement> _merge(List<Measurement> server, List<Measurement> local) {
    final byClient = <String, Measurement>{
      for (final m in server) m.clientId: m,
      for (final m in local) m.clientId: m, // локальные перекрывают
    };
    final list = byClient.values.toList()
      ..sort((Measurement a, Measurement b) => b.takenAt.compareTo(a.takenAt));
    return list;
  }
}

class SaveOutcome {
  const SaveOutcome({
    required this.savedLocally,
    required this.evaluation,
    required this.synced,
  });

  final Measurement savedLocally;
  final ReadingEvaluation evaluation;
  final bool synced;
}

/// --------------------------------------------------------------- куратор

class CuratorStore extends ChangeNotifier {
  CuratorStore({required this.api, required this.session});

  final ApiClient api;
  final Session session;

  List<Alert> queue = <Alert>[]; // новые и в работе
  List<Alert> routed = <Alert>[]; // переданные по маршруту
  List<Alert> closed = <Alert>[]; // разобанные за период
  List<PatientSummary> patients = <PatientSummary>[];
  Map<String, Object?> kpi = <String, Object?>{};

  bool loading = false;
  String? error;
  bool online = true;
  DateTime? lastUpdateAt;
  String liveTransport = 'подключение…';

  /// Мигнул новый сигнал — для подсветки и звукового/визуального уведомления.
  String? recentlyArrivedAlertId;

  Alert? selected;
  int get newCount => queue.where((Alert a) => a.status == AlertStatus.newAlert).length;
  int get overdueCount {
    final now = DateTime.now();
    return queue
        .where((Alert a) => a.zone == Zone.red && a.isOverdue(now, minutes: session.slaMinutes))
        .length;
  }

  /// [silent] — фоновое обновление по SSE/опросу: не показываем скелетон.
  Future<void> refresh({bool silent = false}) async {
    if (!silent) {
      loading = true;
      notifyListeners();
    }
    try {
      final all = await api.alerts(onlyOpen: false, limit: 200);
      queue = all.where((Alert a) => a.status.isOpen).toList();
      routed = all.where((Alert a) => a.status == AlertStatus.routed).toList();
      closed = all
          .where((Alert a) => a.status == AlertStatus.resolved || a.status == AlertStatus.falseAlarm)
          .toList();
      patients = await api.patients(limit: 200);
      kpi = await api.kpi(days: 30);
      online = true;
      error = null;
      lastUpdateAt = DateTime.now();
    } on ApiFailure catch (e) {
      if (e.isUnauthorized) {
        // Кабинет не должен оставаться со спиннером и «данные не загружены»:
        // гасим загрузку, говорим что случилось, и сбрасываем сессию — роутер
        // с refreshListenable вернёт на вход.
        loading = false;
        online = false;
        error = 'Сессия истекла, войдите снова.';
        notifyListeners();
        session.handleAuthFailure();
        return;
      }
      online = false;
      if (!silent) error = e.message;
    }
    loading = false;
    notifyListeners();
  }

  Future<void> openDetail(Alert alert) async {
    try {
      final data = await api.alert(alert.id);
      selected = Alert.fromJson(asMap(data['alert']));
      notifyListeners();
    } on ApiFailure catch (e) {
      error = e.message;
      notifyListeners();
    }
  }

  /// Действие куратора: набор, дозвон, маршрутизация, закрытие.
  Future<bool> act(Alert alert, AlertEventKind kind, {String? note}) async {
    try {
      final updated = await api.addAlertEvent(alert.id, kind, note: note);
      queue = queue.map((Alert a) => a.id == updated.id ? updated : a).toList();
      closed = updated.isOpen ? closed : <Alert>[updated, ...closed.where((Alert a) => a.id != updated.id)];
      if (selected?.id == updated.id) selected = updated;
      recentlyArrivedAlertId = null;
      error = null;
      notifyListeners();
      return true;
    } on ApiFailure catch (e) {
      if (e.isUnauthorized) {
        session.handleAuthFailure();
        return false;
      }
      error = e.message;
      notifyListeners();
      return false;
    }
  }

  // -------------------------------------------------- живой канал (SSE)

  LiveChannelHandle? _channel;

  void startLive() {
    if (_channel != null) return;
    _channel = createLiveChannel(
      url: api.eventsUrl(),
      refresh: () => refresh(silent: true),
      onMessage: (LiveMessage message) => _onLive(message),
    )..start();
    liveTransport = _channel?.transportLabel ?? '—';
    notifyListeners();
  }

  void _onLive(LiveMessage message) {
    liveTransport = _channel?.transportLabel ?? liveTransport;
    switch (message.name) {
      case 'alert.created':
        final alert = Alert.fromJson(message.data);
        if (!queue.any((Alert a) => a.id == alert.id)) {
          queue = <Alert>[alert, ...queue];
          recentlyArrivedAlertId = alert.id;
        }
      case 'alert.updated':
        final alert = Alert.fromJson(message.data);
        queue = queue.map((Alert a) => a.id == alert.id ? alert : a).toList();
        if (selected?.id == alert.id) selected = alert;
      case 'measurement.created':
      case 'plan.updated':
      default:
        // Любое другое событие — тихая перезагрузка очереди.
        refresh(silent: true);
    }
    lastUpdateAt = DateTime.now();
    notifyListeners();
  }

  void clearArrived() {
    if (recentlyArrivedAlertId == null) return;
    recentlyArrivedAlertId = null;
    notifyListeners();
  }

  Future<void> stopLive() async {
    await _channel?.stop();
    _channel = null;
  }

  /// Ссылка на PDF-отчёт пациента для кнопки «Отчёт».
  String reportUrl(String patientId, {int days = 30}) => api.reportUrl(patientId, days: days);

  String cohortReportUrl({int days = 30}) => api.cohortReportUrl(days: days);
}

/// ----------------------------------------------------------------- врач

class DoctorStore extends ChangeNotifier {
  DoctorStore({required this.api, required this.session});

  final ApiClient api;
  final Session session;

  List<PatientSummary> patients = <PatientSummary>[];
  Patient? patient;
  ThresholdPlan plan = ThresholdPlan.empty;
  List<Measurement> measurements = <Measurement>[];
  List<Alert> alerts = <Alert>[];
  Map<String, Object?> kpi = <String, Object?>{};

  bool loading = false;
  bool saving = false;
  String? error;
  String? savedInfo;

  Future<void> loadList() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      patients = await api.patients(limit: 200);
    } on ApiFailure catch (e) {
      if (e.isUnauthorized) {
        loading = false;
        error = 'Сессия истекла, войдите снова.';
        notifyListeners();
        session.handleAuthFailure();
        return;
      }
      error = e.message;
    }
    loading = false;
    notifyListeners();
  }

  Future<void> open(String patientId, {int days = 30}) async {
    loading = true;
    error = null;
    savedInfo = null;
    notifyListeners();
    try {
      final data = await api.patient(patientId, days: days);
      patient = Patient.fromJson(asMap(data['patient']));
      plan = ThresholdPlan.fromJson(asMap(data['plan']));
      measurements = asMapList(data['measurements']).map(Measurement.fromJson).toList();
      alerts = asMapList(data['alerts']).map(Alert.fromJson).toList();
      kpi = asMap(data['kpi']);
    } on ApiFailure catch (e) {
      if (e.isUnauthorized) {
        loading = false;
        error = 'Сессия истекла, войдите снова.';
        notifyListeners();
        session.handleAuthFailure();
        return;
      }
      error = e.message;
    }
    loading = false;
    notifyListeners();
  }

  /// Врач меняет пороги и целевые — это единственная «настройка» в продукте.
  Future<bool> savePlan(ThresholdPlan next) async {
    final id = patient?.id;
    if (id == null) return false;
    saving = true;
    error = null;
    savedInfo = null;
    notifyListeners();
    try {
      plan = await api.savePlan(id, next);
      savedInfo = 'Пороги сохранены. Панель куратора и сигналы пациента '
          'теперь считаются по ним.';
      saving = false;
      notifyListeners();
      return true;
    } on ApiFailure catch (e) {
      saving = false;
      if (e.isUnauthorized) {
        session.handleAuthFailure();
        return false;
      }
      error = e.message;
      notifyListeners();
      return false;
    }
  }
}

/// -------------------------------------------------- области видимости

class SessionScope extends InheritedNotifier<Session> {
  const SessionScope({required super.notifier, required super.child, super.key});

  static Session of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SessionScope>()!.notifier!;
}

class PatientScope extends InheritedNotifier<PatientStore> {
  const PatientScope({required super.notifier, required super.child, super.key});

  static PatientStore of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PatientScope>()!.notifier!;
}

class CuratorScope extends InheritedNotifier<CuratorStore> {
  const CuratorScope({required super.notifier, required super.child, super.key});

  static CuratorStore of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<CuratorScope>()!.notifier!;
}

class DoctorScope extends InheritedNotifier<DoctorStore> {
  const DoctorScope({required super.notifier, required super.child, super.key});

  static DoctorStore of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DoctorScope>()!.notifier!;
}
