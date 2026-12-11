/// Сессия: токен, роль, метаданные сервера.
///
/// Токен лежит в localStorage — этого достаточно для демо; в боевом контуре
/// здесь был бы httpOnly-cookie от МИС.
library;

import 'package:dponcall_shared/dponcall_shared.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';

class Session extends ChangeNotifier {
  Session._(this.prefs, this.api);

  static const String _kToken = 'dp.token';

  /// localStorage-хранилище: токен кэш-меток и офлайн-очередь пациента.
  final SharedPreferences prefs;
  final ApiClient api;

  AppUser? user;
  String? _token;
  bool ready = false;

  /// Данные для экрана входа и шапки.
  String org = 'Кардиологический диспансер';
  String disclaimer = '';
  int slaMinutes = 60;
  List<DemoAccountInfo> demoAccounts = const <DemoAccountInfo>[];

  /// Видимое состояние: сервер недоступен (демо работает офлайн).
  bool serverUnreachable = false;

  String? get token => _token;
  bool get signedIn => user != null;
  Role? get role => user?.role;

  static Future<Session> bootstrap({http.Client? httpClient}) async {
    final prefs = await SharedPreferences.getInstance();
    final api = ApiClient(client: httpClient);
    final session = Session._(prefs, api);
    // Провайдер обязан читать поле _token: если замкнуть его на локальную
    // переменную, то сразу после login() запросы уйдут без Authorization
    // и сервер ответит 401, хотя вход прошёл успешно.
    api.tokenProvider = () => session._token;
    session._token = prefs.getString(_kToken);

    await session._loadMeta();
    final restored = session._token;
    if (restored != null && restored.isNotEmpty) {
      try {
        final me = await api.me();
        session.user = AppUser.fromJson(asMap(me['user']));
      } on ApiFailure catch (e) {
        if (e.isUnauthorized) {
          await session._forgetToken();
        } else {
          session.serverUnreachable = true;
        }
      }
    }
    session.ready = true;
    return session;
  }

  Future<void> _loadMeta() async {
    try {
      final m = await api.meta();
      org = asString(m['org'], org);
      disclaimer = asString(m['disclaimer']);
      slaMinutes = asIntOr(m['sla_minutes'], 60);
      demoAccounts = asMapList(m['demo_accounts'])
          .map((Map<String, Object?> j) => DemoAccountInfo.fromJson(j))
          .toList(growable: false);
      serverUnreachable = false;
    } on ApiFailure {
      serverUnreachable = true;
      notifyListeners();
    }
  }

  Future<String?> login(String login, String password) async {
    try {
      final result = await api.login(login.trim(), password);
      _token = result.token;
      user = result.user;
      serverUnreachable = false;
      await prefs.setString(_kToken, result.token);
      notifyListeners();
      return null;
    } on ApiFailure catch (e) {
      if (e.status == 0) serverUnreachable = true;
      notifyListeners();
      return e.message;
    }
  }

  Future<void> logout() async {
    await api.logout();
    await _forgetToken();
    user = null;
    notifyListeners();
  }

  Future<void> _forgetToken() async {
    _token = null;
    await prefs.remove(_kToken);
  }

  /// Реакция на 401 из любого стора: сбрасываем сессию на вход.
  void handleAuthFailure() {
    user = null;
    _token = null;
    prefs.remove(_kToken);
    notifyListeners();
  }
}
