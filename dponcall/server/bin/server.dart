/// Точка входа сервера «Диспансер на связи».
///
///   dart run bin/server.dart --port 8090 --seed
///
/// Сервер отдаёт и API, и собранный Flutter-клиент (`--static ../app/build/web`),
/// поэтому демо поднимается одним процессом.
library;

import 'dart:io';

import 'package:dponcall_server/dponcall_server.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

Future<void> main(List<String> argv) async {
  final opts = _Options.parse(argv);

  if (opts.reset && opts.dbPath != ':memory:') {
    final f = File(opts.dbPath!);
    if (f.existsSync()) {
      f.deleteSync();
      for (final suffix in ['-wal', '-shm']) {
        final extra = File('${f.path}$suffix');
        if (extra.existsSync()) extra.deleteSync();
      }
      stdout.writeln('Удалил старую базу ${f.path}');
    }
  }

  final database = opts.dbPath == ':memory:' ? AppDatabase.memory() : AppDatabase(sqlite3.open(opts.dbPath!));
  final repository = Repository(database);
  final hub = EventHub();
  final auth = AuthService(repository);
  final kpiService = KpiService(repository);
  final reports = ReportBuilder(
    repository: repository,
    kpiService: kpiService,
    orgName: opts.org,
    fontDir: opts.fontDir,
  );

  final isEmpty = database.isEmpty;
  if (opts.seed && isEmpty) {
    stdout.writeln('Генерирую демо-данные (сид ${opts.seedValue})…');
    final result = Seeder(repository, seed: opts.seedValue, days: opts.historyDays).run();
    stdout.writeln(
      '  пациентов: ${result.patients}, записей: ${result.measurements}, сигналов: ${result.alerts}',
    );
    stdout.writeln('  пароль для всех демо-доступов: ${Seeder.defaultPassword}');
    stdout.writeln('  доступы:');
    for (final a in result.accounts.take(6)) {
      stdout.writeln('    ${a.role.label.padRight(9)} ${a.login.padRight(18)} ${a.name}');
    }
    if (result.accounts.length > 6) {
      stdout.writeln('    … ещё ${result.accounts.length - 6} пациентских аккаунтов');
    }
  } else if (isEmpty) {
    stdout.writeln('ВНИМАНИЕ: база пустая, сид не запрошен (--seed).');
  }

  final api = Api(
    repository: repository,
    auth: auth,
    hub: hub,
    kpiService: kpiService,
    reports: reports,
    staticDir: opts.staticDir,
    orgName: opts.org,
  );

  final pipeline = const Pipeline()
      .addMiddleware(logRequests(logger: (Object? record, bool isError) {
        if (isError) stderr.writeln('$record');
      }))
      .addMiddleware(errorAndCorsMiddleware())
      .addHandler(api.handler);

  final server = await shelf_io.serve(pipeline, InternetAddress.anyIPv4, opts.port);
  server.autoCompress = true;

  final staticDir = opts.staticDir;
  stdout.writeln('');
  stdout.writeln('Диспансер на связи — сервер запущен');
  stdout.writeln('  HTTP:      http://localhost:${server.port}');
  stdout.writeln('  API:       http://localhost:${server.port}/api/health');
  stdout.writeln('  База:      ${opts.dbPath}');
  stdout.writeln('  Клиент:    ${staticDir ?? 'не раздаётся (укажите --static ../app/build/web)'}');
  stdout.writeln('  Остановка: Ctrl+C');
  stdout.writeln('');

  ProcessSignal.sigint.watch().listen((_) async {
    stdout.writeln('Останавливаюсь…');
    await hub.close();
    await server.close(force: true);
    database.db.dispose();
    exit(0);
  });
}

class _Options {
  _Options({
    required this.port,
    required this.dbPath,
    required this.seed,
    required this.seedValue,
    required this.historyDays,
    required this.staticDir,
    required this.org,
    required this.fontDir,
    required this.reset,
  });

  final int port;
  final String? dbPath;
  final bool seed;
  final int seedValue;
  final int historyDays;
  final String? staticDir;
  final String org;
  final String? fontDir;
  final bool reset;

  static _Options parse(List<String> argv) {
    String? value(String name, [String? fallback]) {
      for (var i = 0; i < argv.length; i++) {
        if (argv[i] == '--$name' && i + 1 < argv.length) return argv[i + 1];
        if (argv[i].startsWith('--$name=')) return argv[i].substring(name.length + 3);
      }
      return fallback;
    }

    bool flag(String name) => argv.contains('--$name');

    final db = value('db') ?? 'data/dponcall.sqlite';
    if (db != ':memory:') {
      Directory(db).parent.createSync(recursive: true);
    }
    return _Options(
      port: int.tryParse(value('port', '8090')!) ?? 8090,
      dbPath: db,
      seed: !flag('no-seed'),
      seedValue: int.tryParse(value('seed-value', '20261210')!) ?? 20261210,
      historyDays: int.tryParse(value('history-days', '60')!) ?? 60,
      staticDir: value('static', 'app/build/web'),
      org: value('org', 'Кардиологический диспансер')!,
      fontDir: value('font-dir'),
      reset: flag('reset'),
    );
  }
}
