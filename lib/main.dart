import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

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
    _check();
  }

  Future<void> _check() async {
    try {
      final s = await _sso.checkSession();
      if (mounted) {
        setState(() {
          _session = s.authenticated ? s : null;
          _checking = false;
        });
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
        onSignedIn: (s) => setState(() => _session = s),
      );
    } else {
      home = VideoHomeShell(
        key: const ValueKey('home'),
        api: _api,
        sso: _sso,
        session: _session!,
        onSignedOut: () => setState(() => _session = null),
      );
    }
    return AppStringsScope(
      strings: strings,
      child: MaterialApp(
        title: strings.tr('app_title'),
        debugShowCheckedModeBanner: false,
        theme: NoemtTheme.light(),
        darkTheme: NoemtTheme.dark(),
        themeMode: ThemeMode.system,
        home: AnimatedSwitcher(
          duration: Motion.slow,
          switchInCurve: Motion.standard,
          switchOutCurve: Curves.easeIn,
          child: home,
        ),
      ),
    );
  }
}

/// Shown while the stored session is checked; matches the native launch
/// background so the hand-off from the OS splash is seamless. A gold logo
/// in a soft spotlight with a thin progress line, like a projector warming up.
class LaunchScreen extends StatelessWidget {
  const LaunchScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: NoemtTheme.overlayStyleFor(theme.brightness),
      child: Scaffold(
        body: DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: 0.7,
              colors: [Cinema.gold.withValues(alpha: 0.14), Cinema.gold.withValues(alpha: 0)],
            ),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.92, end: 1),
                  duration: Motion.slow,
                  curve: Motion.emphasized,
                  builder: (context, t, child) => Transform.scale(scale: t, child: child),
                  child: const AppLogo(size: 88),
                ),
                const SizedBox(height: Insets.xl),
                SizedBox(
                  width: 96,
                  child: LinearProgressIndicator(minHeight: 3, borderRadius: BorderRadius.circular(Radii.xs)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
