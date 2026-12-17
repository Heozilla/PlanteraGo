import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';

import '../theme/app_colors.dart';

/// Scannable QR code rendered locally with `package:qr` inside a rounded white card.
class QrCodeView extends StatelessWidget {
  const QrCodeView({super.key, required this.data, this.size = 172});

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final qrCode = QrCode(
      payload: QrPayload.fromString(data),
      errorCorrectLevel: QrErrorCorrectLevel.medium,
    );
    final qrImage = QrImage(qrCode);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _QrPainter(data: data, image: qrImage),
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter({required this.data, required this.image});

  final String data;
  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    final count = image.moduleCount;
    final cell = size.width / count;
    final paint = Paint()
      ..color = AppColors.textPrimary
      ..isAntiAlias = false;
    for (var row = 0; row < count; row++) {
      for (var col = 0; col < count; col++) {
        if (!image.isDark(row, col)) continue;
        canvas.drawRect(
          Rect.fromLTRB(col * cell, row * cell, (col + 1) * cell, (row + 1) * cell),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => oldDelegate.data != data;
}
