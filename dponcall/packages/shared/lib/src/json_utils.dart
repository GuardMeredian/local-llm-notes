/// Утилиты разбора JSON и генерации идентификаторов.
///
/// Сервер и клиент обмениваются устойчивыми DTO: отсутствие поля или строковое
/// число вместо числового не должно ронять приложение.
library;

import 'dart:math' as math;

double? asDouble(Object? v) => switch (v) {
      null => null,
      num n => n.toDouble(),
      String s => double.tryParse(s.replaceAll(',', '.')),
      _ => null,
    };

double asDoubleOr(Object? v, double fallback) => asDouble(v) ?? fallback;

int? asInt(Object? v) => switch (v) {
      null => null,
      num n => n.toInt(),
      String s => int.tryParse(s),
      _ => null,
    };

int asIntOr(Object? v, int fallback) => asInt(v) ?? fallback;

String asString(Object? v, [String fallback = '']) => v is String ? v : fallback;

String? asStringOrNull(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}

bool asBool(Object? v, [bool fallback = false]) => v is bool ? v : fallback;

/// ISO-8601 в UTC — единый формат времени в БД и в API.
String fmtTime(DateTime dt) => dt.toUtc().toIso8601String();

DateTime? parseTime(Object? v) {
  final s = asStringOrNull(v);
  if (s == null) return null;
  return DateTime.tryParse(s)?.toUtc();
}

Map<String, Object?> asMap(Object? v) =>
    v is Map ? v.map((k, val) => MapEntry('$k', val)) : <String, Object?>{};

List<Map<String, Object?>> asMapList(Object? v) =>
    v is List ? v.map(asMap).toList(growable: false) : const [];

List<String> asStringList(Object? v) => v is List
    ? v.map((e) => '$e').where((e) => e.isNotEmpty).toList(growable: false)
    : <String>[];

/// Компактный идентификатор без внешних зависимостей: время + случайный хвост.
String newId([String prefix = '']) {
  final t = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final r = _idRng.intRange(0, 0x7fffffff).toRadixString(36).padLeft(6, '0');
  return prefix.isEmpty ? '$t$r' : '${prefix}_$t$r';
}

final Rng _idRng = Rng(DateTime.now().millisecondsSinceEpoch);

/// Детерминированный ГПСЧ (xorshift32), чтобы демо-данные повторялись от сида.
///
/// Арифметика сознательно 32-битная: 64-битные литералы dart2js не может
/// представить точно в JavaScript, и `flutter build web` на них падает.
class Rng {
  Rng(int seed) : _state = _nonZero(seed & _mask);

  static const int _mask = 0x7FFFFFFF;

  /// xorshift с обнулённым состоянием больше не «крутится».
  static int _nonZero(int v) => v == 0 ? 0x1234ABCD : v;

  int _state;

  double nextDouble() {
    var x = _state;
    x ^= (x << 13) & _mask;
    x ^= x >> 17;
    x ^= (x << 5) & _mask;
    _state = x & _mask;
    return _state / _mask;
  }

  double range(double min, double max) => min + (max - min) * nextDouble();

  /// Целое в диапазоне [minIncl, maxIncl] включительно.
  int intRange(int minIncl, int maxIncl) {
    if (maxIncl <= minIncl) return minIncl;
    final span = maxIncl - minIncl + 1;
    return minIncl + (nextDouble() * span).floor().clamp(0, span - 1);
  }

  T pick<T>(List<T> items) => items[intRange(0, items.length - 1)];

  bool chance(double p) => nextDouble() < p;

  /// Гауссова добавка (метод Бокса–Мюллера) — для правдоподобного разброса тонов.
  double gaussian(double mean, double sd) {
    final u1 = (1.0 - nextDouble()).clamp(1e-9, 1.0);
    final u2 = nextDouble();
    final z = math.sqrt(-2.0 * math.log(u1)) * math.cos(2 * math.pi * u2);
    return mean + sd * z;
  }
}
