import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Lightweight reconnecting Server-Sent Events (SSE) client built on `package:http`.
class SseEvent {
  const SseEvent({required this.event, required this.data});

  final String event;
  final String data;
}

class SseSubscription {
  SseSubscription({
    required this.uriProvider,
    required this.headersProvider,
    required this.onEvent,
    this.onUnauthorized,
    http.Client? client,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  final Uri Function() uriProvider;
  final Map<String, String> Function() headersProvider;
  final void Function(SseEvent event) onEvent;
  final void Function()? onUnauthorized;
  final http.Client _client;
  final bool _ownsClient;

  String _lastEventId = '';
  bool _disposed = false;
  int _attempts = 0;
  Timer? _reconnectTimer;
  StreamSubscription<String>? _lineSub;

  void start() {
    if (_disposed) return;
    _connect();
  }

  Future<void> _connect() async {
    if (_disposed) return;
    _reconnectTimer?.cancel();
    await _lineSub?.cancel();
    _lineSub = null;

    try {
      final req = http.Request('GET', uriProvider())
        ..headers.addAll({
          ...headersProvider(),
          if (_lastEventId.isNotEmpty) 'Last-Event-ID': _lastEventId,
          'Accept': 'text/event-stream',
          'Cache-Control': 'no-cache',
        });
      final resp = await _client.send(req).timeout(const Duration(seconds: 15));
      if (_disposed) {
        await resp.stream.listen((_) {}).cancel();
        return;
      }
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        await resp.stream.listen((_) {}).cancel();
        onUnauthorized?.call();
        _scheduleReconnect(minDelayMs: 30000);
        return;
      }
      if (resp.statusCode != 200) {
        await resp.stream.listen((_) {}).cancel();
        _scheduleReconnect();
        return;
      }
      _attempts = 0;

      String currentEvent = 'message';
      String eventId = '';
      final dataLines = <String>[];

      void dispatch() {
        if (dataLines.isEmpty) {
          currentEvent = 'message';
          return;
        }
        final data = dataLines.join('\n');
        final ev = currentEvent;
        currentEvent = 'message';
        dataLines.clear();
        if (eventId.isNotEmpty) _lastEventId = eventId;
        eventId = '';
        if (!_disposed) {
          onEvent(SseEvent(event: ev, data: data));
        }
      }

      _lineSub = resp.stream
          .timeout(const Duration(seconds: 50))
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) {
              if (line.isEmpty) {
                dispatch();
              } else if (line.startsWith(':')) {
                // Keepalive comment
              } else if (line.startsWith('id:')) {
                eventId = line.substring(3).trim();
              } else if (line.startsWith('event:')) {
                currentEvent = line.substring(6).trim();
              } else if (line.startsWith('data:')) {
                var val = line.substring(5);
                if (val.startsWith(' ')) val = val.substring(1);
                dataLines.add(val);
              }
            },
            onError: (_) => _scheduleReconnect(),
            onDone: () => _scheduleReconnect(),
            cancelOnError: true,
          );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect({int? minDelayMs}) {
    if (_disposed) return;
    _attempts = (_attempts + 1).clamp(1, 8);
    final backoff =
        minDelayMs ??
        ((1500 << (_attempts - 1).clamp(0, 4)).clamp(1500, 20000));
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(milliseconds: backoff), _connect);
  }

  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _lineSub?.cancel();
    if (_ownsClient) {
      _client.close();
    }
  }
}
