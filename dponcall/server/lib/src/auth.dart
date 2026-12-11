/// Аутентификация и сессии.
///
/// Для MVP: соль + SHA-256 и токены в таблице `sessions`. В реальной системе
/// здесь должна быть интеграция с МИС/ЕМИАС и полноценный IdP — это место
/// замены отмечено комментарием.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dponcall_shared/dponcall_shared.dart';

import 'repository.dart';

class AuthError implements Exception {
  AuthError(this.message);
  final String message;
}

class AuthService {
  AuthService(this.repository, {Random? random}) : _random = random ?? Random.secure();

  final Repository repository;
  final Random _random;

  static const int _tokenBytes = 24;

  String _hex(int bytes) {
    final buf = List<int>.generate(bytes, (_) => _random.nextInt(256));
    final sb = StringBuffer();
    for (final b in buf) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  String newSalt() => _hex(16);

  /// Пароли храним только хэшем. Демо-проект, но учётные данные в открытом
  /// виде не пишутся никуда.
  String hashPassword(String password, String salt) =>
      sha256.convert(utf8.encode('$salt:$password')).toString();

  /// Проверка логина; возвращает пользователя и новый токен сессии.
  ({AppUser user, String token}) login(String login, String password) {
    final row = repository.userByLogin(login.trim().toLowerCase());
    if (row == null) throw AuthError('Логин не найден');
    final salt = row['pass_salt']! as String;
    final expected = row['pass_hash']! as String;
    if (hashPassword(password, salt) != expected) throw AuthError('Неверный пароль');
    final user = repository.toUser(row);
    final token = _hex(_tokenBytes);
    repository.saveSession(token, user.id);
    return (user: user, token: token);
  }

  AppUser? userByToken(String? token) {
    if (token == null || token.isEmpty) return null;
    final userId = repository.sessionUser(token);
    if (userId == null) return null;
    final row = repository.userById(userId);
    return row == null ? null : repository.toUser(row);
  }

  void logout(String? token) {
    if (token != null && token.isNotEmpty) repository.dropSession(token);
  }
}
