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

/// Corner radii scale.
abstract final class Radii {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 28;

  static const BorderRadius xsAll = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));

  /// Poster / thumbnail corners: soft but not bubbly.
  static const double poster = 10;
  static const BorderRadius posterAll = BorderRadius.all(Radius.circular(poster));
  static const BorderRadius pillAll = BorderRadius.all(Radius.circular(999));
}

/// Motion tokens.
abstract final class Motion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 250);
  static const Duration slow = Duration(milliseconds: 400);
  static const Curve standard = Curves.easeOutCubic;
  static const Curve emphasized = Curves.easeOutQuint;
}

/// noTV Video's "screening room" identity: true-black stage, warm ink
/// surfaces, an amber/gold accent and a condensed display face.
abstract final class Cinema {
  // Dark: the stage.
  static const Color black = Color(0xFF000000);
  static const Color ink1 = Color(0xFF0D0D0F);
  static const Color ink2 = Color(0xFF16161A);
  static const Color ink3 = Color(0xFF202025);
  static const Color ink4 = Color(0xFF2B2B31);
  static const Color mist = Color(0xFFA9A6A0);

  // Light: warm projection-room paper.
  static const Color paper = Color(0xFFF6F3EE);
  static const Color paper1 = Color(0xFFFFFFFF);
  static const Color paper2 = Color(0xFFEDE8E0);
  static const Color paper3 = Color(0xFFE3DDD2);
  static const Color graphite = Color(0xFF17150F);
  static const Color dust = Color(0xFF6B655A);

  /// Signature accent. Gold on dark; a deeper amber on light (AA on white).
  static const Color gold = Color(0xFFF5B841);
  static const Color goldBright = Color(0xFFFFD27D);
  static const Color amber = Color(0xFF935C00);
  static const Color onGold = Color(0xFF1C1300);

  /// Condensed display face (system font on Android; falls back elsewhere).
  static const String displayFamily = 'sans-serif-condensed';
  static const List<String> displayFallback = ['Roboto'];

  /// Small uppercase label above headings ("CONTINUE WATCHING").
  static TextStyle eyebrow(BuildContext context, {Color? color}) {
    final theme = Theme.of(context);
    return (theme.textTheme.labelSmall ?? const TextStyle()).copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.6,
      height: 1.2,
      color: color ?? theme.colorScheme.primary,
    );
  }
}

class NoemtTheme {
  static const Color accent = Cinema.gold;
  static const Color accentLight = Cinema.amber;

  /// Colors used on top of video (always dark, independent of the app theme).
  static const Color videoBackground = Colors.black;
  static const Color onVideo = Colors.white;
  static const Color onVideoMuted = Color(0xB3FFFFFF);
  static const Color videoScrim = Color(0x8A000000);
  static const Color videoScrimStrong = Color(0xDE000000);
  static const Color videoTrack = Color(0x3DFFFFFF);
  static const Color videoBuffered = Color(0x8AFFFFFF);

  /// Progress on top of artwork: gold reads on any thumbnail.
  static const Color progressOnArt = Cinema.gold;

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

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final base = ColorScheme.fromSeed(seedColor: Cinema.gold, brightness: brightness);
    final scheme = base.copyWith(
      primary: isDark ? Cinema.gold : Cinema.amber,
      onPrimary: isDark ? Cinema.onGold : Colors.white,
      primaryContainer: isDark ? const Color(0xFF3A2A06) : const Color(0xFFFBE3B0),
      onPrimaryContainer: isDark ? Cinema.goldBright : const Color(0xFF3A2500),
      secondary: isDark ? Cinema.goldBright : const Color(0xFF6E4A08),
      surface: isDark ? Cinema.black : Cinema.paper,
      onSurface: isDark ? const Color(0xFFF4F1EC) : Cinema.graphite,
      onSurfaceVariant: isDark ? Cinema.mist : Cinema.dust,
      surfaceContainerLowest: isDark ? Cinema.black : Cinema.paper1,
      surfaceContainerLow: isDark ? Cinema.ink1 : Cinema.paper1,
      surfaceContainer: isDark ? Cinema.ink2 : Cinema.paper2,
      surfaceContainerHigh: isDark ? Cinema.ink3 : Cinema.paper2,
      surfaceContainerHighest: isDark ? Cinema.ink4 : Cinema.paper3,
      outline: isDark ? const Color(0xFF55534F) : const Color(0xFFB3AC9F),
      outlineVariant: isDark ? const Color(0xFF26262B) : const Color(0xFFDCD5C9),
      inverseSurface: isDark ? const Color(0xFFF4F1EC) : Cinema.graphite,
      onInverseSurface: isDark ? Cinema.graphite : const Color(0xFFF4F1EC),
      inversePrimary: isDark ? Cinema.amber : Cinema.gold,
      surfaceTint: Colors.transparent,
    );
    final scaffold = scheme.surface;
    final selectedTint = scheme.primary.withValues(alpha: isDark ? 0.18 : 0.14);

    final typography = Typography.material2021(platform: TargetPlatform.android);
    final baseText = isDark ? typography.white : typography.black;
    TextStyle? display(TextStyle? s, {double? size, double spacing = -0.3, FontWeight weight = FontWeight.w700}) =>
        s?.copyWith(
          fontFamily: Cinema.displayFamily,
          fontFamilyFallback: Cinema.displayFallback,
          fontSize: size,
          fontWeight: weight,
          letterSpacing: spacing,
          height: 1.1,
        );
    final text = baseText
        .copyWith(
          displaySmall: display(baseText.displaySmall, size: 34, spacing: -0.6),
          headlineLarge: display(baseText.headlineLarge, size: 30, spacing: -0.5),
          headlineMedium: display(baseText.headlineMedium, size: 26, spacing: -0.4),
          headlineSmall: display(baseText.headlineSmall, size: 22, spacing: -0.2),
          titleLarge: baseText.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
          titleMedium: baseText.titleMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.1),
          titleSmall: baseText.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          bodyMedium: baseText.bodyMedium?.copyWith(height: 1.4),
          labelLarge: baseText.labelLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: 0.2),
        )
        .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);

    const buttonShape = StadiumBorder();
    const buttonMin = Size(64, 48);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffold,
      canvasColor: scaffold,
      textTheme: text,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: scaffold,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: overlayStyleFor(brightness),
        titleTextStyle: text.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(borderRadius: Radii.lgAll),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: Insets.lg),
        minTileHeight: 56,
        shape: const RoundedRectangleBorder(borderRadius: Radii.mdAll),
        iconColor: scheme.onSurfaceVariant,
        selectedColor: scheme.primary,
        selectedTileColor: selectedTint,
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, thickness: 1, space: 1),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        modalBackgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.onSurfaceVariant.withValues(alpha: 0.45),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.xl))),
        clipBehavior: Clip.antiAlias,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(Radii.xl))),
        titleTextStyle: text.headlineSmall,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(color: scheme.onInverseSurface),
        actionTextColor: scheme.inversePrimary,
        shape: const RoundedRectangleBorder(borderRadius: Radii.mdAll),
        insetPadding: const EdgeInsets.fromLTRB(Insets.lg, 0, Insets.lg, Insets.md),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainer,
        contentPadding: const EdgeInsets.symmetric(horizontal: Insets.lg, vertical: 16),
        border: const OutlineInputBorder(borderRadius: Radii.lgAll, borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(
          borderRadius: Radii.lgAll,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        disabledBorder: const OutlineInputBorder(borderRadius: Radii.lgAll, borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: Radii.lgAll,
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: Radii.lgAll,
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
        floatingLabelStyle: WidgetStateTextStyle.resolveWith(
          (states) => TextStyle(
            color: states.contains(WidgetState.focused) ? scheme.primary : scheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        prefixIconColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.focused) ? scheme.primary : scheme.onSurfaceVariant,
        ),
        suffixIconColor: scheme.onSurfaceVariant,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: buttonMin,
          shape: buttonShape,
          textStyle: text.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: Insets.xl),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: buttonMin,
          shape: buttonShape,
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline.withValues(alpha: 0.6)),
          textStyle: text.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: Insets.xl),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(48, 48), shape: buttonShape, textStyle: text.labelLarge),
      ),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48))),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          side: BorderSide(color: scheme.outlineVariant),
          selectedBackgroundColor: scheme.primary,
          selectedForegroundColor: scheme.onPrimary,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide.none,
        backgroundColor: scheme.surfaceContainer,
        selectedColor: scheme.primary,
        secondarySelectedColor: scheme.primary,
        checkmarkColor: scheme.onPrimary,
        iconTheme: IconThemeData(color: scheme.onSurface, size: 18),
        labelStyle: text.labelLarge?.copyWith(color: scheme.onSurface),
        secondaryLabelStyle: text.labelLarge?.copyWith(color: scheme.onPrimary),
        padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: Insets.xs),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? scheme.onPrimary : scheme.onSurfaceVariant,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? scheme.primary : scheme.surfaceContainerHighest,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: scheme.primary,
        thumbColor: scheme.primary,
        overlayColor: scheme.primary.withValues(alpha: 0.18),
        inactiveTrackColor: scheme.onSurface.withValues(alpha: 0.16),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.primary.withValues(alpha: 0.16),
        circularTrackColor: Colors.transparent,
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
        labelStyle: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        unselectedLabelStyle: text.titleSmall?.copyWith(fontWeight: FontWeight.w500),
        overlayColor: WidgetStateProperty.all(scheme.primary.withValues(alpha: 0.08)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scaffold,
        indicatorColor: selectedTint,
        indicatorShape: const RoundedRectangleBorder(borderRadius: Radii.lgAll),
        selectedIconTheme: IconThemeData(color: scheme.primary),
        unselectedIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        selectedLabelTextStyle: text.labelMedium?.copyWith(fontWeight: FontWeight.w800, color: scheme.onSurface),
        unselectedLabelTextStyle: text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: Radii.mdAll),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(color: scheme.inverseSurface, borderRadius: Radii.smAll),
        textStyle: text.bodySmall?.copyWith(color: scheme.onInverseSurface),
      ),
    );
  }
}
