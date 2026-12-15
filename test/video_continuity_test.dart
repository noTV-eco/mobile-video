import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noemt_video/api/video_api.dart';
import 'package:noemt_video/auth/sso_client.dart';
import 'package:noemt_video/models/video_models.dart';
import 'package:noemt_video/services/sse_client.dart';
import 'package:noemt_video/services/video_continuity.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _video = ContinuitySnapshot(
  itemId: 'example1234',
  title: 'Video',
  sourceDeviceId: 'mobile1',
  positionSec: 32,
);
const _paused = ContinuitySnapshot(
  itemId: 'example1234',
  title: 'Video',
  sourceDeviceId: 'mobile1',
  positionSec: 32,
  paused: true,
);
const _pause = SseEvent(
  event: 'PAUSE_HANDOFF',
  data: '{"handoffId":"away","mediaType":"video"}',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<Map<String, dynamic>> posts;
  late List<String> paths;
  late VideoContinuity service;
  late List<String> incoming;
  late bool grant;
  late bool ack;
  late Map<String, dynamic>? video;
  late bool failSessions;
  late Completer<http.Response>? delayed;
  late Completer<http.Response>? delayedSessions;
  late Completer<void> checkingSessions;
  late int displaced;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'noemt_video_device_one': 'mobile1',
    });
    posts = [];
    paths = [];
    incoming = [];
    grant = ack = true;
    failSessions = false;
    video = null;
    delayed = null;
    delayedSessions = null;
    checkingSessions = Completer<void>();
    displaced = 0;
    final client = MockClient((req) async {
      final path = req.url.pathSegments.last;
      if (path == 'sessions') {
        if (delayedSessions != null) {
          checkingSessions.complete();
          return delayedSessions!.future;
        }
        if (failSessions) return http.Response('', 503);
        return http.Response(
          jsonEncode({
            'serverTime': 240,
            'output': {'deviceId': 'desktop'},
            'playback': {
              'video': video,
              'music': {'mediaType': 'music', 'sourceDeviceId': 'desktop'},
            },
            'sessions': [
              {'deviceId': 'stale-target', 'snapshot': _paused.toJson()},
            ],
          }),
          200,
        );
      }
      paths.add(path);
      posts.add(jsonDecode(req.body) as Map<String, dynamic>);
      if (path == 'ack' && !ack) return http.Response('{}', 404);
      if (path == 'heartbeat' && delayed != null) return delayed!.future;
      return http.Response(jsonEncode({'ok': true, 'granted': grant}), 200);
    });
    service = VideoContinuity(
      api: VideoApi(
        sso: SsoClient(store: MemoryCookieStore()),
        httpClient: client,
      ),
      onIncoming: (snapshot, id) => incoming.add(id),
    )..onDisplaced = () => displaced++;
    addTearDown(service.dispose);
    await service.start(userKey: 'one', enableEvents: false);
    await Future<void>.delayed(Duration.zero);
  });

  test('observers only read account video, and a pull uses the current source and clock', () async {
    expect(service.deviceId, 'mobile1');
    expect(service.remote.value, isNull);
    video = {..._video.toJson(), 'sourceDeviceId': 'tv-room', 'updatedAt': 237};
    await service.refresh();
    final live = service.remote.value!;
    expect(live.sourceDeviceId, 'tv-room');
    expect(live.videoAt(240).positionSec, 35);
    await service.report(_paused);
    expect(posts, isEmpty);
    await service.takeOver(live);
    expect(paths, ['handoff']);
    expect(posts.single['targetDeviceId'], 'mobile1');
    expect(posts.single['snapshot']['sourceDeviceId'], 'tv-room');
    expect(posts.single['snapshot']['positionSec'], closeTo(35, 1));
    expect(service.ownsPlayback, isFalse);
    failSessions = true;
    await service.refresh();
    expect(service.remote.value, same(live));
    failSessions = false;
    video = null;
    await service.refresh();
    expect(service.remote.value, isNull);
  });

  test('only deliberate starts and resumes take ownership, stop releases exactly once', () async {
    expect(await service.begin(_video), isTrue);
    await service.report(_video);
    await service.report(_paused);
    expect(await service.begin(_video), isTrue);
    await service.release();
    await service.release();
    await service.report(_video);
    expect(posts.map((p) => p['intent']), ['play', null, null, 'play', null]);
    expect(posts[2]['snapshot']['paused'], isTrue);
    expect(posts[2]['stopped'], isNull);
    expect(posts.last['stopped'], isTrue);
    expect(posts.last['snapshot'], isNull);
    var last = 0;
    for (final p in posts) {
      expect(p['mediaType'], 'video');
      expect(p['sentAt'], greaterThan(last));
      last = p['sentAt'] as int;
    }
  });

  test(
    'a handoff prepares once, acknowledges, and never claims via play intent',
    () async {
      final event = SseEvent(
        event: 'HANDOFF',
        data: jsonEncode({
          'handoffId': 'transfer',
          'snapshot': _paused.toJson(),
        }),
      );
      await service.handleEvent(event);
      await service.handleEvent(event);
      expect(incoming, ['transfer']);
      expect(posts, isEmpty);
      expect(await service.begin(_paused, handoffId: incoming.single), isTrue);
      await service.report(_paused);
      expect(paths, ['ack', 'heartbeat']);
      expect(posts.last.containsKey('intent'), isFalse);
      await service.handleEvent(
        const SseEvent(
          event: 'PAUSE_HANDOFF',
          data: '{"handoffId":"other","mediaType":"music"}',
        ),
      );
      expect(displaced, 0);
      video = {..._paused.toJson(), 'sourceDeviceId': 'tv-room'};
      await service.handleEvent(_pause);
      expect(displaced, 1);
      expect(service.ownsPlayback, isFalse);
      service.movedAway();
      await service.report(_paused);
      await service.release();
      expect(displaced, 1);
      expect(paths, ['ack', 'heartbeat']);
    },
  );

  test('a delayed pause cannot undo a pending or completed return', () async {
    final returning = service.begin(_paused, handoffId: 'return');
    await service.handleEvent(
      const SseEvent(
        event: 'PAUSE_HANDOFF',
        data: '{"handoffId":"earlier","mediaType":"video"}',
      ),
    );
    expect(await returning, isTrue);
    final revision = service.revision;
    video = _paused.toJson();
    await service.handleEvent(_pause);
    expect(service.revision, revision);
    expect(service.ownsPlayback, isTrue);
    expect(displaced, 0);
    await service.report(_paused);
    expect(paths, ['ack', 'heartbeat']);
  });

  test('a return supersedes an in-flight pause check', () async {
    expect(await service.begin(_video), isTrue);
    delayedSessions = Completer<http.Response>();
    final checking = service.handleEvent(_pause);
    await checkingSessions.future.timeout(const Duration(seconds: 2));
    service.movedAway();
    expect(await service.begin(_video, handoffId: 'return'), isTrue);
    delayedSessions!.complete(
      http.Response(
        jsonEncode({
          'playback': {
            'video': {..._video.toJson(), 'sourceDeviceId': 'tv-room'},
          },
        }),
        200,
      ),
    );
    await checking;
    expect(service.ownsPlayback, isTrue);
    expect(displaced, 1);
    expect(paths, ['heartbeat', 'ack']);
  });

  test('expired ACK or denied start leaves the source alone', () async {
    ack = false;
    await expectLater(
      service.begin(_video, handoffId: 'expired'),
      throwsA(isA<ApiException>()),
    );
    expect(service.ownsPlayback, isFalse);
    grant = false;
    expect(await service.begin(_video), isFalse);
    await service.release();
    expect(paths, ['ack', 'heartbeat']);
  });

  test(
    'a poll recovers a failed pause check without re-publishing on close',
    () async {
      await service.begin(_video);
      failSessions = true;
      await service.handleEvent(_pause);
      expect(service.ownsPlayback, isTrue);
      expect(displaced, 0);
      failSessions = false;
      video = {..._paused.toJson(), 'sourceDeviceId': 'tv-room'};
      await service.refresh();
      expect(displaced, 1);
      expect(service.ownsPlayback, isFalse);
      await service.release();
      expect(posts, hasLength(1));
    },
  );

  test(
    'a late grant cannot start a player closed while awaiting the server',
    () async {
      delayed = Completer<http.Response>();
      final initial = service.begin(_video);
      await Future<void>.delayed(Duration.zero);
      final waiting = delayed!;
      delayed = null;
      await service.release();
      waiting.complete(http.Response('{"granted":true}', 200));
      expect(await initial, isFalse);
      expect(service.ownsPlayback, isFalse);
      expect(posts.last['stopped'], isTrue);
    },
  );

  test('a failed startup cannot declare a deliberate stop', () async {
    await service.begin(_video);
    await service.release(stopped: false);
    expect(posts.last['snapshot'], isNull);
    expect(posts.last.containsKey('stopped'), isFalse);
    expect(posts.last.containsKey('intent'), isFalse);
    await service.release();
    expect(posts, hasLength(2));
  });

  test('closing a recipient before its ACK never clears the source', () async {
    final starting = service.begin(_paused, handoffId: 'pending');
    await service.release();
    expect(await starting, isFalse);
    expect(paths, ['ack']);
    expect(posts.any((p) => p.containsKey('stopped')), isFalse);
  });
}
