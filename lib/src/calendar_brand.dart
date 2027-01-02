import 'package:flutter/material.dart';

abstract final class NumberInboxCalendarBrand {
  static const displayName = 'NumberInbox Calendar';

  static const amber = Color(0xFFA4570A);
  static const lightTint = Color(0xFFFFF3DA);
  static const lightOnTint = Color(0xFF542A00);
  static const darkAccent = Color(0xFFFFC369);
  static const darkTint = Color(0xFF4C2F09);

  static const newEventGradient = LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: [Color(0xFF86430A), amber, Color(0xFFAB5D07)],
  );

  static (Color accent, Color tint) selectedTab(Brightness brightness) =>
      brightness == Brightness.dark
      ? (darkAccent, darkTint)
      : (amber, lightTint);

  /// Replace inherited brand roles while retaining the host's surfaces and
  /// semantic colors, including error and muted event states.
  static ThemeData theme(ThemeData base) {
    final (accent, tint) = selectedTab(base.brightness);
    final isDark = base.brightness == Brightness.dark;
    final onAccent = isDark ? darkTint : Colors.white;
    final onTint = isDark ? darkAccent : lightOnTint;
    final seed = ColorScheme.fromSeed(
      seedColor: amber,
      brightness: base.brightness,
    );
    final inputBorder =
        base.inputDecorationTheme.focusedBorder ??
        base.inputDecorationTheme.border ??
        const UnderlineInputBorder();

    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        primary: accent,
        onPrimary: onAccent,
        primaryContainer: tint,
        onPrimaryContainer: onTint,
        primaryFixed: seed.primaryFixed,
        primaryFixedDim: seed.primaryFixedDim,
        onPrimaryFixed: seed.onPrimaryFixed,
        onPrimaryFixedVariant: seed.onPrimaryFixedVariant,
        inversePrimary: seed.inversePrimary,
        secondary: accent,
        onSecondary: onAccent,
        secondaryContainer: tint,
        onSecondaryContainer: onTint,
        secondaryFixed: seed.secondaryFixed,
        secondaryFixedDim: seed.secondaryFixedDim,
        onSecondaryFixed: seed.onSecondaryFixed,
        onSecondaryFixedVariant: seed.onSecondaryFixedVariant,
        tertiary: accent,
        onTertiary: onAccent,
        tertiaryContainer: tint,
        onTertiaryContainer: onTint,
        tertiaryFixed: seed.tertiaryFixed,
        tertiaryFixedDim: seed.tertiaryFixedDim,
        onTertiaryFixed: seed.onTertiaryFixed,
        onTertiaryFixedVariant: seed.onTertiaryFixedVariant,
        surfaceTint: accent,
      ),
      hoverColor: accent.withValues(alpha: 0.08),
      floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(
        extendedSizeConstraints: const BoxConstraints.tightFor(height: 60),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        focusedBorder: inputBorder.copyWith(
          borderSide: inputBorder.borderSide.copyWith(color: accent, width: 2),
        ),
      ),
      textSelectionTheme: base.textSelectionTheme.copyWith(
        cursorColor: accent,
        selectionHandleColor: accent,
        selectionColor: tint,
      ),
    );
  }
}
