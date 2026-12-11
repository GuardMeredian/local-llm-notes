/// SSE-сигнализация: мгновенная доставка новых красных зон в панель куратора.
///
/// Выбрано SSE, а не WebSocket: сообщение летит только в одну сторону,
/// соединение — обычный HTTP, его пробрасывают прокси и оно живёт в браузере
/// из коробки.
library;

import 'dart:async';
import 'dart:convert';

/// Тип события для подписчиков панели.
enum LiveEventKind {
  alertCreated('alert.created'),
  alertUpdated('alert.updated'),
  measurementCreated('measurement.created'),
  planUpdated('plan.updated');

  const LiveEventKind(this.wire);
  final String wire;
}

class LiveEvent {
  const LiveEvent(this.kind, this.data, this.at);

  final LiveEventKind kind;
  final Object? data;
  final DateTime at;

  /// Один кадр протокола SSE.
  String toSseFrame() => 'event: ${kind.wire}\ndata: ${jsonEncode(data)}\n\n';
}

class EventHub {
  EventHub() : _controller = StreamController<LiveEvent>.broadcast(sync: true);

  final StreamController<LiveEvent> _controller;

  Stream<LiveEvent> get stream => _controller.stream;

  /// Есть ли хоть одна открытая панель куратора — чтобы не рисовать лишнего
  /// в логах и понимать, дошло ли событие до интерфейса.
  bool get hasSubscribers => _controller.hasListener;

  void publish(LiveEventKind kind, Object? data) {
    if (_controller.isClosed) return;
    _controller.add(LiveEvent(kind, data, DateTime.now().toUtc()));
  }

  Future<void> close() => _controller.close();
}
