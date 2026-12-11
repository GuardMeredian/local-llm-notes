/// HTTP-клиент к серверу «Диспансер на связи».
///
/// В демо сервер раздаёт и клиент, и API с одного origin, поэтому базовый URL
/// по умолчанию пустой. Для `flutter run` на другом порту передайте:
///   --dart-define=API_BASE=http://localhost:8090
library;

import 'dart:convert';

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:http/http.dart' as http;

/// Ответ сервера об ошибке, переведённый на человеческий язык.
class ApiFailure implements Exception {
  ApiFailure(this.message, {this.status = 0});

  final String message;
  final int status;

  bool get isUnauthorized => status == 401;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({String? baseUrl, this.tokenProvider, http.Client? client})
      : baseUrl = baseUrl ?? const String.fromEnvironment('API_BASE'),
        client = client ?? http.Client();

  final String baseUrl;

  /// Транспорт вынесен наружу: в `flutter test` системный HttpClient
  /// подменён и всегда отвечает 400, поэтому без инъекции клиент не тестируется.
  final http.Client client;

  /// Отдаёт текущий токен; вставляется как Bearer-заголовок.
  /// Не final: провайдер назначает Session после своего создания, чтобы он
  /// читал живое поле с токеном, а не значение на момент конструирования.
  String? Function()? tokenProvider;

  static const Duration _timeout = Duration(seconds: 15);

  String get origin => baseUrl.isEmpty ? '' : baseUrl;

  Future<Map<String, Object?>> get(String path, {Map<String, String>? query}) =>
      _send('GET', path, query: query);

  Future<Map<String, Object?>> post(String path, [Map<String, Object?>? body]) =>
      _send('POST', path, body: body);

  Future<Map<String, Object?>> put(String path, [Map<String, Object?>? body]) =>
      _send('PUT', path, body: body);

  Future<Map<String, Object?>> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, Object?>? body,
  }) async {
    final params = <String, String>{...?query};
    final uri = params.isEmpty ? Uri.parse('$baseUrl$path') : Uri.parse('$baseUrl$path').replace(queryParameters: params);
    final request = http.Request(method, uri)..headers['content-type'] = 'application/json; charset=utf-8';
    final token = tokenProvider?.call();
    if (token != null && token.isNotEmpty) request.headers['authorization'] = 'Bearer $token';
    if (body != null) request.body = jsonEncode(body);

    try {
      final response = await client.send(request).timeout(_timeout);
      final text = await response.stream.bytesToString();
      final decoded = text.isEmpty ? <String, Object?>{} : jsonDecode(text);
      if (response.statusCode >= 400) {
        final message = decoded is Map
            ? asString(decoded['error'], 'Ошибка сервера (${response.statusCode})')
            : 'Ошибка сервера (${response.statusCode})';
        throw ApiFailure(message, status: response.statusCode);
      }
      return decoded is Map ? Map<String, Object?>.from(decoded) : <String, Object?>{};
    } on ApiFailure {
      rethrow;
    } catch (_) {
      // Офлайн, DNS, таймаут — всё наружу одним понятным текстом.
      throw ApiFailure('Сервер недоступен: записи сохранены локально.', status: 0);
    }
  }

  // --------------------------------------------------------------- auth

  Future<({AppUser user, String token})> login(String login, String password) async {
    final r = await post('/api/auth/login', {'login': login, 'password': password});
    return (
      user: AppUser.fromJson(asMap(r['user'])),
      token: asString(r['token']),
    );
  }

  Future<Map<String, Object?>> me() => get('/api/auth/me');

  Future<Map<String, Object?>> meta() => get('/api/meta');

  Future<void> logout() async {
    try {
      await post('/api/auth/logout');
    } on ApiFailure {
      // выход из офлайна — просто забудем токен
    }
  }

  // ---------------------------------------------------------- patient

  Future<Map<String, Object?>> bootstrap() => get('/api/patient/bootstrap');

  Future<List<Measurement>> measurements({DateTime? from, ReadingType? type, int limit = 300}) async {
    final r = await get('/api/patient/measurements', query: {
      if (from != null) 'from': fmtTime(from),
      if (type != null) 'type': type.name,
      'limit': '$limit',
    });
    return asMapList(r['measurements']).map(Measurement.fromJson).toList(growable: false);
  }

  /// Отправка записи дневника. `clientId` генерируется на устройстве —
  /// повторная отправка того же `clientId` безопасна на сервере.
  Future<Map<String, Object?>> pushMeasurement(Measurement m) => post('/api/patient/measurements', {
        'client_id': m.clientId,
        'type': m.values.type.name,
        if (m.values.systolic != null) 'systolic': m.values.systolic,
        if (m.values.diastolic != null) 'diastolic': m.values.diastolic,
        if (m.values.pulse != null) 'pulse': m.values.pulse,
        if (m.values.glucose != null) 'glucose': m.values.glucose,
        if (m.values.contextId != null) 'context_id': m.values.contextId,
        if (m.values.note != null) 'note': m.values.note,
        'taken_at': fmtTime(m.takenAt),
        if (m.source.isNotEmpty) 'source': m.source,
      });

  // ---------------------------------------------------------- curator

  Future<List<Alert>> alerts({bool onlyOpen = true, Zone? zone, String? query, int limit = 100}) async {
    final r = await get('/api/alerts', query: {
      if (onlyOpen) 'open': '1',
      if (zone != null) 'zone': zone.name,
      if (query != null && query.isNotEmpty) 'q': query,
      'limit': '$limit',
    });
    return asMapList(r['alerts']).map(Alert.fromJson).toList(growable: false);
  }

  Future<Map<String, Object?>> alert(String id) => get('/api/alerts/$id');

  Future<Alert> addAlertEvent(String alertId, AlertEventKind kind, {String? note}) async {
    final r = await post('/api/alerts/$alertId/events', {
      'kind': kind.wire,
      if (note != null && note.isNotEmpty) 'note': note,
    });
    return Alert.fromJson(asMap(r['alert']));
  }

  Future<List<PatientSummary>> patients({String? query, int limit = 200}) async {
    final r = await get('/api/patients', query: {
      if (query != null && query.isNotEmpty) 'q': query,
      'limit': '$limit',
    });
    return asMapList(r['patients'])
        .map((Map<String, Object?> j) => PatientSummary.fromJson(j))
        .toList(growable: false);
  }

  Future<Map<String, Object?>> patient(String id, {int days = 30}) =>
      get('/api/patients/$id', query: {'days': '$days'});

  Future<ThresholdPlan> savePlan(String patientId, ThresholdPlan plan) async {
    final r = await put('/api/patients/$patientId/plan', plan.toJson());
    return ThresholdPlan.fromJson(asMap(r['plan']));
  }

  Future<Map<String, Object?>> kpi({int days = 30}) => get('/api/kpi', query: {'days': '$days'});

  /// Ссылка на PDF: токен в query, потому что ссылку открывает браузер.
  String reportUrl(String patientId, {int days = 30}) {
    final token = tokenProvider?.call() ?? '';
    return Uri.parse('$origin/api/patients/$patientId/report.pdf')
        .replace(queryParameters: {'days': '$days', 'access_token': token})
        .toString();
  }

  String cohortReportUrl({int days = 30}) {
    final token = tokenProvider?.call() ?? '';
    return Uri.parse('$origin/api/kpi/report.pdf')
        .replace(queryParameters: {'days': '$days', 'access_token': token})
        .toString();
  }

  String eventsUrl() {
    final token = tokenProvider?.call() ?? '';
    return Uri.parse('$origin/api/events')
        .replace(queryParameters: {'access_token': token})
        .toString();
  }
}

