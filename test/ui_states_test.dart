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
import 'package:noemt_video/ui/home_shell.dart';
import 'package:noemt_video/ui/login_screen.dart';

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
  testWidgets('feed shows skeletons while loading, then an empty state', (tester) async {
    _setSize(tester, const Size(400, 800));
    final gate = Completer<http.Response>();
    final deps = _apiWith((_) => gate.future);

    await tester.pumpWidget(_app(VideoHomeShell(api: deps.api, sso: deps.sso, session: _session, onSignedOut: () {})));
    await tester.pump();
    expect(find.byType(VideoCardSkeleton), findsWidgets);

    gate.complete(http.Response(jsonEncode({'items': []}), 200));
    await tester.pumpAndSettle();
    expect(find.byType(VideoCardSkeleton), findsNothing);
    expect(find.text(_en.tr('empty_feed_title')), findsOneWidget);
  });

  testWidgets('feed error shows a friendly message and retry recovers', (tester) async {
    _setSize(tester, const Size(400, 800));
    _ignoreImageErrors();
    var calls = 0;
    final deps = _apiWith((req) async {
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
    expect(find.byType(VideoCard), findsOneWidget);
    expect(find.text('First video'), findsOneWidget);
  });

  testWidgets('grid has no overflow at 320 dp and 2x text, and uses more columns on tablets', (tester) async {
    _ignoreImageErrors();
    final deps = _apiWith(
      (_) async => http.Response(
        jsonEncode({
          'items': [
            for (var i = 0; i < 6; i++)
              _video('abcdefghij$i', 'A very long video title that will definitely need to be ellipsized $i'),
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
    expect(find.byType(VideoCard), findsWidgets);

    _setSize(tester, const Size(1280, 800));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final first = tester.getTopLeft(find.byType(VideoCard).at(0));
    final second = tester.getTopLeft(find.byType(VideoCard).at(1));
    expect(first.dy, second.dy, reason: 'tablet grid shows cards side by side');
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
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.byIcon(Icons.history_rounded)));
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
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.byIcon(Icons.search_rounded)));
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
    await tester.tap(
      find.descendant(of: find.byType(NavigationBar), matching: find.byIcon(Icons.person_outline_rounded)),
    );
    await tester.pumpAndSettle();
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

  test('friendlyError maps failures to readable text', () {
    expect(friendlyError(TimeoutException('x'), _en), _en.tr('err_timeout'));
    expect(friendlyError(http.ClientException('down'), _en), _en.tr('err_network'));
    expect(friendlyError(const ApiException(502, 'HTTP 502'), _en), _en.tr('err_server'));
    expect(friendlyError(const ApiException(404, 'Video not found'), _en), 'Video not found');
    expect(friendlyError(Exception('No playable stream'), _en), 'No playable stream');
  });
}
