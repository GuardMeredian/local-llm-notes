/// Открытие ссылки в браузере: PDF-отчёт открывается в новой вкладке.
library;

import 'launch_url_stub.dart'
    if (dart.library.js_interop) 'launch_url_web.dart' as impl;

/// Открывает ссылку; возвращает false, если открыть не получилось.
Future<bool> launchInNewTab(String url) async {
  try {
    return await impl.openInBrowser(url);
  } catch (_) {
    return false;
  }
}
