import 'package:flutter/services.dart';

/// Central haptic vocabulary so every interaction feels consistent.
class Haptics {
  Haptics._();

  /// Light tick for taps on panels and chips.
  static void tap() {
    HapticFeedback.selectionClick();
  }

  /// Firm press for primary controls such as the reactor core.
  static void press() {
    HapticFeedback.lightImpact();
  }

  /// Confirmation for long-presses and completed actions.
  static void confirm() {
    HapticFeedback.mediumImpact();
  }

  /// Strong pulse for warnings and faults.
  static void alert() {
    HapticFeedback.heavyImpact();
  }
}
