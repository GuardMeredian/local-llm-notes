import 'package:flutter_web_plugins/url_strategy.dart';

import 'app.dart';

void main() async {
  // Нормальные пути вместо `#/curator/queue`: сервер отдаёт SPA-fallback на
  // любой неизвестный путь, поэтому глубокие ссылки и F5 работают. Вызов
  // обязан быть до `runApp`. Вне веба это no-op, так что `flutter test` не
  // мешает.
  usePathUrlStrategy();
  await runDponcall();
}
