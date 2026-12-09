import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/sso_client.dart';
import '../l10n/app_strings.dart';
import '../theme.dart';
import 'common.dart';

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
  final _passwordFocus = FocusNode();
  bool _needs2fa = false;
  bool _showCookie = false;
  bool _obscurePassword = true;
  bool _busy = false;
  bool _busyCookie = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _totp.dispose();
    _cookie.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _fail(String message) {
    HapticFeedback.mediumImpact();
    setState(() => _error = message);
  }

  Future<void> _submit() async {
    final s = AppStrings.of(context);
    FocusScope.of(context).unfocus();
    if (_needs2fa) {
      if (_totp.text.trim().isEmpty) {
        _fail(s.tr('enter_2fa_code'));
        return;
      }
    } else {
      if (_email.text.trim().isEmpty || _password.text.isEmpty) {
        _fail(s.tr('enter_email_password'));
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
          TextInput.finishAutofillContext();
          HapticFeedback.lightImpact();
          widget.onSignedIn(session);
        case LoginNeeds2fa():
          setState(() {
            _needs2fa = true;
            _totp.clear();
          });
        case LoginError(:final message):
          _fail(message);
      }
    } catch (e) {
      if (mounted) _fail(friendlyError(e, s));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitCookie() async {
    final s = AppStrings.of(context);
    FocusScope.of(context).unfocus();
    if (_cookie.text.trim().isEmpty) {
      _fail(s.tr('enter_cookie'));
      return;
    }
    setState(() {
      _busy = true;
      _busyCookie = true;
      _error = null;
    });
    try {
      final res = await widget.sso.loginWithCookie(_cookie.text);
      if (!mounted) return;
      switch (res) {
        case LoginSuccess(:final session):
          widget.onSignedIn(session);
        case LoginError(:final message):
          _fail(message);
        case LoginNeeds2fa():
          break;
      }
    } catch (e) {
      if (mounted) _fail(friendlyError(e, s));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyCookie = false;
        });
      }
    }
  }

  Widget _credentialsFields(AppStrings s) {
    return AutofillGroup(
      key: const ValueKey('credentials'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _email,
            enabled: !_busy,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            enableSuggestions: false,
            autofillHints: const [AutofillHints.email, AutofillHints.username],
            decoration: InputDecoration(
              labelText: s.tr('email'),
              prefixIcon: const Icon(Icons.alternate_email_rounded),
            ),
            onSubmitted: (_) => _passwordFocus.requestFocus(),
          ),
          const SizedBox(height: Insets.md),
          TextField(
            controller: _password,
            focusNode: _passwordFocus,
            enabled: !_busy,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.password],
            decoration: InputDecoration(
              labelText: s.tr('password'),
              prefixIcon: const Icon(Icons.lock_outline_rounded),
              suffixIcon: IconButton(
                tooltip: _obscurePassword ? s.tr('show_password') : s.tr('hide_password'),
                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(_obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              ),
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
    );
  }

  Widget _twoFactorFields(AppStrings s) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('2fa'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(s.tr('two_fa_title'), style: theme.textTheme.titleSmall),
        const SizedBox(height: Insets.xs),
        Text(
          s.tr('two_fa_hint'),
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: Insets.lg),
        TextField(
          controller: _totp,
          enabled: !_busy,
          autofocus: true,
          keyboardType: TextInputType.visiblePassword,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: const [AutofillHints.oneTimeCode],
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            letterSpacing: 6,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          decoration: InputDecoration(labelText: s.tr('two_fa_code')),
          onSubmitted: (_) => _submit(),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final form = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_needs2fa) ...[
          Text(s.tr('sign_in_subtitle'), style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
          const SizedBox(height: Insets.lg),
        ],
        AnimatedSwitcher(
          duration: Motion.medium,
          switchInCurve: Motion.standard,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween(begin: const Offset(0.04, 0), end: Offset.zero).animate(anim),
              child: child,
            ),
          ),
          child: _needs2fa ? _twoFactorFields(s) : _credentialsFields(s),
        ),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.standard,
          alignment: Alignment.topCenter,
          child: _error == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: Insets.md),
                  child: Semantics(
                    liveRegion: true,
                    child: Container(
                      padding: const EdgeInsets.all(Insets.md),
                      decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: Radii.mdAll),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.error_outline_rounded, size: 20, color: scheme.onErrorContainer),
                          const SizedBox(width: Insets.sm),
                          Expanded(
                            child: Text(
                              _error!,
                              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onErrorContainer),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
        const SizedBox(height: Insets.lg),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: AnimatedSwitcher(
            duration: Motion.fast,
            child: _busy && !_busyCookie
                ? SizedBox(
                    key: const ValueKey('busy'),
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: scheme.onSurface.withValues(alpha: 0.6)),
                  )
                : Text(_needs2fa ? s.tr('verify_2fa') : s.tr('sign_in'), key: ValueKey(_needs2fa)),
          ),
        ),
        if (_needs2fa) ...[
          const SizedBox(height: Insets.xs),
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
        ] else ...[
          const SizedBox(height: Insets.md),
          Text(
            s.tr('sign_in_help'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: Insets.lg),
        const Divider(),
        TextButton.icon(
          onPressed: _busy ? null : () => setState(() => _showCookie = !_showCookie),
          icon: AnimatedRotation(
            turns: _showCookie ? 0.5 : 0,
            duration: Motion.medium,
            child: const Icon(Icons.expand_more_rounded),
          ),
          label: Text(s.tr('use_cookie_instead'), textAlign: TextAlign.center),
          style: TextButton.styleFrom(foregroundColor: scheme.onSurfaceVariant),
        ),
        AnimatedSize(
          duration: Motion.medium,
          curve: Motion.standard,
          alignment: Alignment.topCenter,
          child: !_showCookie
              ? const SizedBox(width: double.infinity)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: Insets.sm),
                    TextField(
                      controller: _cookie,
                      enabled: !_busy,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: s.tr('cookie_label'),
                        prefixIcon: const Icon(Icons.key_rounded),
                      ),
                      onSubmitted: (_) => _submitCookie(),
                    ),
                    const SizedBox(height: Insets.sm),
                    OutlinedButton(
                      onPressed: _busy ? null : _submitCookie,
                      child: _busyCookie
                          ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2.5))
                          : Text(s.tr('connect_with_cookie')),
                    ),
                  ],
                ),
        ),
      ],
    );

    final brand = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const _GlowingLogo(size: 52),
            const SizedBox(width: Insets.md),
            Flexible(
              child: Text(
                widget.appTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontFamily: Cinema.displayFamily,
                  fontFamilyFallback: Cinema.displayFallback,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Insets.xxl),
        Text(s.tr('login_welcome').toUpperCase(), style: Cinema.eyebrow(context)),
        const SizedBox(height: Insets.sm),
        Text(s.tr('login_headline'), style: theme.textTheme.displaySmall),
        const SizedBox(height: Insets.sm),
        Text(s.tr('app_tagline'), style: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant)),
      ],
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: NoemtTheme.overlayStyleFor(theme.brightness),
      child: Scaffold(
        body: Stack(
          children: [
            const Positioned.fill(child: _SpotlightBackdrop()),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final twoPane = constraints.maxWidth >= 840;
                  final wide = constraints.maxWidth >= 600;
                  final Widget content;
                  if (twoPane) {
                    content = Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: Insets.xxl * 2),
                            child: brand,
                          ),
                        ),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: _FormCard(child: form),
                        ),
                      ],
                    );
                  } else {
                    content = ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 440),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          brand,
                          const SizedBox(height: Insets.xxl),
                          if (wide) _FormCard(child: form) else form,
                        ],
                      ),
                    );
                  }
                  final hPad = wide ? Insets.xxl : Insets.lg + Insets.xs;
                  return SingleChildScrollView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.symmetric(horizontal: hPad, vertical: Insets.xl),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: constraints.maxHeight - Insets.xl * 2),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1040),
                          child: TweenAnimationBuilder<double>(
                            tween: Tween(begin: 0, end: 1),
                            duration: Motion.slow,
                            curve: Motion.emphasized,
                            builder: (context, t, child) => Opacity(
                              opacity: t,
                              child: Transform.translate(offset: Offset(0, 16 * (1 - t)), child: child),
                            ),
                            child: content,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Logo with a soft gold halo.
class _GlowingLogo extends StatelessWidget {
  const _GlowingLogo({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        boxShadow: [BoxShadow(color: Cinema.gold.withValues(alpha: 0.35), blurRadius: size * 0.6)],
      ),
      child: AppLogo(size: size),
    );
  }
}

/// Raised panel for the form on tablets.
class _FormCard extends StatelessWidget {
  const _FormCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: const BorderRadius.all(Radius.circular(Radii.xl)),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Padding(padding: const EdgeInsets.all(Insets.xl + Insets.xs), child: child),
    );
  }
}

/// A projector-like spotlight: a warm glow falling from the top corner.
class _SpotlightBackdrop extends StatelessWidget {
  const _SpotlightBackdrop();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.9, -1.05),
            radius: 1.25,
            colors: [
              Cinema.gold.withValues(alpha: isDark ? 0.22 : 0.26),
              Cinema.gold.withValues(alpha: isDark ? 0.05 : 0.06),
              Cinema.gold.withValues(alpha: 0),
            ],
            stops: const [0, 0.45, 1],
          ),
        ),
      ),
    );
  }
}
