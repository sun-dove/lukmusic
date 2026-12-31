import 'package:flutter/material.dart';

import '../ui/video_theme.dart';
export '../ui/video_theme.dart' show IkThemeColors;

enum IkAccent { rose, aurora }

@immutable
class IkGlassTheme extends ThemeExtension<IkGlassTheme> {
  const IkGlassTheme({required this.brightness, this.accent = IkAccent.rose});

  final Brightness brightness;
  final IkAccent accent;
  bool get dark => brightness == Brightness.dark;
  Color get canvasBase =>
      dark ? const Color(0xff09090d) : const Color(0xfff3f4f8);
  Color get cardSurface => dark ? const Color(0xff16161b) : Colors.white;
  Color get groupSurface =>
      dark ? const Color(0xff23232a) : const Color(0xfff2f2f7);
  Color get thickGlass =>
      dark ? const Color(0xb816161c) : const Color(0xc2ffffff);
  Color get capsuleGlass =>
      dark ? const Color(0xad202026) : const Color(0xd1ffffff);
  Color get specularTop =>
      dark ? const Color(0x52ffffff) : const Color(0xf2ffffff);
  Color get specularEdge =>
      dark ? const Color(0x1cffffff) : const Color(0x140f172a);
  Color get hairline =>
      dark ? const Color(0x17ffffff) : const Color(0x293c3c43);
  double get noiseAlpha => dark ? .025 : .018;
  Color get accentPrimary => accent == IkAccent.aurora
      ? (dark ? const Color(0xff1bd6c4) : const Color(0xff009e8e))
      : (dark ? const Color(0xfffa2d48) : const Color(0xffe81e3e));
  BoxShadow get shadowAmbient => dark
      ? const BoxShadow(
          color: Color(0x75000000),
          blurRadius: 44,
          offset: Offset(0, 18),
        )
      : const BoxShadow(
          color: Color(0x1f0f172a),
          blurRadius: 36,
          offset: Offset(0, 14),
        );

  static IkGlassTheme of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<IkGlassTheme>() ??
        IkGlassTheme(brightness: theme.brightness);
  }

  static bool wallpaper(ThemeData theme) =>
      theme.extension<WindowsAppearanceTheme>()?.hasBackground == true ||
      theme.extension<IkThemeColors>()?.hasBackground == true;

  @override
  IkGlassTheme copyWith({Brightness? brightness, IkAccent? accent}) =>
      IkGlassTheme(
        brightness: brightness ?? this.brightness,
        accent: accent ?? this.accent,
      );

  @override
  IkGlassTheme lerp(IkGlassTheme? other, double t) =>
      t < .5 || other == null ? this : other;
}

abstract final class IkTheme {
  static const accent = Color(0xfffa2d48);
  static const navy = Color(0xff0b2a6b);
  static const icon = 'assets/branding/lukmusic/app-icon.png';

  static ThemeData mobileSettings(ThemeData base) {
    final buttons = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
      ),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.padded,
    );
    return base.copyWith(
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: base.outlinedButtonTheme.style?.merge(buttons) ?? buttons,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: base.filledButtonTheme.style?.merge(buttons) ?? buttons,
      ),
      textButtonTheme: TextButtonThemeData(
        style: buttons.copyWith(
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: base.elevatedButtonTheme.style?.merge(buttons) ?? buttons,
      ),
    );
  }

  static ThemeData from(ThemeData base, {bool desktop = false}) {
    final glass =
        base.extension<IkGlassTheme>()?.copyWith(brightness: base.brightness) ??
        IkGlassTheme(brightness: base.brightness);
    final surface = glass.cardSurface;
    final background = glass.canvasBase;
    final hasBackground = IkGlassTheme.wallpaper(base);
    final primary = glass.accentPrimary;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: primary,
          brightness: base.brightness,
        ).copyWith(
          surface: surface,
          primary: primary,
          onPrimary: glass.dark && glass.accent == IkAccent.aurora
              ? navy
              : Colors.white,
          outlineVariant: glass.hairline,
          surfaceContainer: glass.groupSurface,
        );
    final text = base.textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    final cardShape = ContinuousRectangleBorder(
      borderRadius: BorderRadius.circular(20),
    );
    return base.copyWith(
      colorScheme: scheme,
      scaffoldBackgroundColor: hasBackground ? Colors.transparent : background,
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(
          fontSize: desktop ? 30 : 34,
          height: desktop ? 36 / 30 : 40 / 34,
          fontWeight: FontWeight.w700,
          letterSpacing: -.5,
        ),
        titleLarge: text.titleLarge?.copyWith(
          fontSize: desktop ? 20 : 21,
          height: 26 / (desktop ? 20 : 21),
          fontWeight: FontWeight.w700,
          letterSpacing: -.25,
        ),
        titleMedium: text.titleMedium?.copyWith(
          fontSize: desktop ? 16 : 17,
          height: 22 / (desktop ? 16 : 17),
          fontWeight: FontWeight.w600,
          letterSpacing: -.35,
        ),
        titleSmall: text.titleSmall?.copyWith(
          fontSize: desktop ? 14 : 15.5,
          height: 20 / (desktop ? 14 : 15.5),
          fontWeight: FontWeight.w600,
          letterSpacing: -.2,
        ),
        bodySmall: text.bodySmall?.copyWith(
          fontSize: desktop ? 12.5 : 13,
          height: desktop ? 17 / 12.5 : 18 / 13,
          fontWeight: FontWeight.w400,
          color: scheme.onSurface.withValues(alpha: .62),
        ),
        bodyMedium: text.bodyMedium?.copyWith(
          fontSize: desktop ? 14 : 15.5,
          height: desktop ? 20 / 14 : 21 / 15.5,
        ),
        bodyLarge: text.bodyLarge?.copyWith(
          fontSize: desktop ? 14 : 15.5,
          height: desktop ? 20 / 14 : 21 / 15.5,
        ),
        labelSmall: text.labelSmall?.copyWith(
          fontSize: desktop ? 11.5 : 10.5,
          letterSpacing: .3,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      cardTheme: CardThemeData(
        color: hasBackground ? surface.withValues(alpha: .72) : surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: cardShape.copyWith(
          side: BorderSide(color: glass.specularEdge, width: .5),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: glass.hairline,
        thickness: .5,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: const StadiumBorder(),
          minimumSize: const Size(48, 46),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          minimumSize: const Size(48, 46),
          side: BorderSide(color: primary.withValues(alpha: .36), width: .5),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          minimumSize: const Size(48, 48),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        shape: cardShape,
        surfaceTintColor: Colors.transparent,
        constraints: const BoxConstraints(maxWidth: 520),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: glass.groupSurface,
        shape: cardShape,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: glass.groupSurface,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: glass.hairline),
        ),
      ),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: hasBackground ? Colors.transparent : background,
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: hasBackground
            ? surface.withValues(alpha: .86)
            : surface,
        indicatorColor: scheme.primaryContainer,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: hasBackground
            ? surface.withValues(alpha: .86)
            : surface,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: scheme.primary),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: scheme.primary,
        selectionColor: scheme.primary.withValues(alpha: .2),
        selectionHandleColor: scheme.primary,
      ),
      extensions: [
        ...base.extensions.values.where(
          (e) => e is! IkGlassTheme && e is! IkThemeColors,
        ),
        glass,
        IkThemeColors(
          background: background,
          surface: surface,
          hasBackground: hasBackground,
        ),
      ],
    );
  }
}
