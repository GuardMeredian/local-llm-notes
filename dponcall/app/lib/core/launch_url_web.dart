/// Веб: новая вкладка через `window.open`.
library;

import 'package:web/web.dart' as web;

Future<bool> openInBrowser(String url) async {
  final win = web.window.open(url, '_blank');
  return win != null;
}
