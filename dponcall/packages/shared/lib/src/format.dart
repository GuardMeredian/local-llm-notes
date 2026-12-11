/// Форматирование по-русски: даты, время, склонения слов, «5 минут назад».
library;

const List<String> monthNamesGenitive = [
  'января',
  'февраля',
  'марта',
  'апреля',
  'мая',
  'июня',
  'июля',
  'августа',
  'сентября',
  'октября',
  'ноября',
  'декабря',
];

const List<String> weekdayShort = ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'вс'];

/// «10 декабря», «10 дек» — дата без времени.
String fmtDate(DateTime dt, {bool short = false}) {
  final m = short ? '${monthNamesGenitive[dt.month - 1].substring(0, 3)}.' : monthNamesGenitive[dt.month - 1];
  return '${dt.day} $m';
}

/// «10.12.2026».
String fmtDateNum(DateTime dt) {
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$d.$m.${dt.year}';
}

/// «14:32».
String fmtClock(DateTime dt) {
  final h = dt.hour.toString().padLeft(2, '0');
  final mi = dt.minute.toString().padLeft(2, '0');
  return '$h:$mi';
}

/// «10 дек, 14:32», а в таблицах — «10.12, 14:32».
String fmtDateTime(DateTime dt, {bool short = true}) => short
    ? '${dt.day.toString().padLeft(2, "0")}.${dt.month.toString().padLeft(2, "0")}, ${fmtClock(dt)}'
    : '${fmtDate(dt)}, ${fmtClock(dt)}';

/// Склонение: plural(1, 'запись', 'записи', 'записей') → «запись».
String plural(int n, String one, String few, String many) {
  final mod100 = n % 100;
  final mod10 = n % 10;
  if (mod100 >= 11 && mod100 <= 14) return many;
  if (mod10 == 1) return one;
  if (mod10 >= 2 && mod10 <= 4) return few;
  return many;
}

String countPlural(int n, String one, String few, String many) => '$n ${plural(n, one, few, many)}';

/// «только что», «5 мин назад», «3 ч назад», «2 дня назад».
String relTime(DateTime moment, DateTime now) {
  final d = now.difference(moment);
  if (d.isNegative) return 'чуть позже';
  final mins = d.inMinutes;
  if (mins < 1) return 'только что';
  if (mins < 60) return '${countPlural(mins, "минуту", "минуты", "минут")} назад';
  final hours = d.inHours;
  if (hours < 24) return '${countPlural(hours, "час", "часа", "часов")} назад';
  final days = d.inDays;
  if (days < 30) return '${countPlural(days, "день", "дня", "дней")} назад';
  return fmtDate(moment, short: true);
}

/// Длительность для таймера ожидания звонка: «12 мин», «1 ч 05».
String fmtDuration(Duration d) {
  if (d.inMinutes < 1) return '< 1 мин';
  if (d.inHours < 1) return '${d.inMinutes} мин';
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  return '${d.inHours} ч $m';
}

/// Телефон в привычном виде: +7 (927) 123-45-67.
String fmtPhone(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 11) {
    final d = digits.startsWith('8') ? '7$digits' : digits;
    return '+${d.substring(0, 1)} (${d.substring(1, 4)}) ${d.substring(4, 7)}-${d.substring(7, 9)}-${d.substring(9, 11)}';
  }
  return raw;
}

/// Процент без лишних знаков: 0.83 → «83%».
String fmtPct(double fraction, {int decimals = 0}) =>
    '${(fraction * 100).toStringAsFixed(decimals).replaceFirst('.', ',')}%';

/// Правый край для чисел с запятой: 12.5 → «12,5».
String fmtNum(double v, {int decimals = 1}) {
  final s = v.toStringAsFixed(decimals);
  return s.replaceFirst('.', ',');
}

/// Год и возраст в одном поле таблиц.
String fmtAge(int years) => countPlural(years, "год", "года", "лет");
