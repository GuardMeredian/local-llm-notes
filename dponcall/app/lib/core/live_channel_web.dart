/// Веб-реализация живого канала: `EventSource` из `package:web`.
///
/// SSE выбран потому, что сообщение летит только в одну сторону, соединение —
/// обычный HTTP, и браузер сам переподключается. Если EventSource всё же
/// умер (прокси, уход в офлайн), канал молча переключается на опрос, чтобы
/// панель куратора не осталась без сигналов.
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'live_channel.dart';
import 'live_channel_stub.dart' show PollingLiveChannel;

LiveChannelHandle createLiveChannelImpl({
  required String url,
  required void Function(LiveMessage message) onMessage,
  required Future<void> Function() refresh,
}) =>
    SseLiveChannel(url: url, onMessage: onMessage, refresh: refresh);

class SseLiveChannel implements LiveChannelHandle {
  SseLiveChannel({
    required this.url,
    required this.onMessage,
    required this.refresh,
    this.fallbackIntervalSeconds = 20,
  });

  final String url;
  final void Function(LiveMessage message) onMessage;
  final Future<void> Function() refresh;
  final int fallbackIntervalSeconds;

  web.EventSource? _source;
  PollingLiveChannel? _fallback;
  bool _stopped = false;

  @override
  bool get isPush => _source != null;

  @override
  String get transportLabel =>
      _source != null ? 'мгновенные сигналы (SSE)' : 'опрос каждые $fallbackIntervalSeconds с';

  @override
  void start() {
    if (_stopped) return;
    try {
      final source = web.EventSource(url);
      for (final name in liveEventNames) {
        source.addEventListener(
          name,
          (web.MessageEvent event) {
            onMessage(LiveMessage(name, decodeSseData('${event.data}')));
          }.toJS,
        );
      }
      // Браузор сам пытается переподключиться; если достали error несколько раз
      // подряд и соединения нет — уходим на опрос.
      source.addEventListener(
        'error',
        (web.Event _) {
          // Колбэк обязан возвращать void: Future сюда класть нельзя.
          unawaited(_degrade());
        }.toJS,
      );
      _source = source;
    } catch (_) {
      _degrade();
    }
  }

  Future<void> _degrade() async {
    if (_stopped || _fallback != null) return;
    _source?.close();
    _source = null;
    _fallback = PollingLiveChannel(
      refresh: refresh,
      intervalSeconds: fallbackIntervalSeconds,
    )..start();
  }

  @override
  Future<void> stop() async {
    _stopped = true;
    _source?.close();
    _source = null;
    await _fallback?.stop();
    _fallback = null;
  }
}
