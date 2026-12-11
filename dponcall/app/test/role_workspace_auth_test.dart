/// Кабинеты куратора и врача сразу после входа обязаны получить данные.
///
/// Живой симптом (скриншот): вход прошёл, роль определена, рельс показывает
/// ФИО сотрудника, но список пуст, подзаголовок «данные не загружены», крутится
/// спиннер, а в консоли три 401:
///   GET /api/alerts?limit=200, GET /api/patients?limit=200,
///   GET /api/events?access_token=   ← пустой токен в query
///
/// Здесь повторяется РОВНО клиентская последовательность: вход демо-кнопкой →
/// `/api/patients` → `/api/alerts` → `/api/kpi` → url живого канала. Транспорт
/// повторяет контракт сервера (`_tokenOf`): сначала Bearer-заголовок, затем
/// непустой `access_token` в query; иначе 401. Поэтому потерю токена тест
/// видит так же, как браузер — ответом 401, а не «тихим» запросом без заголовка.
library;

import 'dart:convert';

import 'package:dponcall_app/app.dart';
import 'package:dponcall_app/core/session.dart';
import 'package:dponcall_app/core/theme.dart';
import 'package:dponcall_app/state/stores.dart';
import 'package:dponcall_shared/dponcall_shared.dart' show fmtTime;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Один запрос, ушедший из клиента.
class _Call {
  _Call(this.method, this.url, this.authorization, this.status);

  final String method;
  final Uri url;
  final String? authorization;
  final int status;

  @override
  String toString() =>
      '$method ${url.path}?${url.query} → $status  auth=${authorization ?? '<нет>'}';
}

/// Заготовка ответа: то, что вернул бы реальный сервер.
class _FakeApi {
  _FakeApi({
    required this.role,
    required this.login,
    required this.name,
    required this.token,
    this.staffStatusCode,
  });

  final String role;
  final String login;
  final String name;
  final String token;

  /// Если задан — все данные для сотрудника отдаются этим кодом (имитация
  /// потерянной авторизации на стороне сервера).
  final int? staffStatusCode;

  final List<_Call> calls = <_Call>[];

  http.Client get client => MockClient(handle);

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    final authorized = _authorized(request);
    final body = _bodyFor(path, authorized);
    final status = _statusFor(path, authorized);
    calls.add(_Call(request.method, request.url, request.headers['authorization'], status));
    return http.Response(jsonEncode(body), status,
        headers: <String, String>{'content-type': 'application/json'});
  }

  /// Ровно как `Api._tokenOf` + `AuthService.userByToken` на сервере.
  bool _authorized(http.Request request) {
    final header = request.headers['authorization'];
    if (header != null && header.toLowerCase().startsWith('bearer ')) {
      return header.substring(7).trim() == token;
    }
    final query = request.url.queryParameters['access_token'];
    return query != null && query.isNotEmpty && query == token;
  }

  bool _isStaffDataPath(String path) =>
      path == '/api/alerts' || path == '/api/patients' || path == '/api/kpi';

  int _statusFor(String path, bool authorized) {
    if (path == '/api/meta' || path == '/api/auth/login') return 200;
    if (!authorized) return 401;
    if (_isStaffDataPath(path) && staffStatusCode != null) return staffStatusCode!;
    return 200;
  }

  Map<String, Object?> get _user => <String, Object?>{
        'id': 'u_$role',
        'login': login,
        'role': role,
        'name': name,
      };

  Map<String, Object?> _bodyFor(String path, bool authorized) {
    if (!authorized && !_isPublic(path)) {
      return <String, Object?>{'error': 'Нужна авторизация', 'status': 401};
    }
    if (staffStatusCode != null && _isStaffDataPath(path)) {
      return <String, Object?>{'error': 'Нужна авторизация', 'status': staffStatusCode};
    }
    return switch (path) {
      '/api/meta' => <String, Object?>{
          'org': 'Кардиологический диспансер',
          'sla_minutes': 60,
          'demo_accounts': <Object?>[
            <String, Object?>{'role': 'curator', 'login': 'curator1', 'name': 'Ирина Соколова'},
            <String, Object?>{'role': 'doctor', 'login': 'doctor1', 'name': 'Ольга Ветрова'},
          ],
        },
      '/api/auth/login' => <String, Object?>{'token': token, 'user': _user},
      '/api/auth/me' => <String, Object?>{'user': _user},
      '/api/alerts' => <String, Object?>{'alerts': <Object?>[_alert]},
      '/api/patients' => <String, Object?>{'patients': <Object?>[_patientRow]},
      '/api/kpi' => <String, Object?>{'patients_total': 1},
      _ => <String, Object?>{},
    };
  }

  static bool _isPublic(String path) => path == '/api/meta' || path == '/api/auth/login';

  /// Время записано относительно «сейчас», чтобы статус «просрочено/нет» не
  /// менялся в середине прогона (сигнал старше SLA рисует дополнительный чип).
  static Map<String, Object?> get _alert => <String, Object?>{
        'id': 'al_1',
        'patient_id': 'p_24',
        'patient_fio': 'Фёдоров Виталий Иванович',
        'patient_phone': '+7 900 000-00-24',
        'measurement_id': 'm_1',
        'zone': 'red',
        'headline': 'АД 190/110',
        'reading_type': 'bp',
        'created_at': fmtTime(DateTime.now().toUtc().subtract(const Duration(minutes: 5))),
        'status': 'new',
      };

  static Map<String, Object?> get _patientRow => <String, Object?>{
        'id': 'p_05',
        'fio': 'Голубева Людмила Александровна',
        'birth_date': '1970-12-02T00:00:00Z',
        'sex': 'F',
        'card_no': '0412-К',
        'icd10': 'I11.9',
        'diagnosis': 'Гипертоническая болезнь',
        'risk_group': 'III',
        'district': 'Ленинский',
        'phone': '+7 900 000-00-05',
        'entries_7d': 4,
        'days_with_entry_7d': 4,
        'open_alerts': 1,
        'red_alerts': 1,
        'avg_systolic_14d': 148.0,
        'entered_today': true,
        'dropped_out': false,
      };

  /// Последний ушедший заголовок для пути (или null, если запроса не было).
  String? authorizationOf(String path) {
    for (final c in calls.reversed) {
      if (c.url.path == path) return c.authorization;
    }
    return null;
  }

  List<_Call> callsTo(String path) => calls.where((c) => c.url.path == path).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Session> boot(WidgetTester tester, _FakeApi api) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final session = await Session.bootstrap(httpClient: api.client);
    await tester.pumpWidget(SessionScope(
      notifier: session,
      child: MaterialApp.router(routerConfig: buildRouter(session), theme: dpTheme()),
    ));
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('кабинет куратора после входа получает данные, а не 401',
      (WidgetTester tester) async {
    final api = _FakeApi(
      role: 'curator',
      login: 'curator1',
      name: 'Ирина Соколова',
      token: 'tok-cur',
    );
    final session = await boot(tester, api);

    await tester.tap(find.text('Ирина · curator'));
    await tester.pumpAndSettle();

    // 1. Три запроса из скриншота обязаны уйти с выпущенным Bearer-токеном.
    for (final path in <String>['/api/alerts', '/api/patients', '/api/kpi']) {
      expect(api.callsTo(path), isNotEmpty, reason: '$path не был отправлен');
      expect(api.authorizationOf(path), 'Bearer tok-cur',
          reason: '$path ушёл без актуального токена → сервер ответит 401');
    }

    // 2. Ни одного 401 во всей последовательности.
    expect(api.calls.where((_Call c) => c.status == 401), isEmpty,
        reason: 'последовательность куратора:\n${api.calls.join('\n')}');

    // 3. Данные действительно доехали до интерфейса: очередь сигналов не пуста,
    //    спиннера и «данные не загружены» на экране нет.
    expect(find.text('Кабинет куратора'), findsOneWidget);
    expect(find.text('Фёдоров Виталий Иванович'), findsWidgets);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // 4. Ссылки, где токен обязан быть в query (EventSource, PDF).
    expect(session.api.eventsUrl(), contains('access_token=tok-cur'),
        reason: 'в консоли был GET /api/events?access_token= — пустой токен');
    expect(session.api.cohortReportUrl(), contains('access_token=tok-cur'));
    expect(session.api.reportUrl('p_05'), contains('access_token=tok-cur'));
  });

  testWidgets('кабинет врача после входа получает список пациентов, а не 401',
      (WidgetTester tester) async {
    final api = _FakeApi(
      role: 'doctor',
      login: 'doctor1',
      name: 'Ольга Ветрова',
      token: 'tok-doc',
    );
    await boot(tester, api);

    await tester.tap(find.text('Ольга · doctor'));
    await tester.pumpAndSettle();

    expect(api.authorizationOf('/api/patients'), 'Bearer tok-doc',
        reason: 'список врача обязан уйти с токеном');
    expect(api.calls.where((_Call c) => c.status == 401), isEmpty,
        reason: 'последовательность врача:\n${api.calls.join('\n')}');

    expect(find.text('Кабинет врача'), findsOneWidget);
    expect(find.text('Голубева Людмила Александровна'), findsOneWidget);
    expect(find.text('данные не загружены'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('401 от сервера выбрасывает на вход, а не оставляет пустой кабинет',
      (WidgetTester tester) async {
    final api = _FakeApi(
      role: 'doctor',
      login: 'doctor1',
      name: 'Ольга Ветрова',
      token: 'tok-doc',
      staffStatusCode: 401,
    );
    final session = await boot(tester, api);

    await tester.tap(find.text('Ольга · doctor'));
    await tester.pumpAndSettle();

    expect(api.calls.where((_Call c) => c.status == 401), isNotEmpty);
    expect(session.signedIn, isFalse,
        reason: 'при 401 сессия обязана быть сброшена');
    expect(find.text('Войти'), findsOneWidget,
        reason: 'при 401 обязан произойти возврат на экран входа');
    expect(find.text('Кабинет врача'), findsNothing);
  });
}
