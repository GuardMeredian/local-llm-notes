/// Схема и открытие SQLite.
///
/// Для MVP выбрана SQLite: один файл, нулевая настройка, транзакции.
/// `PRAGMA user_version` используется как простой механизм миграций.
library;

import 'package:sqlite3/sqlite3.dart';

/// Обёртка над соединением с БД.
class AppDatabase {
  AppDatabase(this.db) {
    db.execute('PRAGMA foreign_keys = ON');
    db.execute('PRAGMA journal_mode = WAL');
    migrate();
  }

  /// БД в памяти — для тестов.
  factory AppDatabase.memory() => AppDatabase(sqlite3.openInMemory());

  final Database db;

  static const int schemaVersion = 1;

  void migrate() {
    final version = db.select('PRAGMA user_version').first.values.first as int? ?? 0;
    if (version >= schemaVersion) return;
    db.execute(_ddl);
    db.execute('PRAGMA user_version = $schemaVersion');
  }

  bool get isEmpty {
    final row = db.select('SELECT COUNT(*) AS c FROM users');
    return (row.first['c'] as int) == 0;
  }

  static const String _ddl = '''
CREATE TABLE IF NOT EXISTS users (
  id            TEXT PRIMARY KEY,
  login         TEXT NOT NULL UNIQUE,
  role          TEXT NOT NULL,
  name          TEXT NOT NULL,
  phone         TEXT,
  district      TEXT,
  patient_id    TEXT REFERENCES patients(id) ON DELETE SET NULL,
  pass_salt     TEXT NOT NULL,
  pass_hash     TEXT NOT NULL,
  created_at    TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS patients (
  id                TEXT PRIMARY KEY,
  fio               TEXT NOT NULL,
  birth_date        TEXT NOT NULL,
  sex               TEXT NOT NULL,
  card_no           TEXT NOT NULL,
  icd10             TEXT NOT NULL,
  diagnosis         TEXT NOT NULL,
  risk_group        INTEGER NOT NULL DEFAULT 2,
  district          TEXT NOT NULL,
  phone             TEXT NOT NULL,
  curator_id        TEXT REFERENCES users(id) ON DELETE SET NULL,
  doctor_id         TEXT REFERENCES users(id) ON DELETE SET NULL,
  next_visit_at     TEXT,
  on_account_since  TEXT,
  preset            TEXT NOT NULL DEFAULT 'hypertension',
  plan_json         TEXT,
  plan_updated_at   TEXT,
  plan_updated_by   TEXT,
  plan_comment      TEXT,
  smp_calls_30d     INTEGER NOT NULL DEFAULT 0,
  smp_calls_prev_30d INTEGER NOT NULL DEFAULT 0,
  note              TEXT
);

CREATE TABLE IF NOT EXISTS measurements (
  id             TEXT PRIMARY KEY,
  patient_id     TEXT NOT NULL REFERENCES patients(id) ON DELETE CASCADE,
  client_id      TEXT NOT NULL UNIQUE,
  type           TEXT NOT NULL,
  systolic       REAL,
  diastolic      REAL,
  pulse          REAL,
  glucose        REAL,
  context_id     TEXT,
  note           TEXT,
  zone           TEXT NOT NULL,
  exceedances    TEXT,
  source         TEXT NOT NULL DEFAULT 'manual',
  taken_at       TEXT NOT NULL,
  created_at     TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_meas_patient_time ON measurements(patient_id, taken_at);
CREATE INDEX IF NOT EXISTS idx_meas_time ON measurements(taken_at);

CREATE TABLE IF NOT EXISTS alerts (
  id             TEXT PRIMARY KEY,
  patient_id     TEXT NOT NULL REFERENCES patients(id) ON DELETE CASCADE,
  measurement_id TEXT NOT NULL REFERENCES measurements(id) ON DELETE CASCADE,
  zone           TEXT NOT NULL,
  headline       TEXT NOT NULL,
  reading_type   TEXT NOT NULL,
  exceedances    TEXT,
  context_id     TEXT,
  status         TEXT NOT NULL DEFAULT 'new_alert',
  assigned_to    TEXT,
  assigned_name  TEXT,
  was_offline    INTEGER NOT NULL DEFAULT 0,
  created_at     TEXT NOT NULL,
  last_event_at  TEXT,
  resolved_at    TEXT,
  outcome        TEXT
);
CREATE INDEX IF NOT EXISTS idx_alert_status_time ON alerts(status, created_at);
CREATE INDEX IF NOT EXISTS idx_alert_patient ON alerts(patient_id, created_at);

CREATE TABLE IF NOT EXISTS alert_events (
  id         TEXT PRIMARY KEY,
  alert_id   TEXT NOT NULL REFERENCES alerts(id) ON DELETE CASCADE,
  kind       TEXT NOT NULL,
  actor_id   TEXT,
  actor_name TEXT,
  note       TEXT,
  created_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_alert_events ON alert_events(alert_id, created_at);

CREATE TABLE IF NOT EXISTS sessions (
  token      TEXT PRIMARY KEY,
  user_id    TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS meta (
  key   TEXT PRIMARY KEY,
  value TEXT
);
''';
}
