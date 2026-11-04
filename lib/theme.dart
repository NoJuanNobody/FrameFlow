import 'package:flutter/material.dart';

/// Black camera screen, white type, one red record control.
class FrameFlowTheme {
  static const background = Color(0xFF000000);
  static const preview = Color(0xFF2A2A2E);
  static const previewLabel = Color(0xFF55555C);
  static const ink = Color(0xFFFFFFFF);
  static const muted = Color(0xB3FFFFFF);
  static const record = Color(0xFFE5302A);
  static const libraryThumb = Color(0xFF6B6F7A);

  static ThemeData dark() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      colorScheme: const ColorScheme.dark(
        surface: background,
        primary: ink,
        onPrimary: background,
        secondary: record,
        onSurface: ink,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      iconTheme: const IconThemeData(color: ink),
      dividerColor: const Color(0xFF2A2A2A),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return background;
          return ink;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return ink;
          return const Color(0xFF3A3A3A);
        }),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0xFF161616),
        selectedColor: ink,
        disabledColor: const Color(0xFF161616),
        labelStyle: const TextStyle(color: ink, fontSize: 13),
        secondaryLabelStyle: const TextStyle(color: background, fontSize: 13),
        side: const BorderSide(color: Color(0xFF3A3A3A)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }
}
