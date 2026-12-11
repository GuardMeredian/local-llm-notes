/// Не-веб реализация живого канала: только опрос.
library;

import 'dart:async';

import 'live_channel.dart';

LiveChannelHandle createLiveChannelImpl({
  required String url,
  required void Function(LiveMessage message) onMessage,
  required Future<void> Function() refresh,
}) =>
    PollingLiveChannel(refresh: refresh);

/// Опрос: каждые [intervalSeconds] дёргаем [refresh].
class PollingLiveChannel implements LiveChannelHandle {
  PollingLiveChannel({required this.refresh, this.intervalSeconds = 20, this.onTick});

  final Future<void> Function() refresh;
  final int intervalSeconds;
  final void Function()? onTick;

  Timer? _timer;

  @override
  bool get isPush => false;

  @override
  String get transportLabel => 'обновление каждые \$intervalSeconds с';

  @override
  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(Duration(seconds: intervalSeconds), (_) async {
      onTick?.call();
      try {
        await refresh();
      } catch (_) {
        // Пропущенный тик не роняет панель: следующий придёт по расписанию.
      }
    });
  }

  @override
  Future<void> stop() async => _timer?.cancel();
}
