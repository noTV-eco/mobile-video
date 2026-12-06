import 'package:material_ui/material_ui.dart';

import 'api/video_api.dart';
import 'auth/sso_client.dart';
import 'services/video_notifications.dart';
import 'theme.dart';
import 'ui/home_shell.dart';
import 'ui/login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
    return MaterialApp(
      title: 'noTV Video',
      theme: NoemtTheme.light(),
      darkTheme: NoemtTheme.dark(),
      themeMode: ThemeMode.system,
      home: _checking
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : (_session == null
              ? LoginScreen(
                  sso: _sso,
                  appTitle: 'noTV Video',
                  onSignedIn: (s) => setState(() => _session = s),
                )
              : VideoHomeShell(
                  api: _api,
                  sso: _sso,
                  session: _session!,
                  onSignedOut: () => setState(() => _session = null),
                )),
    );
  }
}
