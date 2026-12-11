/// Контракт авторизации и кэширования HTTP API.
///
/// Тесты закрывают четыре вещи, из-за которых 401 после входа выглядело как
/// «сервер не пускает», хотя сервер был ни при чём:
///
///  1. Разбор токена: Bearer-заголовок важнее query, а ПУСТАЯ строка
///     `?access_token=` не считается предоставленным токеном и не должна
///     перекрывать заголовок (браузер куратора шлёт именно так).
///  2. Последовательность клиента для doctor/curator (`/api/patients`,
///     `/api/alerts`, `/api/kpi`) обязана отдавать 200 — то есть корень 401 не
///     в резолве сессии, не в скоупе куратора и не в ролях.
///  3. «Нет прав» — это 403, а не 401: иначе клиент считает, что сессии нет,
///     и интерфейс не обязан выбрасывать на вход.
///  4. Preflight OPTIONS не требует токена, а ответы API и ошибки не
///     кэшируются: закешированный 401 на неизменном URL
///     (`/api/patients?limit=200`) переживал бы починку клиента.
library;

import 'dart:convert';
import 'dart:io';

import 'package:dponcall_server/dponcall_server.dart';
import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// Сборка «как в бою»: та же связка сервисов и тот же конвейер, что в
/// `bin/server.dart`, только база в памяти и статика во временной папке.
class _Stack {
  _Stack({required this.staticDir}) {
    database = AppDatabase.memory();
    repository = Repository(database);
    auth = AuthService(repository);
    hub = EventHub();
    kpiService = KpiService(repository);
    reports = ReportBuilder(
      repository: repository,
      kpiService: kpiService,
      orgName: 'Тестовый диспансер',
      fontDir: null,
    );
    api = Api(
      repository: repository,
      auth: auth,
      hub: hub,
      kpiService: kpiService,
      reports: reports,
      staticDir: staticDir,
    );
  }

  final String staticDir;

  late final AppDatabase database;
  late final Repository repository;
  late final AuthService auth;
  late final EventHub hub;
  late final KpiService kpiService;
  late final ReportBuilder reports;
  late final Api api;

  Handler get handler =>
      const Pipeline().addMiddleware(errorAndCorsMiddleware()).addHandler(api.handler);

  /// Токен демо-доступа, как его получает клиент: POST /api/auth/login.
  String tokenFor(String login) => auth.login(login, Seeder.defaultPassword).token;

  Future<Response> get(String pathWithQuery, {String? token, Map<String, String>? headers}) async {
    return await handler(Request(
      'GET',
      Uri.parse('http://localhost$pathWithQuery'),
      headers: <String, String>{
        if (token != null) 'authorization': 'Bearer $token',
        ...?headers,
      },
    ));
  }

  void dispose() {
    hub.close();
    database.db.dispose();
  }
}

Future<Map<String, Object?>> _json(Response response) async =>
    Map<String, Object?>.from(jsonDecode(await response.readAsString()) as Map);

void main() {
  late Directory staticDir;
  late _Stack stack;

  setUp(() {
    staticDir = Directory.systemTemp.createTempSync('dponcall-static-');
    File('${staticDir.path}/index.html').writeAsStringSync(
      '<!DOCTYPE html><html><head><base href="/"></head>'
      '<body><script src="flutter_bootstrap.js" async></script></body></html>',
    );
    Directory('${staticDir.path}/canvaskit').createSync(recursive: true);
    File('${staticDir.path}/canvaskit/canvaskit.wasm').writeAsBytesSync(<int>[1, 2, 3]);
    Directory('${staticDir.path}/assets/fonts').createSync(recursive: true);
    File('${staticDir.path}/assets/fonts/Roboto.ttf').writeAsBytesSync(<int>[4, 5, 6]);
    File('${staticDir.path}/main.dart.js').writeAsStringSync('void main(){}');
    File('${staticDir.path}/manifest.json').writeAsStringSync('{"name":"x"}');

    stack = _Stack(staticDir: staticDir.path);
    Seeder(stack.repository, seed: 20261211, days: 7).run();
  });

  tearDown(() {
    stack.dispose();
    staticDir.deleteSync(recursive: true);
  });

  group('H1 — разбор токена: заголовок важнее query', () {
    test('пустой access_token в query НЕ перекрывает Bearer-заголовок', () async {
      final token = stack.tokenFor('doctor1');
      // Именно так приходит браузер: заголовок есть, и в URL пустой параметр.
      final response = await stack.get(
        '/api/patients?limit=200&access_token=',
        token: token,
      );
      expect(response.statusCode, 200,
          reason: 'пустая строка не считается токеном: должен победить заголовок');
    });

    test('токен только в query работает там, где нет заголовков (PDF)', () async {
      final token = stack.tokenFor('curator1');
      final patientId = stack.repository.patientRows(curatorId: 'u_cur_1', limit: 1).first.patient.id;
      final response = await stack.get(
        '/api/patients/$patientId/report.pdf?days=30&access_token=$token',
      );
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], contains('application/pdf'));
    });

    test('пустой query без заголовка — это 401, а не «анонимный доступ»', () async {
      final response = await stack.get('/api/patients?access_token=');
      expect(response.statusCode, 401);
    });
  });

  group('H2 — резолв сессии и роли: клиентская последовательность отдаёт 200', () {
    for (final entry in <String, String>{
      'doctor': 'doctor1',
      'curator': 'curator1',
    }.entries) {
      test('${entry.key}: patients → alerts → kpi без единого 401', () async {
        final token = stack.tokenFor(entry.value);

        final patients = await stack.get('/api/patients?limit=200', token: token);
        expect(patients.statusCode, 200);
        expect((await _json(patients))['patients'], isNotEmpty,
            reason: 'кабинет ${entry.key} обязан получить непустой список');

        final alerts = await stack.get('/api/alerts?limit=200', token: token);
        expect(alerts.statusCode, 200);

        final kpi = await stack.get('/api/kpi?days=30', token: token);
        expect(kpi.statusCode, 200);
      });
    }

    test('роль и id пользователя не теряются при резолве по токену', () {
      final issued = stack.auth.login('doctor1', Seeder.defaultPassword);
      final resolved = stack.auth.userByToken(issued.token);
      expect(resolved, isNotNull);
      expect(resolved!.role, Role.doctor);
      expect(resolved.id, issued.user.id);
    });

    test('чужая роль получает 403, а не 401 (иначе UI «теряет» сессию)', () async {
      final patientToken = stack.tokenFor(stack.repository.usersByRole(Role.patient).first['login']! as String);
      final response = await stack.get('/api/patients?limit=200', token: patientToken);
      expect(response.statusCode, 403,
          reason: 'нет прав ≠ нет сессии: 401 здесь означал бы «выкинь на вход»');
      expect(response.headers['cache-control'], 'no-store');
    });

    test('куратор видит только своих пациентов, но ответ всё равно 200', () async {
      final token = stack.tokenFor('curator1');
      final scoped = await stack.get('/api/patients?limit=200', token: token);
      final rows = (await _json(scoped))['patients'] as List<Object?>;
      expect(rows, isNotEmpty);
      final ids = rows
          .cast<Map<String, Object?>>()
          .map((Map<String, Object?> r) => stack.repository.patientById(r['id']! as String))
          .toList();
      expect(ids.every((Patient? p) => p!.curatorId == 'u_cur_1'), isTrue);
    });

    test('без токена — 401, токен из другой сессии тоже 401', () async {
      expect((await stack.get('/api/patients')).statusCode, 401);
      expect((await stack.get('/api/patients', token: 'не-токен')).statusCode, 401);
    });
  });

  group('H3 — CORS preflight не требует авторизации', () {
    test('OPTIONS /api/patients без токена → 204 с CORS-заголовками', () async {
      final response = await stack.handler(Request(
        'OPTIONS',
        Uri.parse('http://localhost/api/patients'),
        headers: <String, String>{
          'origin': 'http://localhost:8123',
          'access-control-request-method': 'GET',
          'access-control-request-headers': 'authorization',
        },
      ));
      expect(response.statusCode, 204,
          reason: 'preflight без токена не должен выглядеть как 401 браузера');
      expect(response.headers['access-control-allow-headers'], contains('authorization'));
      expect(response.headers['cache-control'], 'no-store');
    });
  });

  group('Кэш: вкладка обязана получать свежий бандл и не хранить 401', () {
    test('точка входа и бандл — обязательная ревалидация (no-cache)', () async {
      for (final path in <String>[
        '/',
        '/index.html',
        '/main.dart.js',
        '/flutter_bootstrap.js',
        '/manifest.json',
      ]) {
        final response = await stack.get(path);
        expect(response.statusCode, 200, reason: path);
        expect(response.headers['cache-control'], 'no-cache',
            reason: '$path без revalidation вкладка исполняет старый бандл');
      }
    });

    test('ссылка на бандл по условному запросу отдаёт дешёвый 304', () async {
      final first = await stack.get('/main.dart.js');
      final etag = first.headers['etag'];
      expect(etag, isNotNull);
      final again = await stack.get('/main.dart.js', headers: {'if-none-match': etag!});
      expect(again.statusCode, 304);
      expect(again.headers['cache-control'], 'no-cache');
    });

    test('canvaskit и шрифты кэшируются надолго', () async {
      final wasm = await stack.get('/canvaskit/canvaskit.wasm');
      expect(wasm.statusCode, 200);
      expect(wasm.headers['cache-control'], contains('max-age=31536000'));

      final font = await stack.get('/assets/fonts/Roboto.ttf');
      expect(font.statusCode, 200);
      expect(font.headers['cache-control'], contains('max-age=31536000'));
    });

    test('ответы API и ошибки не кэшируются', () async {
      final ok = await stack.get('/api/patients?limit=200', token: stack.tokenFor('doctor1'));
      expect(ok.headers['cache-control'], 'no-store');

      final unauthorized = await stack.get('/api/patients?limit=200');
      expect(unauthorized.statusCode, 401);
      expect(unauthorized.headers['cache-control'], 'no-store',
          reason: 'закешированный 401 повторялся бы в консоли после починки токена');
    });

    test('глубокая ссылка SPA отдаёт index.html с no-cache (F5 работает)', () async {
      final response = await stack.get('/doctor/patient/p_05');
      expect(response.statusCode, 200);
      expect(response.headers['content-type'], contains('text/html'));
      expect(response.headers['cache-control'], 'no-cache');
      expect(await response.readAsString(), contains('flutter_bootstrap.js'));
    });

    test('политика кэширования вынесена в чистую функцию', () {
      expect(Api.cachePolicyFor('/api/events'), 'no-store');
      expect(Api.cachePolicyFor('/'), 'no-cache');
      expect(Api.cachePolicyFor('/main.dart.js'), 'no-cache');
      expect(Api.cachePolicyFor('/curator/queue'), 'no-cache');
      expect(Api.cachePolicyFor('/canvaskit/canvaskit.wasm'), contains('immutable'));
      expect(Api.cachePolicyFor('/icons/Icon-192.png'), contains('max-age=86400'));
    });
  });
}
