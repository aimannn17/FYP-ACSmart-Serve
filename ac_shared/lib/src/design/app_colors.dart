import 'package:flutter/material.dart';

/// The AC SMART SERVE colour palette (customer, technician and admin apps).
///
/// Use these through [AppPalette] (`context.palette`) inside widgets, so
/// light and dark mode both work. Use them directly only for colours that
/// are the same in both modes (status colours, brand colours).
class AppColors {
  AppColors._();

  // Brand
  static const Color navy = Color(0xFF142D4E);
  static const Color primary = Color(0xFF2678D8);
  static const Color lightBlue = Color(0xFFEAF3FF);
  static const Color background = Color(0xFFF6F8FB);

  // Feedback
  static const Color success = Color(0xFF16A36A);
  static const Color warning = Color(0xFFE99A24);
  static const Color danger = Color(0xFFD64545);
  static const Color info = primary;

  // Neutrals (light mode)
  static const Color surface = Colors.white;
  static const Color surfaceAlt = Color(0xFFF8FAFD);
  static const Color border = Color(0xFFE3E8F0);
  static const Color text = Color(0xFF16243A);
  static const Color textMuted = Color(0xFF64748B);

  // Dark mode
  static const Color darkBackground = Color(0xFF0B1422);
  static const Color darkSurface = Color(0xFF121F33);
  static const Color darkSurfaceAlt = Color(0xFF182840);
  static const Color darkBorder = Color(0xFF233653);
  static const Color darkText = Color(0xFFE6EDF7);
  static const Color darkTextMuted = Color(0xFF93A3BA);
  static const Color darkPrimary = Color(0xFF4A90E2);
  static const Color darkSidebar = Color(0xFF0E1B2E);

  // Status colours (same in light and dark mode)
  static const Color statusPending = warning;
  static const Color statusApproved = Color(0xFF0F8B8D);
  static const Color statusRejected = danger;
  static const Color statusAssigned = Color(0xFF5B5BD6);
  static const Color statusInProgress = primary;
  static const Color statusOnHold = Color(0xFFE46A2E);
  static const Color statusCompleted = success;
  static const Color statusCancelled = Color(0xFF8A94A6);
  static const Color statusRefunded = Color(0xFF8B5CF6);
}
