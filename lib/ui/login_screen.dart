import 'package:material_ui/material_ui.dart';

import '../auth/sso_client.dart';
import '../l10n/app_strings.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.sso,
    required this.appTitle,
    required this.onSignedIn,
  });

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
  bool _obscurePassword = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _totp.dispose();
    _cookie.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final s = AppStrings.of(context);
    if (_needs2fa) {
      if (_totp.text.trim().isEmpty) {
        setState(() => _error = s.tr('enter_2fa_code'));
        return;
      }
    } else {
      if (_email.text.trim().isEmpty || _password.text.isEmpty) {
        setState(() => _error = s.tr('enter_email_password'));
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = _needs2fa
          ? await widget.sso.verify2fa(_totp.text)
          : await widget.sso.login(_email.text, _password.text);
      if (!mounted) return;
      switch (res) {
        case LoginSuccess(:final session):
          widget.onSignedIn(session);
        case LoginNeeds2fa():
          setState(() {
            _needs2fa = true;
            _totp.clear();
          });
        case LoginError(:final message):
          setState(() => _error = message);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitCookie() async {
    final s = AppStrings.of(context);
    if (_cookie.text.trim().isEmpty) {
      setState(() => _error = s.tr('enter_cookie'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await widget.sso.loginWithCookie(_cookie.text);
      if (!mounted) return;
      switch (res) {
        case LoginSuccess(:final session):
          widget.onSignedIn(session);
        case LoginError(:final message):
          setState(() => _error = message);
        case LoginNeeds2fa():
          break;
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.play_circle_filled_rounded, color: scheme.primary, size: 32),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              widget.appTitle,
                              style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(s.tr('sign_in_subtitle'), style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 20),
                      if (!_needs2fa) ...[
                        TextField(
                          controller: _email,
                          enabled: !_busy,
                          keyboardType: TextInputType.emailAddress,
                          textInputAction: TextInputAction.next,
                          autofillHints: const [AutofillHints.email],
                          decoration: InputDecoration(
                            labelText: s.tr('email'),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _password,
                          enabled: !_busy,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          autofillHints: const [AutofillHints.password],
                          decoration: InputDecoration(
                            labelText: s.tr('password'),
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                              icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                            ),
                          ),
                          onSubmitted: (_) => _submit(),
                        ),
                      ] else ...[
                        Text(s.tr('two_fa_hint'), style: Theme.of(context).textTheme.bodySmall),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _totp,
                          enabled: !_busy,
                          keyboardType: TextInputType.number,
                          autofillHints: const [AutofillHints.oneTimeCode],
                          decoration: InputDecoration(
                            labelText: s.tr('two_fa_code'),
                            border: const OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => _submit(),
                        ),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: scheme.errorContainer,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            _error!,
                            style: TextStyle(color: scheme.onErrorContainer, fontSize: 13),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text(_needs2fa ? s.tr('verify_2fa') : s.tr('sign_in')),
                      ),
                      if (_needs2fa) ...[
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () {
                                  widget.sso.clearPending2fa();
                                  setState(() {
                                    _needs2fa = false;
                                    _error = null;
                                  });
                                },
                          child: Text(s.tr('back_to_sign_in')),
                        ),
                      ],
                      TextButton(
                        onPressed: _busy ? null : () => setState(() => _showCookie = !_showCookie),
                        child: Text(s.tr('use_cookie_instead')),
                      ),
                      if (_showCookie) ...[
                        TextField(
                          controller: _cookie,
                          enabled: !_busy,
                          decoration: InputDecoration(
                            labelText: s.tr('cookie_label'),
                            border: const OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => _submitCookie(),
                        ),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: _busy ? null : _submitCookie,
                          child: Text(s.tr('connect_with_cookie')),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
