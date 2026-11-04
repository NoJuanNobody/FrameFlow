import 'package:flutter/material.dart';

/// Dark FrameFlow theme. Red accent from the FigCraft frames.
class FrameFlowTheme {
  static const background = Color(0xFF121214);
  static const card = Color(0xFF1E1E22);
  static const raised = Color(0xFF2A2A2E);
  static const thumb = Color(0xFF2E2E34);
  static const ink = Color(0xFFFFFFFF);
  static const muted = Color(0xFF8E8E96);
  static const dim = Color(0xFF6E6E76);
  static const line = Color(0xFF2C2C32);
  static const accent = Color(0xFFE5302A);
  static const track = Color(0xFF3A3A42);

  static ThemeData dark() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: background,
      colorScheme: const ColorScheme.dark(
        surface: background,
        primary: accent,
        onPrimary: ink,
        secondary: accent,
        onSurface: ink,
      ),
    );
    return base.copyWith(
      splashFactory: InkRipple.splashFactory,
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(ink),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return accent;
          return track;
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    );
  }
}
