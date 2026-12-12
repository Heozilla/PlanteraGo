import 'package:material_ui/material_ui.dart';

/// Màu thương hiệu PlanteraGo — lấy từ logo (`design/source/logo_reference.webp`).
abstract final class AppColors {
  static const sky = Color(0xFF1AA6FF);
  static const blue = Color(0xFF0066FA);
  static const deep = Color(0xFF0044F2);

  /// Trùng với màu splash native (Android 12+ / iOS) để chuyển cảnh không giật.
  static const splash = blue;

  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [sky, blue, deep],
    stops: [0.0, 0.55, 1.0],
  );
}
