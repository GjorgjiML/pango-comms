// Pango addition — Apache-2.0
import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

/// Colors and motion the review screens already use.
class Settings {
  static Color get attackColor => tacticalVioletTheme.destructive;
  static const Color defenderColor = Color(0xFF6BA6C9);
  static const Color allyInk = Color.fromARGB(255, 105, 240, 175);
  static const Color enemyInk = Color.fromARGB(255, 255, 82, 82);
  static const Curve easeOut = Cubic(0.23, 1, 0.32, 1);
  static const Color accentInk = Color(0xff8b5cf6);
  static const Color settingsNeutralAccent = Color(0xffa1a1aa);

  static const ShadColorScheme tacticalVioletTheme = ShadColorScheme(
    background: Color(0xff09090b),
    foreground: Color(0xfffafafa),
    card: Color(0xff18181b),
    cardForeground: Color(0xfffafafa),
    popover: Color(0xff18181b),
    popoverForeground: Color(0xfffafafa),
    secondary: Color(0xff27272a),
    secondaryForeground: Color(0xfffafafa),
    muted: Color(0xff27272a),
    mutedForeground: Color(0xffa1a1aa),
    accent: Color(0xff27272a),
    accentForeground: Color(0xfffafafa),
    border: Color(0xff27272a),
    input: Color(0xff3f3f46),
    primary: Color(0xff7c3aed),
    primaryForeground: Color(0xfff9fafb),
    ring: accentInk,
    selection: Color(0xff4c1d95),
    destructive: Color(0xffef4444),
    destructiveForeground: Color(0xfffafafa),
  );

  static final GlobalKey<ScaffoldMessengerState> messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  /// A raised chip or selected round.
  static BoxDecoration raisedSurface(double radius) => BoxDecoration(
        color: tacticalVioletTheme.secondary,
        borderRadius: BorderRadius.circular(radius),
      );

  static void showToast({
    required String message,
    required Color backgroundColor,
    Duration? autoCloseDuration = const Duration(seconds: 3),
    String? actionLabel,
    VoidCallback? onActionPressed,
  }) {
    final messenger = messengerKey.currentState;
    if (messenger == null) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: backgroundColor,
        duration: autoCloseDuration ?? const Duration(seconds: 3),
        action: actionLabel != null && onActionPressed != null
            ? SnackBarAction(
                label: actionLabel,
                textColor: Colors.white,
                onPressed: onActionPressed,
              )
            : null,
      ),
    );
  }
}
