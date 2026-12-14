import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_m3e/noemt_m3e.dart';

import 'api/video_api.dart';
import 'auth/sso_client.dart';
import 'l10n/app_strings.dart';
import 'services/video_notifications.dart';
import 'theme.dart';
import 'ui/common.dart';
import 'ui/home_shell.dart';
import 'ui/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  await VideoNotifications.instance.init();
  runApp(const NoemtVideoApp());
}

class NoemtVideoApp extends StatefulWidget {
  const NoemtVideoApp({super.key, this.sso});
  final SsoClient? sso;

  @override
  State<NoemtVideoApp> createState() => _NoemtVideoAppState();
}

class _NoemtVideoAppState extends State<NoemtVideoApp> {
  late final SsoClient _sso = widget.sso ?? SsoClient();
  late final VideoApi _api = VideoApi(sso: _sso);
  SessionInfo? _session;
  bool _checking = true;

  @override
  void initState() {
    super.initState();
    _theme.start();
    _check();
  }

  late final AccountThemeController _theme = AccountThemeController(
    headers: () => ssoCookieHeaders(_sso.cookie),
    fallbackSeed: NoemtTheme.accentSeed,
    onLanguage: _onAccountLanguage,
    onSignedOut: _check,
  );

  /// The account language changed on another device: follow it without a restart.
  void _onAccountLanguage(String language) {
    final s = _session;
    if (s == null || s.language == language || !mounted) return;
    if (language != 'ru' && language != 'de' && language != 'en') return;
    setState(
      () => _session = SessionInfo(
        authenticated: s.authenticated,
        email: s.email,
        displayName: s.displayName,
        language: language,
        userKey: s.userKey,
        offline: s.offline,
      ),
    );
  }

  @override
  void dispose() {
    _theme.dispose();
    super.dispose();
  }

  void _setSession(SessionInfo? s) {
    setState(() => _session = s);
    _syncTheme();
  }

  void _syncTheme() => _session == null ? _theme.disconnect() : _theme.connect();

  Future<void> _check() async {
    try {
      final s = await _sso.checkSession();
      if (mounted) {
        setState(() {
          _session = s.authenticated ? s : null;
          _checking = false;
        });
        _syncTheme();
      }
    } catch (_) {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Language follows the signed-in account, else the device.
    final strings = AppStrings.forLanguage(_session?.language);
    final Widget home;
    if (_checking) {
      home = const LaunchScreen(key: ValueKey('launch'));
    } else if (_session == null) {
      home = LoginScreen(
        key: const ValueKey('login'),
        sso: _sso,
        appTitle: strings.tr('app_title'),
        onSignedIn: _setSession,
      );
    } else {
      home = VideoHomeShell(
        key: const ValueKey('home'),
        api: _api,
        sso: _sso,
        session: _session!,
        onSignedOut: () => _setSession(null),
      );
    }
    return AppStringsScope(
      strings: strings,
      child: AccountThemeBuilder(
        controller: _theme,
        builder: (context, _, _, mode) => MaterialApp(
          title: strings.tr('app_title'),
          debugShowCheckedModeBanner: false,
          locale: Locale(strings.lang),
          supportedLocales: const [Locale('en'), Locale('de'), Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: NoemtTheme.light(_theme.effective),
          darkTheme: NoemtTheme.dark(_theme.effective),
          themeMode: mode,
          builder: M3eScale.wrap,
          home: AnimatedSwitcher(duration: Motion.medium, child: home),
        ),
      ),
    );
  }
}

/// Shown while the stored session is checked; matches the native launch
/// background so the hand-off from the OS splash is seamless.
class LaunchScreen extends StatelessWidget {
  const LaunchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: NoemtTheme.overlayStyleFor(theme.brightness),
      child: Scaffold(
        body: Center(
          child: Semantics(
            label: AppStrings.of(context).tr('loading'),
            child: const AppLogo(size: 64),
          ),
        ),
      ),
    );
  }
}
