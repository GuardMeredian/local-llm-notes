/// Живой канал панели куратора.
///
/// Основной транспорт — SSE (`/api/events`): сервер сам присылает
/// `alert.created`, как только значение пациента вышло за пороги врача.
/// Если EventSource недоступен или соединение порвалось, канал переходит на
/// опрос — вызывается [refresh], который стор использует для дозагрузки.
library;

import 'dart:convert';

import 'live_channel_stub.dart'
    if (dart.library.js_interop) 'live_channel_web.dart' as impl;

/// Событие живого канала: имя (`alert.created`) и payload.
class LiveMessage {
  const LiveMessage(this.name, [this.data = const <String, Object?>{}]);

  final String name;
  final Map<String, Object?> data;
}

abstract class LiveChannelHandle {
  void start();
  Future<void> stop();

  /// true — настоящий push (SSE); false — режим опроса.
  bool get isPush;

  /// Короткое описание транспорта для индикатора в интерфейсе.
  String get transportLabel;
}

/// Разбор кадра SSE (`data: {...}`) в map; битый кадр — пустая карта.
Map<String, Object?> decodeSseData(String raw) {
  try {
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, Object?>.from(decoded) : const <String, Object?>{};
  } catch (_) {
    return const <String, Object?>{};
  }
}

/// Имена событий, которые публикует сервер.
const List<String> liveEventNames = <String>[
  'alert.created',
  'alert.updated',
  'measurement.created',
  'plan.updated',
];

/// Создаёт канал: в web — EventSource с фолбэком, вне web — опрос.
LiveChannelHandle createLiveChannel({
  required String url,
  required void Function(LiveMessage message) onMessage,
  required Future<void> Function() refresh,
}) =>
    impl.createLiveChannelImpl(
      url: url,
      onMessage: onMessage,
      refresh: refresh,
    );
