import 'package:material_ui/material_ui.dart';

import '../auth/sso_client.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.sso, required this.appTitle, required this.onSignedIn});

  final SsoClient sso;
  final String appTitle;
  final void Function(SessionInfo session) onSignedIn;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _totp = TextEditingController();
  final _cookie = TextEditingController();
  bool _needs2fa = false;
  bool _showCookie = false;
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = _needs2fa
          ? await widget.sso.verify2fa(_totp.text)
          : await widget.sso.login(_email.text, _password.text);
      switch (res) {
        case LoginSuccess(:final session):
          widget.onSignedIn(session);
        case LoginNeeds2fa():
          setState(() => _needs2fa = true);
        case LoginError(:final message):
          setState(() => _error = message);
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitCookie() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await widget.sso.loginWithCookie(_cookie.text);
      switch (res) {
        case LoginSuccess(:final session):
          widget.onSignedIn(session);
        case LoginError(:final message):
          setState(() => _error = message);
        case LoginNeeds2fa():
          break;
      }
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            margin: const EdgeInsets.all(20),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(widget.appTitle, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text('Sign in with Noemt Account (account.noemt.dev)', style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: 18),
                  if (!_needs2fa) ...[
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.email],
                      decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      autofillHints: const [AutofillHints.password],
                      decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
                      onSubmitted: (_) => _submit(),
                    ),
                  ] else ...[
                    TextField(
                      controller: _totp,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: '2FA Code', border: OutlineInputBorder()),
                      onSubmitted: (_) => _submit(),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(_needs2fa ? 'Verify 2FA' : 'Sign In'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _showCookie = !_showCookie),
                    child: const Text('Use noemt_sso session cookie instead'),
                  ),
                  if (_showCookie) ...[
                    TextField(
                      controller: _cookie,
                      decoration: const InputDecoration(labelText: 'noemt_sso cookie value', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(onPressed: _busy ? null : _submitCookie, child: const Text('Connect with Cookie')),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
