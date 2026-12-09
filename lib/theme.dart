import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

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

/// Corner radii: 8 for artwork and fields, 12 for sheets and dialogs, pills
/// for buttons and chips.
abstract final class Radii {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 8;
  static const double lg = 12;
  static const double xl = 12;

  static const BorderRadius xsAll = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));

  /// Thumbnail corners.
  static const double thumb = 8;
  static const BorderRadius thumbAll = BorderRadius.all(Radius.circular(thumb));
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(999));
}

/// Motion tokens. Motion only answers a touch.
abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 250);
  static const Duration slow = Duration(milliseconds: 400);
  static const Curve standard = Curves.easeOutCubic;
  static const Curve emphasized = Curves.easeOutQuint;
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

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  /// Status/navigation bar style for normal (non-video) screens.
  static SystemUiOverlayStyle overlayStyleFor(Brightness brightness) =>
      (brightness == Brightness.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
      );

  static ColorScheme _scheme(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return const ColorScheme(
        brightness: Brightness.dark,
        primary: Palette.tealDark,
        onPrimary: Color(0xFF0E1A19),
        primaryContainer: Color(0xFF1F3B38),
        onPrimaryContainer: Color(0xFFCDEAE6),
        secondary: Palette.tealDark,
        onSecondary: Color(0xFF0E1A19),
        secondaryContainer: Color(0xFF1F3B38),
        onSecondaryContainer: Color(0xFFCDEAE6),
        tertiary: Palette.tealDark,
        onTertiary: Color(0xFF0E1A19),
        error: Color(0xFFF2B8B5),
        onError: Color(0xFF3B0A08),
        errorContainer: Color(0xFF4A1C1A),
        onErrorContainer: Color(0xFFFFDAD6),
        surface: Palette.groundDark,
        onSurface: Palette.inkDark,
        onSurfaceVariant: Palette.mutedDark,
        surfaceDim: Color(0xFF151515),
        surfaceBright: Color(0xFF333333),
        surfaceContainerLowest: Color(0xFF151515),
        surfaceContainerLow: Color(0xFF202020),
        surfaceContainer: Palette.panelDark,
        surfaceContainerHigh: Color(0xFF2C2C2C),
        surfaceContainerHighest: Color(0xFF333333),
        outline: Color(0xFF6B6B6B),
        outlineVariant: Palette.lineDark,
        shadow: Colors.black,
        scrim: Colors.black,
        inverseSurface: Palette.inkDark,
        onInverseSurface: Palette.groundDark,
        inversePrimary: Palette.tealLight,
        surfaceTint: Colors.transparent,
      );
    }
    return const ColorScheme(
      brightness: Brightness.light,
      primary: Palette.tealLight,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFD5EEEA),
      onPrimaryContainer: Color(0xFF00382F),
      secondary: Palette.tealLight,
      onSecondary: Colors.white,
      secondaryContainer: Color(0xFFD5EEEA),
      onSecondaryContainer: Color(0xFF00382F),
      tertiary: Palette.tealLight,
      onTertiary: Colors.white,
      error: Color(0xFFB3261E),
      onError: Colors.white,
      errorContainer: Color(0xFFFCE4E2),
      onErrorContainer: Color(0xFF5F1410),
      surface: Palette.groundLight,
      onSurface: Palette.inkLight,
      onSurfaceVariant: Palette.mutedLight,
      surfaceDim: Color(0xFFE9EBEB),
      surfaceBright: Colors.white,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Colors.white,
      surfaceContainer: Palette.panelLight,
      surfaceContainerHigh: Color(0xFFECEDED),
      surfaceContainerHighest: Color(0xFFE6E8E8),
      outline: Color(0xFF8C9295),
      outlineVariant: Palette.lineLight,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: Color(0xFF2A2D2E),
      onInverseSurface: Color(0xFFF2F3F3),
      inversePrimary: Palette.tealDark,
      surfaceTint: Colors.transparent,
    );
  }

  /// One family (the platform font), a modest scale and friendly weights.
  static TextTheme _text(ColorScheme scheme) {
    TextStyle t(double size, FontWeight w, double height) =>
        TextStyle(fontSize: size, fontWeight: w, height: height, letterSpacing: 0);
    // Platform family and baseline from Material typography (Roboto on
    // Android, the system font on iOS), then our sizes and weights.
    final typography = Typography.material2021(platform: defaultTargetPlatform);
    final base = scheme.brightness == Brightness.dark ? typography.white : typography.black;
    return base.merge(TextTheme(
      displayLarge: t(34, FontWeight.w600, 1.2),
      displayMedium: t(30, FontWeight.w600, 1.2),
      displaySmall: t(28, FontWeight.w600, 1.2),
      headlineLarge: t(28, FontWeight.w600, 1.2),
      headlineMedium: t(24, FontWeight.w600, 1.25),
      headlineSmall: t(20, FontWeight.w600, 1.3),
      titleLarge: t(20, FontWeight.w600, 1.3),
      titleMedium: t(16, FontWeight.w600, 1.35),
      titleSmall: t(14, FontWeight.w500, 1.35),
      bodyLarge: t(16, FontWeight.w400, 1.45),
      bodyMedium: t(14, FontWeight.w400, 1.45),
      bodySmall: t(12, FontWeight.w400, 1.4),
      labelLarge: t(14, FontWeight.w600, 1.2),
      labelMedium: t(12, FontWeight.w500, 1.2),
      labelSmall: t(11, FontWeight.w500, 1.2),
    )).apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
  }

  static ThemeData _build(Brightness brightness) {
    final scheme = _scheme(brightness);
    final text = _text(scheme);
    final ground = scheme.surface;
    const pill = StadiumBorder();
    const buttonMin = Size(64, 48);
    final pressed = scheme.onSurface.withValues(alpha: 0.08);

    OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
      borderRadius: Radii.smAll,
      borderSide: BorderSide(color: color, width: width),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: ground,
      canvasColor: ground,
      textTheme: text,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: InkRipple.splashFactory,
      highlightColor: pressed,
      splashColor: pressed,
      hoverColor: scheme.onSurface.withValues(alpha: 0.04),
      focusColor: scheme.onSurface.withValues(alpha: 0.10),
      iconTheme: IconThemeData(color: scheme.onSurface, size: 24),
      appBarTheme: AppBarTheme(
        backgroundColor: ground,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: overlayStyleFor(brightness),
        titleTextStyle: text.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainer,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(borderRadius: Radii.lgAll),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: Insets.lg),
        minTileHeight: 56,
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        titleTextStyle: text.bodyLarge,
        subtitleTextStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        selectedColor: scheme.primary,
        selectedTileColor: scheme.surfaceContainer,
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        modalBackgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: true,
        dragHandleColor: scheme.outline,
        dragHandleSize: const Size(36, 4),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl))),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: Radii.lgAll),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        iconColor: scheme.onSurfaceVariant,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(color: scheme.onInverseSurface),
        actionTextColor: scheme.inversePrimary,
        shape: const RoundedRectangleBorder(borderRadius: Radii.smAll),
        insetPadding: const EdgeInsets.fromLTRB(Insets.lg, 0, Insets.lg, Insets.md),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainer,
        contentPadding: const EdgeInsets.symmetric(horizontal: Insets.lg, vertical: 14),
        border: field(Colors.transparent),
        enabledBorder: field(Colors.transparent),
        disabledBorder: field(Colors.transparent),
        focusedBorder: field(scheme.primary, 1.5),
        errorBorder: field(scheme.error),
        focusedErrorBorder: field(scheme.error, 1.5),
        labelStyle: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
        floatingLabelStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        hintStyle: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
        prefixIconColor: scheme.onSurfaceVariant,
        suffixIconColor: scheme.onSurfaceVariant,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonMin,
          shape: pill,
          elevation: 0,
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          disabledBackgroundColor: scheme.onSurface.withValues(alpha: 0.10),
          disabledForegroundColor: scheme.onSurface.withValues(alpha: 0.40),
          textStyle: text.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: Insets.xl),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonMin,
          shape: pill,
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outlineVariant),
          textStyle: text.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: Insets.xl),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: pill,
          foregroundColor: scheme.primary,
          textStyle: text.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: scheme.onSurface),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          side: BorderSide(color: scheme.outlineVariant),
          foregroundColor: scheme.onSurface,
          selectedBackgroundColor: scheme.primaryContainer,
          selectedForegroundColor: scheme.onPrimaryContainer,
          textStyle: text.labelLarge,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: pill,
        side: BorderSide(color: scheme.outlineVariant),
        backgroundColor: Colors.transparent,
        selectedColor: scheme.primaryContainer,
        secondarySelectedColor: scheme.primaryContainer,
        checkmarkColor: scheme.onPrimaryContainer,
        iconTheme: IconThemeData(color: scheme.onSurface, size: 18),
        labelStyle: text.labelLarge?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w500),
        secondaryLabelStyle: text.labelLarge?.copyWith(color: scheme.onPrimaryContainer),
        padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: Insets.xs),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? scheme.onPrimary : scheme.outline,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? scheme.primary : scheme.surfaceContainerHighest,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.transparent : scheme.outline,
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: scheme.primary,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.14),
        inactiveTrackColor: scheme.onSurface.withValues(alpha: 0.16),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.primary.withValues(alpha: 0.16),
        circularTrackColor: Colors.transparent,
        linearMinHeight: 3,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: scheme.onSurface,
        unselectedLabelColor: scheme.onSurfaceVariant,
        indicator: UnderlineTabIndicator(
          borderSide: BorderSide(color: scheme.primary, width: 3),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
        ),
        indicatorSize: TabBarIndicatorSize.label,
        dividerColor: scheme.outlineVariant,
        labelStyle: text.titleMedium,
        unselectedLabelStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w500),
        overlayColor: WidgetStateProperty.all(pressed),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 2,
        shape: const RoundedRectangleBorder(borderRadius: Radii.smAll),
        textStyle: text.bodyLarge,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: Radii.xsAll),
        textStyle: text.bodySmall?.copyWith(color: scheme.onInverseSurface),
      ),
    );
  }
}
