import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/video_api.dart';
import '../models/video_models.dart';
import 'sse_client.dart';

/// One connection per signed-in app, independent of player routes. Observing
/// playback must never advertise a second player or renew the remote lease.
class VideoContinuity {
  VideoContinuity({
    required this.api,
    required this.onIncoming,
    this.deviceName = 'noTV Video',
  });

  final VideoApi api;
  final String deviceName;
  final void Function(ContinuitySnapshot snapshot, String handoffId) onIncoming;
  final remote = ValueNotifier<ContinuitySnapshot?>(null);
  final Set<String> _handled = {};
  String _deviceId = '';
  String get deviceId => _deviceId;
  Timer? _timer;
  SseSubscription? _events;
  double _offset = 0;
  bool _disposed = false;
  bool _polling = false;
  bool _transferring = false;
  bool _starting = false;
  bool _awaitingAck = false;
  bool _owner = false;
  String _itemId = '';
  int _revision = 0;
  VoidCallback? onDisplaced;
  void Function(ContinuitySnapshot snapshot, String handoffId)? onReturn;

  bool get ownsPlayback => _owner;
  int get revision => _revision;
  bool get starting => _starting;
  double get serverNow =>
      DateTime.now().millisecondsSinceEpoch / 1000 + _offset;

  Future<void> start({String? userKey, bool enableEvents = true}) async {
    final key = 'noemt_video_device_${userKey ?? ''}';
    final random = Random.secure();
    _deviceId =
        'vid_${List.generate(16, (_) => random.nextInt(16).toRadixString(16)).join()}';
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(key) ?? '';
      if (RegExp(r'^[A-Za-z0-9_-]{6,64}$').hasMatch(saved)) {
        _deviceId = saved;
      } else {
        await prefs.setString(key, _deviceId);
      }
    } catch (_) {
      // The generated ID is still stable for the lifetime of this app.
    }
    if (_disposed) return;
    if (enableEvents) {
      _events = SseSubscription(
        uriProvider: () => Uri.parse('$kMediaOrigin/app/api/continuity/events')
            .replace(
              queryParameters: {
                'deviceId': deviceId,
                'kind': 'phone',
                'name': deviceName,
              },
            ),
        headersProvider: () => {...api.authHeaders, 'Origin': kMediaOrigin},
        onEvent: handleEvent,
      )..start();
    }
    _timer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(refresh()),
    );
    unawaited(refresh());
  }

  Future<void> handleEvent(SseEvent event) async {
    if (_disposed) return;
    try {
      final data = jsonDecode(event.data);
      if (data is! Map<String, dynamic>) return;
      if (event.event == 'ready') {
        _syncClock((data['serverTime'] as num?)?.toDouble());
        unawaited(refresh());
        return;
      }
      final id = data['handoffId']?.toString() ?? '';
      if (id.isEmpty) return;
      final snap = data['snapshot'];
      if (event.event == 'HANDOFF' &&
          snap is Map<String, dynamic> &&
          snap['mediaType'] == 'video' &&
          isValidVideoId(snap['itemId']?.toString() ?? '') &&
          _once(id)) {
        (onReturn ?? onIncoming)(ContinuitySnapshot.fromJson(snap), id);
      } else if (event.event == 'PAUSE_HANDOFF' &&
          data['mediaType'] == 'video' &&
          _once('pause:$id')) {
        if (!_owner || _starting) return;
        // A return transfer may already have put the video back here. The
        // account's music output and old device snapshots are unrelated.
        final revision = _revision;
        final current = await api.continuitySessions(deviceId: deviceId);
        if (_disposed ||
            revision != _revision ||
            (current.video?.sourceDeviceId ?? '').isEmpty ||
            current.video?.sourceDeviceId == deviceId) {
          return;
        }
        _displace();
      }
    } catch (_) {}
  }

  bool _once(String id) {
    if (!_handled.add(id)) return false;
    if (_handled.length > 64) _handled.remove(_handled.first);
    return true;
  }

  void _syncClock(double? serverTime) {
    if (serverTime != null && serverTime > 0) {
      _offset = serverTime - DateTime.now().millisecondsSinceEpoch / 1000;
    }
  }

  Future<void> refresh() async {
    if (_disposed || _polling || _starting) return;
    _polling = true;
    final revision = _revision;
    try {
      final result = await api.continuitySessions(deviceId: deviceId);
      if (_disposed || revision != _revision || !result.hasPlayback) return;
      _syncClock(result.serverTime);
      final current = result.video;
      final elsewhere = current != null && current.sourceDeviceId != deviceId;
      remote.value = elsewhere ? current : null;
      if (_owner && elsewhere) _displace();
    } catch (_) {
      // A missed poll is not evidence that the video ended.
    } finally {
      _polling = false;
    }
  }

  Future<void> takeOver(ContinuitySnapshot video) async {
    if (_disposed || _transferring || _owner || _starting) return;
    _transferring = true;
    try {
      final latest = await api.continuitySessions(deviceId: deviceId);
      _syncClock(latest.serverTime);
      final source = latest.video;
      if (_disposed ||
          source == null ||
          source.itemId != video.itemId ||
          source.sourceDeviceId.isEmpty ||
          source.sourceDeviceId == deviceId) {
        throw const ApiException(409, 'Playback changed');
      }
      // The HANDOFF event opens the player. The HTTP reply is an ACK result,
      // never a second request to open or seek it.
      await api.continuityHandoff(
        targetDeviceId: deviceId,
        snapshot: source.at(serverNow),
      );
    } finally {
      _transferring = false;
    }
  }

  /// Called after the controllers have prepared and sought, before any sound.
  /// Only explicit local starts/resumes may request ownership with play intent.
  Future<bool> begin(ContinuitySnapshot snapshot, {String? handoffId}) async {
    if (_disposed || _starting || deviceId.isEmpty) return false;
    final revision = ++_revision;
    _starting = true;
    _awaitingAck = handoffId != null;
    try {
      if (handoffId != null) {
        await api.continuityAck(handoffId: handoffId, deviceId: deviceId);
      } else if (snapshot.paused || !await _beat(snapshot, play: true)) {
        if (revision == _revision) _displace();
        return false;
      }
      if (_disposed || revision != _revision) return false;
      _owner = true;
      _itemId = snapshot.itemId;
      remote.value = null;
      return true;
    } finally {
      if (revision == _revision) _starting = _awaitingAck = false;
    }
  }

  Future<bool> _beat(
    ContinuitySnapshot? snapshot, {
    bool play = false,
    bool stopped = false,
  }) => api.continuityHeartbeat(
    deviceId: deviceId,
    deviceName: deviceName,
    snapshot: snapshot,
    play: play,
    stopped: stopped,
  );

  Future<void> report(ContinuitySnapshot snapshot) async {
    if (!_owner || _starting || _disposed || _itemId != snapshot.itemId) return;
    final revision = _revision;
    try {
      final granted = await _beat(snapshot);
      if (!granted && revision == _revision) _displace();
    } catch (_) {}
  }

  void _displace() {
    if (!_owner && !_starting) return;
    _revision++;
    _owner = _starting = _awaitingAck = false;
    onDisplaced?.call();
  }

  /// An acknowledged transfer is not a stop. The new owner publishes now.
  void movedAway() => _displace();

  Future<void> release({bool stopped = true}) async {
    // A canceled handoff recipient never owned the source. A local start
    // still in flight, however, needs a newer timestamp when the user exits.
    final wasActive = _owner || (_starting && !_awaitingAck);
    _revision++;
    _owner = _starting = _awaitingAck = false;
    if (!wasActive) return;
    try {
      await _beat(null, stopped: stopped);
    } catch (_) {}
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _events?.dispose();
    remote.dispose();
    unawaited(release());
  }
}
