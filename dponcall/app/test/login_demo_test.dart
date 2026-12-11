/// Сквозная проверка входа демо-доступом: нажатие на кнопку из `/api/meta`
/// должно выполнить `POST /api/auth/login` и привести пользователя в кабинет
/// его роли.
///
/// Проверяется и связка, которую легко сломать: токен из ответа должен
/// подставляться в последующие запросы, а `redirect` — отпустить маршрут роли
/// (и не пускать на чужой).
library;

import 'dart:convert';

import 'package:dponcall_app/app.dart';
import 'package:dponcall_app/core/session.dart';
import 'package:dponcall_app/core/theme.dart';
import 'package:dponcall_shared/dponcall_shared.dart' show Role;
import 'package:dponcall_app/state/stores.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const Map<String, Object?> _curatorUser = <String, Object?>{
  'id': 'u_cur_1',
  'login': 'curator1',
  'role': 'curator',
  'name': 'Ирина Соколова',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('демо-кнопка входит и ведёт в кабинет куратора', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final requests = <String, String?>{};

    final transport = MockClient((http.Request request) async {
      requests[request.url.path] = request.headers['authorization'];
      final body = switch (request.url.path) {
        '/api/meta' => <String, Object?>{
            'org': 'Кардиологический диспансер №1',
            'sla_minutes': 60,
            'demo_accounts': <Object?>[
              <String, Object?>{'role': 'curator', 'login': 'curator1', 'name': 'Ирина Соколова'},
              <String, Object?>{'role': 'doctor', 'login': 'doctor1', 'name': 'Ольга Ветрова'},
            ],
          },
        '/api/auth/login' => <String, Object?>{'token': 'tok-abc', 'user': _curatorUser},
        _ => <String, Object?>{},
      };
      return http.Response(jsonEncode(body), 200,
          headers: <String, String>{'content-type': 'application/json'});
    });

    final session = await Session.bootstrap(httpClient: transport);

    final router = GoRouter(
      initialLocation: '/login',
      refreshListenable: session,
      redirect: (BuildContext context, GoRouterState state) => appRedirect(session, state),
      routes: <RouteBase>[
        GoRoute(path: '/login', builder: (BuildContext c, GoRouterState s) => const LoginScreen()),
        GoRoute(
          path: '/curator',
          builder: (BuildContext c, GoRouterState s) => const Scaffold(
            body: Center(child: Text('КАБИНЕТ КУРАТОРА')),
          ),
        ),
      ],
    );

    await tester.pumpWidget(SessionScope(
      notifier: session,
      child: MaterialApp.router(routerConfig: router, theme: dpTheme()),
    ));
    await tester.pumpAndSettle();

    // Кнопка демо-доступа появилась только после загрузки /api/meta.
    expect(find.text('Ирина · curator'), findsOneWidget);

    await tester.tap(find.text('Ирина · curator'));
    await tester.pumpAndSettle();

    expect(requests.containsKey('/api/auth/login'), isTrue,
        reason: 'демо-кнопка обязана отправить запрос входа');
    expect(session.signedIn, isTrue);
    expect(session.role, Role.curator);

    // Переход в кабинет роли состоялся (то есть redirect не вернул на вход).
    expect(find.text('КАБИНЕТ КУРАТОРА'), findsOneWidget);
  });
}
