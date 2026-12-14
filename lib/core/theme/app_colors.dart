import 'package:material_ui/material_ui.dart';

/// Màu thương hiệu PlanteraGo — lấy từ logo (`design/source/logo_reference.webp`).
abstract final class AppColors {
  static const sky = Color(0xFF1AA6FF);
  static const blue = Color(0xFF0066FA);
  static const deep = Color(0xFF0044F2);

  /// Trùng với màu splash native (Android 12+ / iOS) để chuyển cảnh không giật.
  static const splash = blue;

  static const canvas = Color(0xFFF6F9FC);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceSoft = Color(0xFFEEF5FF);
  static const accentOrange = Color(0xFFF97316);
  static const textPrimary = Color(0xFF0F172A);
  static const textSecondary = Color(0xFF475569);
  static const textMuted = Color(0xFF94A3B8);
  static const border = Color(0xFFE2E8F0);
  static const mapOcean = Color(0xFFEEF6FF);
  static const mapUnvisited = Color(0xFFDCE6F1);
  static const dangerBg = Color(0xFFFEF2F2);
  static const dangerBorder = Color(0xFFFECACA);

  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [sky, blue, deep],
    stops: [0.0, 0.55, 1.0],
  );

  static const cardShadows = [
    BoxShadow(color: Color(0x0D0F172A), blurRadius: 20, offset: Offset(0, 6)),
  ];

  static const primaryGlow = [
    BoxShadow(color: Color(0x330066FA), blurRadius: 14, offset: Offset(0, 6)),
  ];
}
