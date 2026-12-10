import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:noemt_m3e/noemt_m3e.dart';

/// Spacing scale (4 dp grid). Use these instead of ad-hoc paddings.
abstract final class Insets {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Corner radii from the M3E shape scale; pills for buttons and chips.
abstract final class Radii {
  static const double xs = M3eShape.extraSmall;
  static const double sm = M3eShape.small;
  static const double md = M3eShape.medium;
  static const double lg = M3eShape.large;
  static const double xl = M3eShape.extraLarge;

  static const BorderRadius xsAll = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));

  /// Thumbnail corners.
  static const double thumb = M3eShape.medium;
  static const BorderRadius thumbAll = BorderRadius.all(Radius.circular(thumb));
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(999));
}

/// Motion tokens. Motion only answers a touch.
abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 250);
  static const Duration slow = Duration(milliseconds: 400);
  static const Curve standard = M3eMotion.emphasized;
  static const Curve emphasized = M3eMotion.emphasized;
}

/// noTV Video's palette: neutral grounds, ink text and one teal accent.
/// Teal marks the selected tab, watch progress and time left; nothing else.
abstract final class Palette {
  static const Color tealLight = Color(0xFF00796B);
  static const Color tealDark = Color(0xFF4DB6AC);

  static const Color groundLight = Color(0xFFFFFFFF);
  static const Color panelLight = Color(0xFFF2F3F3);
  static const Color inkLight = Color(0xFF17191A);
  static const Color mutedLight = Color(0xFF5D6366);
  static const Color lineLight = Color(0xFFE4E6E7);

  static const Color groundDark = Color(0xFF1A1A1A);
  static const Color panelDark = Color(0xFF262626);
  static const Color inkDark = Color(0xFFEDEDED);
  static const Color mutedDark = Color(0xFFA6A6A6);
  static const Color lineDark = Color(0xFF333333);
}

class NoemtTheme {
  /// Colors used on top of video (always dark, independent of the app theme).
  static const Color videoBackground = Colors.black;
  static const Color onVideo = Colors.white;
  static const Color onVideoMuted = Color(0xB3FFFFFF);
  static const Color videoScrim = Color(0x8A000000);
  static const Color videoScrimStrong = Color(0xDE000000);
  static const Color videoTrack = Color(0x3DFFFFFF);
  static const Color videoBuffered = Color(0x8AFFFFFF);

  /// Track under the watch-progress bar on artwork.
  static const Color progressTrack = Color(0x66000000);

  /// Colors of segment markers (SponsorBlock categories).
  static Color segmentColor(String category) => switch (category) {
    'sponsor' => const Color(0xFF00C566),
    'selfpromo' => const Color(0xFFE5BF00),
    'intro' => const Color(0xFF00B0E8),
    'outro' => const Color(0xFF2F7DFF),
    'interaction' => const Color(0xFFC03CF0),
    'preview' => const Color(0xFF1C93D6),
    'filler' => const Color(0xFF8A4DFF),
    'music_offtopic' => const Color(0xFFFF9900),
    _ => const Color(0xFF9E9E9E),
  };

  /// App accent: the seed until the account has a theme.
  static const Color accentSeed = Palette.tealLight;

  static AccountTheme get _fallback => AccountTheme.fallback.copyWith(seed: accentSeed);

  /// Material 3 Expressive themes for the account theme (fallback: the teal accent).
  static ThemeData light([AccountTheme? t]) => NoemtM3e.theme(t ?? _fallback, Brightness.light);
  static ThemeData dark([AccountTheme? t]) => NoemtM3e.theme(t ?? _fallback, Brightness.dark);

  /// Status/navigation bar style for normal (non-video) screens.
  static SystemUiOverlayStyle overlayStyleFor(Brightness brightness) =>
      (brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      );
}
