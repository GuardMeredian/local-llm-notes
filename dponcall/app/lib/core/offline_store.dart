/// Офлайн-хранение пациента: localStorage браузера (shared_preferences).
///
/// Порядок работы:
///   1. запись всегда сначала кладётся локально (`enqueue`) — пациент жмёт
///      «сохранить» и видит результат мгновенно, без сети;
///   2. локальная копия дневника и плана врача держит экран заполненным,
///      когда интернета нет вовсе;
///   3. `flush` отправляет очередь на сервер; `client_id` делает повтор
///      безопасным, поэтому очередь можно слать «вслепую» сколько угодно раз.
///
/// Для MVP достаточно localStorage: объём на пациента — десятки КБ. В боевой
/// версии это заменяется на IndexedDB/SQLite без изменения интерфейса класса.
library;

import 'dart:convert';

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';

/// Результат синхронизации для статус-бейджа.
class SyncStatus {
  const SyncStatus({required this.pending, required this.online, this.error, this.syncedAt});

  final int pending;
  final bool online;
  final String? error;
  final DateTime? syncedAt;

  bool get cleanOnline => online && pending == 0 && error == null;
}

class PatientOfflineStore {
  PatientOfflineStore(this._prefs, this._api, this.patientId);

  final SharedPreferences _prefs;
  final ApiClient _api;
  final String patientId;

  String get _kQueue => 'dp.queue.$patientId';
  String get _kCache => 'dp.cache.$patientId';

  // ------------------------------------------------------------- очередь

  List<Measurement> queue() {
    final raw = _prefs.getString(_kQueue);
    if (raw == null || raw.isEmpty) return <Measurement>[];
    try {
      return asMapList(jsonDecode(raw)).map(Measurement.fromJson).toList(growable: true);
    } catch (_) {
      return <Measurement>[];
    }
  }

  Future<void> _writeQueue(List<Measurement> items) => _prefs.setString(
        _kQueue,
        jsonEncode(items.map((Measurement m) => m.toJson()).toList()),
      );

  /// Локально добавляет запись (сразу после нажатия «Сохранить»).
  Future<Measurement> enqueue(ReadingValues values, {DateTime? takenAt, String source = 'manual'}) async {
    final now = DateTime.now().toUtc();
    final m = Measurement(
      id: newId('local'),
      patientId: patientId,
      clientId: newId('c'),
      values: values,
      takenAt: takenAt ?? now,
      createdAt: now,
      zone: Zone.green, // уточним по плану врача локально, ниже
      source: source,
      synced: false,
    );
    final items = queue()..insert(0, m);
    await _writeQueue(items);
    return m;
  }

  Future<void> replaceQueued(Measurement updated) async {
    final items = queue();
    for (var i = 0; i < items.length; i++) {
      if (items[i].clientId == updated.clientId) {
        items[i] = updated;
        break;
      }
    }
    await _writeQueue(items);
  }

  Future<void> removeQueued(String clientId) async {
    final items = queue()..removeWhere((Measurement m) => m.clientId == clientId);
    await _writeQueue(items);
  }

  // ---------------------------------------------------------- кэш дневника

  Future<void> cacheSnapshot({
    required ThresholdPlan plan,
    required List<Measurement> measurements,
    required DateTime serverTime,
    Patient? patient,
  }) =>
      _prefs.setString(
        _kCache,
        jsonEncode({
          'plan': plan.toJson(),
          'measurements': measurements.map((Measurement m) => m.toJson()).toList(),
          'synced_at': fmtTime(serverTime),
          // Карточка учёта тоже кэшируется: без неё офлайн экран порогов
          // не может показать ФИО, диагноз и следующего приём.
          if (patient != null) 'patient': patient.toJson(),
        }),
      );

  CachedSnapshot? readCache() {
    final raw = _prefs.getString(_kCache);
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw) as Map<String, Object?>;
      return CachedSnapshot(
        plan: ThresholdPlan.fromJson(asMap(j['plan'])),
        measurements: asMapList(j['measurements']).map(Measurement.fromJson).toList(growable: false),
        syncedAt: parseTime(j['synced_at']),
        patient: j['patient'] == null ? null : Patient.fromJson(asMap(j['patient'])),
      );
    } catch (_) {
      return null;
    }
  }

  /// Отправляет всё, что не ушло. Возвращает количество отправленных записей.
  ///
  /// Работает «по одному», чтобы одна битая запись не блокировала очередь:
  /// при ошибке сети останавливаемся, при 4xx — выбрасываем конкретную запись.
  Future<FlushResult> flush() async {
    final items = queue();
    if (items.isEmpty) return const FlushResult(sent: 0, pending: 0, online: true);
    var sent = 0;
    final rest = <Measurement>[];
    String? error;
    var online = true;

    for (final m in items) {
      try {
        await _api.pushMeasurement(m);
        sent++;
      } on ApiFailure catch (e) {
        if (e.status == 0) {
          online = false;
          error = e.message;
          rest.add(m); // сеть легла — остальное дождётся
          continue;
        }
        if (e.status == 401) rethrow;
        // 400 — запись не принять (например, время в будущем): не держим в очереди.
        error = e.message;
      }
    }

    if (rest.isNotEmpty || sent > 0) await _writeQueue(rest);
    return FlushResult(
      sent: sent,
      pending: rest.length,
      online: online,
      error: rest.isEmpty ? error : null,
    );
  }

  Future<void> clear() async {
    await _prefs.remove(_kQueue);
    await _prefs.remove(_kCache);
  }
}

class CachedSnapshot {
  const CachedSnapshot({
    required this.plan,
    required this.measurements,
    this.syncedAt,
    this.patient,
  });

  final ThresholdPlan plan;
  final List<Measurement> measurements;
  final DateTime? syncedAt;

  /// Карточка пациента на момент последней успешной синхронизации.
  final Patient? patient;
}

class FlushResult {
  const FlushResult({required this.sent, required this.pending, required this.online, this.error});

  final int sent;
  final int pending;
  final bool online;
  final String? error;

  /// Есть ли смысл показывать «офлайн»: очередь не пуста или сети нет.
  bool get needsAttention => !online || pending > 0;
}
