/// Глубокие ссылки при `PathUrlStrategy`: `/doctor/patient/p_05`, а не
/// `#/doctor/patient/p_05`.
///
/// Проверям правила, от которых зависит F5:
///  * своя глубокая ссылка сохраняется (попали туда же, а не на `/login`);
///  * чужой маршрут роли — домой;
///  * неавторизованный на глубокой ссылке — на вход.
library;

import 'dart:convert';

import 'package:dponcall_app/app.dart';
import 'package:dponcall_app/core/session.dart';
import 'package:dponcall_app/core/theme.dart';
import 'package:dponcall_app/state/stores.dart';
import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _user(String role, {String? patientId}) => <String, Object?>{
      'id': 'u_$role',
      'login': role,
      'role': role,
      'name': 'Тест',
      'patient_id': ?patientId,
    };

/// Сессия «как после F5»: токен в хранилище, роль пришла с `/api/auth/me`.
Future<Session> restore(WidgetTester tester, String role) async {
  SharedPreferences.setMockInitialValues(<String, Object>{'dp.token': 'tok-1'});
  final transport = MockClient((http.Request request) async {
    final body = switch (request.url.path) {
      '/api/meta' => <String, Object?>{'org': 'Тест', 'sla_minutes': 60},
      '/api/auth/me' => <String, Object?>{'user': _user(role, patientId: 'p_05')},
      _ => <String, Object?>{},
    };
    return http.Response(jsonEncode(body), 200,
        headers: <String, String>{'content-type': 'application/json'});
  });
  final session = await Session.bootstrap(httpClient: transport);
  expect(session.signedIn, isTrue, reason: 'токен из хранилища обязан восстановить вход');
  return session;
}

/// Роутер с заглушками вместо реальных экранов — проверяем именно правила
/// перенаправления на глубоком пути.
GoRouter routerFor(Session session, String initialLocation) => GoRouter(
      initialLocation: initialLocation,
      refreshListenable: session,
      redirect: (BuildContext context, GoRouterState state) => appRedirect(session, state),
      routes: <RouteBase>[
        GoRoute(path: '/doctor', redirect: (BuildContext c, GoRouterState s) => '/doctor/patients'),
        GoRoute(path: '/login', builder: (BuildContext c, GoRouterState s) => const Scaffold(body: Text('ВХОД'))),
        GoRoute(path: '/doctor/patient/:id', builder: (BuildContext c, GoRouterState s) => Scaffold(body: Text('КАРТОЧКА ${s.pathParameters['id']}'))),
        GoRoute(path: '/doctor/patients', builder: (BuildContext c, GoRouterState s) => const Scaffold(body: Text('СПИСОК ВРАЧА'))),
        GoRoute(path: '/curator/queue', builder: (BuildContext c, GoRouterState s) => const Scaffold(body: Text('ОЧЕРЕДЬ'))),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('своя глубокая ссылка выживает после перезагрузки страницы',
      (WidgetTester tester) async {
    final session = await restore(tester, 'doctor');
    await tester.pumpWidget(SessionScope(
      notifier: session,
      child: MaterialApp.router(
        routerConfig: routerFor(session, '/doctor/patient/p_05'),
        theme: dpTheme(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('КАРТОЧКА p_05'), findsOneWidget,
        reason: 'F5 на /doctor/patient/p_05 обязан оставить пользователя там же');
    expect(find.text('ВХОД'), findsNothing);
  });

  testWidgets('чужой маршрут роли уводит домой, а не показывает чужой кабинет',
      (WidgetTester tester) async {
    final session = await restore(tester, 'doctor');
    await tester.pumpWidget(SessionScope(
      notifier: session,
      child: MaterialApp.router(
        routerConfig: routerFor(session, '/curator/queue'),
        theme: dpTheme(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('ОЧЕРЕДЬ'), findsNothing);
    expect(find.text('СПИСОК ВРАЧА'), findsOneWidget,
        reason: 'чужой маршрут закрывается домой для роли');
  });

  testWidgets('без сессии глубокая ссылка ведёт на вход', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final transport = MockClient((http.Request request) async => http.Response(
          jsonEncode(<String, Object?>{'org': 'Тест', 'sla_minutes': 60}),
          200,
          headers: <String, String>{'content-type': 'application/json'},
        ));
    final session = await Session.bootstrap(httpClient: transport);
    expect(session.signedIn, isFalse);

    await tester.pumpWidget(SessionScope(
      notifier: session,
      child: MaterialApp.router(
        routerConfig: routerFor(session, '/doctor/patient/p_05'),
        theme: dpTheme(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('ВХОД'), findsOneWidget);
  });

  test('маршрут по умолчанию соответствует роли', () {
    expect(homePathFor(null), '/login');
    expect(homePathFor(Role.doctor), '/doctor');
    expect(homePathFor(Role.curator), '/curator');
    expect(homePathFor(Role.patient), '/patient');
  });
}
