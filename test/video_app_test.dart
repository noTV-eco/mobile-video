import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:noemt_video/api/video_api.dart';
import 'package:noemt_video/auth/sso_client.dart';
import 'package:noemt_video/models/video_models.dart';
import 'package:noemt_video/ui/home_shell.dart';
import 'package:noemt_video/ui/home_widgets.dart';

void main() {
  test('Playback credentials require HTTPS and an exact platform domain boundary', () {
    for (final url in [
      'https://noemt.dev/stream',
      'https://media.noemt.dev/stream',
      'https://nested.media.noemt.dev/stream',
    ]) {
      expect(isTrustedPlaybackUrl(url), isTrue, reason: url);
    }
    for (final url in [
      'http://noemt.dev/stream',
      'http://media.noemt.dev/stream',
      'https://googlevideo.com/stream',
      'https://evilnoemt.dev/stream',
      'https://noemt.dev.evil.example/stream',
      'https://noemt.dev@evil.example/stream',
      '//media.noemt.dev/stream',
      '/stream',
      'https://[invalid/stream',
      '',
    ]) {
      expect(isTrustedPlaybackUrl(url), isFalse, reason: url);
    }
  });

  test('VideoItem & SponsorSegment parsing and matching', () {
    final item = VideoItem.fromJson({
      'id': 'dQw4w9WgXcQ',
      'title': 'Sample Video',
      'channel': 'Channel A',
      'duration': '3:33',
      'positionSec': 30,
      'durationSec': 120,
    });
    expect(item.isPlayableVideo, isTrue);
    expect(item.progressFraction, closeTo(0.25, 0.001));
    expect(item.bestThumbnail, 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg');

    final seg = SponsorSegment.fromJson({
      'segment': [10.0, 22.5],
      'category': 'sponsor',
    });
    expect(SponsorSegment.activeAt([seg], 15.0)?.category, 'sponsor');
    expect(SponsorSegment.activeAt([seg], 25.0), isNull);
  });

  test('VideoApi watch-history reporting triggers immediately and throttles repeat pings', () async {
    final calls = <String>[];
    final mockClient = MockClient((req) async {
      calls.add(req.url.path);
      return http.Response(jsonEncode({'ok': true}), 200);
    });
    final sso = SsoClient(httpClient: mockClient, store: MemoryCookieStore()..write('tok'));
    await sso.loadCookie();
    final api = VideoApi(sso: sso, httpClient: mockClient);

    const v = VideoItem(id: 'dQw4w9WgXcQ', title: 'Test');
    await api.reportWatchProgress(v, positionSec: 5, durationSec: 100);
    expect(calls, ['/app/api/video/progress', '/app/api/youtube/watch-history']);

    // Second report right after hits /progress but throttles /youtube/watch-history
    await api.reportWatchProgress(v, positionSec: 9, durationSec: 100);
    expect(calls.where((p) => p == '/app/api/youtube/watch-history').length, 1);

    // Completion report (>= 90%) always flushes watch history
    await api.reportWatchProgress(v, positionSec: 95, durationSec: 100, isFinal: true);
    expect(calls.where((p) => p == '/app/api/youtube/watch-history').length, 2);
  });

  testWidgets('VideoHomeShell uses the same top tabs on phones and tablets', (tester) async {
    final mockClient = MockClient((req) async => http.Response(jsonEncode({'items': []}), 200));
    final sso = SsoClient(httpClient: mockClient, store: MemoryCookieStore());
    final api = VideoApi(sso: sso, httpClient: mockClient);
    const session = SessionInfo(authenticated: true, email: 'me@noemt.dev');

    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        home: VideoHomeShell(api: api, sso: sso, session: session, onSignedOut: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    tester.view.physicalSize = const Size(1000, 800);
    await tester.pumpAndSettle();
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  test('groupByChannel keeps channels with several videos and leaves the rest in order', () {
    VideoItem v(String id, String channel) => VideoItem(id: id, title: id, channel: channel);
    final items = [v('a1', 'A'), v('b1', 'B'), v('a2', 'A'), v('c1', ''), v('d1', 'D'), v('a3', 'A'), v('b2', 'B')];
    final g = groupByChannel(items);
    expect(g.channels.map((c) => c.channel), ['A', 'B']);
    expect(g.channels.first.videos.map((x) => x.id), ['a1', 'a2', 'a3']);
    expect(g.rest.map((x) => x.id), ['c1', 'd1']);
  });
}
