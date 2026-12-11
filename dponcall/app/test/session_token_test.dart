/// Регрессионный тест на вход: запросы СРАЗУ после `login()` обязаны нести
/// Bearer-токен.
///
/// Живая история: токен писался в поле `_token`, а `ApiClient` читал его из
/// замыкания на локальную переменную. Итог: `/api/alerts` и `/api/events`
/// отвечали 401 сразу после входа, панель куратора была пустой, а после
/// перезагрузки страницы всё работало — поэтому баг пережил анализатор и
/// прогон «с уже активной сессией».
library;

import 'dart:convert';

import 'package:dponcall_app/core/session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Транспорт, который помнит заголовок каждого запроса и отвечает заготовками.
class _RecordingClient {
  final Map<String, String?> sentAuthorization = <String, String?>{};

  late final http.Client client = MockClient((http.Request request) async {
    sentAuthorization[request.url.path] = request.headers['authorization'];
    return http.Response(jsonEncode(_bodyFor(request.url.path)), 200,
        headers: <String, String>{'content-type': 'application/json'});
  });

  static Map<String, Object?> _bodyFor(String path) => switch (path) {
        '/api/meta' => <String, Object?>{'org': 'Тестовый диспансер', 'sla_minutes': 60},
        '/api/auth/login' => <String, Object?>{
            'token': 'tok-abc',
            'user': <String, Object?>{
              'id': 'u1',
              'login': 'curator1',
              'role': 'curator',
              'name': 'Ирина Соколова',
            },
          },
        '/api/auth/me' => <String, Object?>{
            'user': <String, Object?>{
              'id': 'u1',
              'login': 'curator1',
              'role': 'curator',
              'name': 'Ирина Соколова',
            },
          },
        '/api/alerts' => <String, Object?>{'alerts': <Object?>[]},
        _ => <String, Object?>{},
      };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('после login() следующий запрос отправляет Bearer-токен', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final transport = _RecordingClient();
    final session = await Session.bootstrap(httpClient: transport.client);

    expect(session.ready, isTrue);
    expect(session.signedIn, isFalse, reason: 'без токена в хранилище входа быть не должно');
    expect(transport.sentAuthorization['/api/meta'], isNull,
        reason: 'до входа запрос идёт без авторизации');

    expect(await session.login('curator1', 'demo'), isNull);
    expect(session.user?.name, 'Ирина Соколова');

    await session.api.get('/api/alerts');

    expect(
      transport.sentAuthorization['/api/alerts'],
      'Bearer tok-abc',
      reason: 'токен из login() обязан доходить до ApiClient, иначе панель '
          'куратора сразу после входа получает 401',
    );
  });

  test('сохранённый токен подхватывается при перезагрузке страницы', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{'dp.token': 'tok-abc'});
    final transport = _RecordingClient();
    final session = await Session.bootstrap(httpClient: transport.client);

    expect(session.signedIn, isTrue);
    await session.api.get('/api/alerts');
    expect(transport.sentAuthorization['/api/alerts'], 'Bearer tok-abc');
  });

  test('logout стирает токен: последующие запросы идут без авторизации', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{'dp.token': 'tok-abc'});
    final transport = _RecordingClient();
    final session = await Session.bootstrap(httpClient: transport.client);

    await session.logout();
    expect(session.signedIn, isFalse);

    await session.api.get('/api/meta');
    expect(transport.sentAuthorization['/api/meta'], isNull);
  });
}
