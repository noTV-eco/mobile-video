import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:noemt_video/api/video_api.dart';
import 'package:noemt_video/auth/sso_client.dart';
import 'package:noemt_video/l10n/app_strings.dart';
import 'package:noemt_video/theme.dart';
import 'package:noemt_video/ui/common.dart';
import 'package:noemt_video/models/video_models.dart';
import 'package:noemt_video/ui/home_shell.dart';
import 'package:noemt_video/ui/home_widgets.dart';
import 'package:noemt_video/ui/login_screen.dart';
import 'package:noemt_video/ui/player_screen.dart';

const _session = SessionInfo(authenticated: true, email: 'me@noemt.dev', language: 'en');
final _en = AppStrings.forLanguage('en');

Map<String, dynamic> _video(String id, String title) => {
  'id': id,
  'title': title,
  'channel': 'A channel with a fairly long name',
  'duration': '12:34',
  'views': '1.2M views',
  'published': '2 days ago',
};

Widget _app(Widget home, {double textScale = 1}) => AppStringsScope(
  strings: _en,
  child: MaterialApp(
    theme: NoemtTheme.light(),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: home,
  ),
);

({VideoApi api, SsoClient sso}) _apiWith(Future<http.Response> Function(http.Request) handler) {
  final client = MockClient(handler);
  final sso = SsoClient(httpClient: client, store: MemoryCookieStore());
  return (api: VideoApi(sso: sso, httpClient: client), sso: sso);
}

void _setSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Video thumbnails in tests have no images; swallow image-loading noise only.
void _ignoreImageErrors() {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    final text = details.exceptionAsString();
    if (details.library == 'image resource service' ||
        text.contains('HTTP request failed') ||
        text.contains('MissingPluginException')) {
      return;
    }
    original?.call(details);
  };
  addTearDown(() => FlutterError.onError = original);
}

void main() {
  testWidgets('playback and quality are ready before the comments response', (tester) async {
    _setSize(tester, const Size(390, 844));
    _ignoreImageErrors();
    final pending = Completer<http.Response>();
    final caps = <String?>[];
    final deps = _apiWith((req) async {
      if (req.url.path.endsWith('/comments')) return pending.future;
      if (req.url.path.endsWith('/resolve')) {
        caps.add(req.url.queryParameters['height']);
        return http.Response(jsonEncode({
          'title': 'A test video',
          'videoUrl': '/app/api/youtube/stream/video',
          'audioUrl': '/app/api/youtube/stream/audio',
          'adaptiveUrl': '/app/api/youtube/hls/master.m3u8',
          'availableHeights': [360, 720, 1080],
          'height': int.parse(caps.last!),
          'duration': 240,
        }), 200);
      }
      return http.Response('{}', 200);
    });
    await tester.pumpWidget(_app(PlayerScreen(
      api: deps.api,
      attachVideoPlayer: false,
      video: const VideoItem(id: 'example1234', title: 'Video'),
    )));
    Future<void> transition() async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
    }
    await transition();
    expect(pending.isCompleted, isFalse);
    expect(find.byKey(const ValueKey('ready')), findsOneWidget);
    final settings = find.byTooltip('${_en.tr('quality')} · ${_en.tr('speed')}');
    await tester.tap(settings);
    await transition();
    expect(find.text(_en.tr('quality_auto')), findsOneWidget);
    await tester.tap(find.text(_en.tr('quality')));
    await transition();
    await transition();
    await tester.tap(find.text('360p'));
    await transition();
    await transition();
    expect(caps, ['1080', '360']);
    expect(tester.takeException(), isNull);
    pending.complete(http.Response('{"comments":[]}', 200));
    await transition();
    await tester.pumpWidget(const SizedBox.shrink());
    await transition();
    expect(tester.takeException(), isNull);
  });

  testWidgets('feed shows skeletons while loading, then an empty state', (tester) async {
    _setSize(tester, const Size(400, 800));
    final gate = Completer<http.Response>();
    final deps = _apiWith((_) => gate.future);

    await tester.pumpWidget(_app(VideoHomeShell(api: deps.api, sso: deps.sso, session: _session, onSignedOut: () {})));
    await tester.pump();
    expect(find.byType(ChannelRowSkeleton), findsWidgets);

    gate.complete(http.Response(jsonEncode({'items': []}), 200));
    await tester.pumpAndSettle();
    expect(find.byType(ChannelRowSkeleton), findsNothing);
    expect(find.text(_en.tr('empty_feed_title')), findsOneWidget);
  });

  testWidgets('feed error shows a friendly message and retry recovers', (tester) async {
    _setSize(tester, const Size(400, 800));
    _ignoreImageErrors();
    var calls = 0;
    final deps = _apiWith((req) async {
      if (req.url.path == '/app/api/video/progress') return http.Response(jsonEncode({'items': []}), 200);
      calls++;
      if (calls == 1) return http.Response(jsonEncode({'error': 'boom'}), 503);
      return http.Response(
        jsonEncode({
          'items': [_video('dQw4w9WgXcQ', 'First video')],
        }),
        200,
      );
    });

    await tester.pumpWidget(_app(VideoHomeShell(api: deps.api, sso: deps.sso, session: _session, onSignedOut: () {})));
    await tester.pumpAndSettle();
    expect(find.text(_en.tr('error_title')), findsOneWidget);
    expect(find.text(_en.tr('err_server')), findsOneWidget);

    await tester.tap(find.text(_en.tr('retry')));
    await tester.pumpAndSettle();
    expect(find.byType(VideoRow), findsOneWidget);
    expect(find.text('First video'), findsOneWidget);
  });

  testWidgets('channel rows and lists fit 320 dp at 2x text; tablets put list rows side by side', (tester) async {
    _ignoreImageErrors();
    final deps = _apiWith(
      (req) async => http.Response(
        jsonEncode({
          'items': [
            if (req.url.path != '/app/api/video/progress')
            for (var i = 0; i < 6; i++)
              {
                ..._video('abcdefghij$i', 'A very long video title that will definitely need to be ellipsized $i'),
                if (i >= 3) 'channel': 'Channel number $i',
              },
          ],
        }),
        200,
      ),
    );

    _setSize(tester, const Size(320, 640));
    await tester.pumpWidget(
      _app(VideoHomeShell(api: deps.api, sso: deps.sso, session: _session, onSignedOut: () {}), textScale: 2),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(ChannelRow), findsOneWidget);
    expect(find.byType(StripTile), findsWidgets);
    final feed = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
    for (var i = 0; i < 8 && find.byType(VideoRow).evaluate().isEmpty; i++) {
      await tester.drag(feed, const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
    expect(find.byType(VideoRow), findsWidgets);

    _setSize(tester, const Size(1280, 1600));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final first = tester.getTopLeft(find.byType(VideoRow).at(0));
    final second = tester.getTopLeft(find.byType(VideoRow).at(1));
    expect(first.dy, second.dy, reason: 'tablet list shows rows side by side');
  });

  testWidgets('continue watching removes an item from the overflow menu', (tester) async {
    _setSize(tester, const Size(400, 800));
    _ignoreImageErrors();
    final deleted = <String>[];
    final deps = _apiWith((req) async {
      if (req.method == 'DELETE') {
        deleted.add(req.url.path);
        return http.Response('', 200);
      }
      if (req.url.path == '/app/api/video/progress') {
        return http.Response(
          jsonEncode({
            'items': [_video('dQw4w9WgXcQ', 'Half watched')],
          }),
          200,
        );
      }
      return http.Response(jsonEncode({'items': []}), 200);
    });

    await tester.pumpWidget(_app(VideoHomeShell(api: deps.api, sso: deps.sso, session: _session, onSignedOut: () {})));
    await tester.pumpAndSettle();
    // The tab strip scrolls when the labels are wide (the test font is).
    await tester.ensureVisible(find.text(_en.tr('nav_continue')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.tr('nav_continue')));
    await tester.pumpAndSettle();
    expect(find.text('Half watched'), findsOneWidget);

    await tester.tap(find.byTooltip(_en.tr('more_actions')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_en.tr('remove_from_continue')));
    await tester.pumpAndSettle();
    expect(deleted, ['/app/api/video/progress/dQw4w9WgXcQ']);
    expect(find.text(_en.tr('empty_continue_title')), findsOneWidget);
  });

  testWidgets('search starts with a prompt and shows an empty result state', (tester) async {
    _setSize(tester, const Size(400, 800));
    final queries = <String>[];
    final deps = _apiWith((req) async {
      final q = req.url.queryParameters['q'];
      if (q != null) queries.add(q);
      return http.Response(jsonEncode({'items': []}), 200);
    });

    await tester.pumpWidget(_app(VideoHomeShell(api: deps.api, sso: deps.sso, session: _session, onSignedOut: () {})));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(_en.tr('nav_search')));
    await tester.pumpAndSettle();
    expect(find.text(_en.tr('search_prompt_title')), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'cats');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(queries, ['cats']);
    expect(find.text(_en.tr('empty_search_title')), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'dogs');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(queries, ['cats', 'dogs']);
  });

  testWidgets('sign out asks for confirmation', (tester) async {
    _setSize(tester, const Size(400, 800));
    var signedOut = false;
    final deps = _apiWith((_) async => http.Response(jsonEncode({'items': []}), 200));

    await tester.pumpWidget(
      _app(VideoHomeShell(api: deps.api, sso: deps.sso, session: _session, onSignedOut: () => signedOut = true)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(_en.tr('nav_account')).first);
    await tester.pumpAndSettle();
    expect(find.byType(AccountSheet), findsOneWidget);
    await tester.tap(find.text(_en.tr('sign_out')));
    await tester.pumpAndSettle();
    expect(find.text(_en.tr('sign_out_confirm_title')), findsOneWidget);
    await tester.tap(find.text(_en.tr('cancel')));
    await tester.pumpAndSettle();
    expect(signedOut, isFalse);

    await tester.tap(find.text(_en.tr('sign_out')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, _en.tr('sign_out')));
    await tester.pumpAndSettle();
    expect(signedOut, isTrue);
  });

  testWidgets('login shows the logo, validates input and fits 320 dp at 2x text', (tester) async {
    _setSize(tester, const Size(320, 640));
    final deps = _apiWith((_) async => http.Response('{}', 200));

    await tester.pumpWidget(_app(LoginScreen(sso: deps.sso, appTitle: 'noTV Video', onSignedIn: (_) {}), textScale: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AppLogo), findsOneWidget);

    await tester.ensureVisible(find.widgetWithText(FilledButton, _en.tr('sign_in')));
    await tester.tap(find.widgetWithText(FilledButton, _en.tr('sign_in')));
    await tester.pumpAndSettle();
    expect(find.text(_en.tr('enter_email_password')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home groups the feed by channel and shows continue watching', (tester) async {
    _setSize(tester, const Size(400, 1800));
    _ignoreImageErrors();
    final deps = _apiWith((req) async {
      if (req.url.path == '/app/api/video/progress') {
        return http.Response(
          jsonEncode({
            'items': [
              {..._video('resume00001', 'Half way there'), 'positionSec': 300, 'durationSec': 900},
            ],
          }),
          200,
        );
      }
      return http.Response(
        jsonEncode({
          'items': [
            for (var i = 0; i < 4; i++) _video('abcdefghij$i', 'Feed video $i'),
            {..._video('abcdefghij9', 'Single video'), 'channel': 'Another channel'},
          ],
        }),
        200,
      );
    });

    await tester.pumpWidget(_app(VideoHomeShell(api: deps.api, sso: deps.sso, session: _session, onSignedOut: () {})));
    await tester.pumpAndSettle();
    expect(find.text(_en.tr('section_continue')), findsOneWidget);
    expect(find.text(_en.tr('time_left_min', {'min': '10'})), findsOneWidget);
    expect(find.byType(ChannelRow), findsOneWidget);
    expect(
      find.descendant(of: find.byType(ChannelRow), matching: find.text('A channel with a fairly long name')),
      findsOneWidget,
      reason: 'channel name heads its row',
    );
    expect(find.byType(StripTile), findsWidgets);
    expect(find.text(_en.tr('video_count', {'count': '4'})), findsOneWidget);
    expect(find.text(_en.tr('section_more_videos')), findsOneWidget);
    expect(find.text('Single video'), findsOneWidget);
  });

  testWidgets('a lone video goes to the list and an empty continue section stays hidden', (tester) async {
    _setSize(tester, const Size(400, 800));
    _ignoreImageErrors();
    final deps = _apiWith((req) async {
      if (req.url.path == '/app/api/video/progress') return http.Response(jsonEncode({'items': []}), 200);
      return http.Response(
        jsonEncode({
          'items': [_video('abcdefghij0', 'Only one')],
        }),
        200,
      );
    });

    await tester.pumpWidget(_app(VideoHomeShell(api: deps.api, sso: deps.sso, session: _session, onSignedOut: () {})));
    await tester.pumpAndSettle();
    expect(find.byType(ChannelRow), findsNothing);
    expect(find.byType(VideoRow), findsOneWidget);
    expect(find.text(_en.tr('section_continue')), findsNothing);
  });

  testWidgets('home works in dark mode at 1.3x text without overflow', (tester) async {
    _setSize(tester, const Size(360, 740));
    _ignoreImageErrors();
    final deps = _apiWith(
      (_) async => http.Response(
        jsonEncode({
          'items': [
            for (var i = 0; i < 5; i++)
              {..._video('abcdefghij$i', 'A long title that needs two lines on a phone $i'), 'progress': 0.4},
          ],
        }),
        200,
      ),
    );
    await tester.pumpWidget(
      AppStringsScope(
        strings: _en,
        child: MaterialApp(
          theme: NoemtTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: VideoHomeShell(api: deps.api, sso: deps.sso, session: _session, onSignedOut: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(ChannelRow), findsOneWidget);
  });

  test('remaining time reads naturally', () {
    const v = VideoItem(id: 'abcdefghij0', title: 't', positionSec: 60, durationSec: 60 * 13);
    expect(remainingLabel(v, _en), _en.tr('time_left_min', {'min': '12'}));
    const long = VideoItem(id: 'abcdefghij0', title: 't', positionSec: 10, durationSec: 3 * 3600);
    expect(remainingLabel(long, _en), _en.tr('time_left_hm', {'h': '3', 'min': '0'}));
    const pct = VideoItem(id: 'abcdefghij0', title: 't', progress: 0.25);
    expect(remainingLabel(pct, _en), _en.tr('percent_watched', {'percent': '25'}));
    expect(remainingLabel(const VideoItem(id: 'abcdefghij0', title: 't'), _en), isNull);
  });

  test('friendlyError maps failures to readable text', () {
    expect(friendlyError(TimeoutException('x'), _en), _en.tr('err_timeout'));
    expect(friendlyError(http.ClientException('down'), _en), _en.tr('err_network'));
    expect(friendlyError(const ApiException(502, 'HTTP 502'), _en), _en.tr('err_server'));
    expect(friendlyError(const ApiException(404, 'Video not found'), _en), 'Video not found');
    expect(friendlyError(Exception('No playable stream'), _en), 'No playable stream');
  });
}
