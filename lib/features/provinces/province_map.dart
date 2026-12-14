import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import 'geo.dart';
import 'provinces.dart';
import 'visited_controller.dart';

/// The 34 provinces drawn offline. Visited ones are filled with the brand colour; tapping a
/// province (or the circle around Hoàng Sa / Trường Sa) reports its code.
class ProvinceMap extends StatelessWidget {
  const ProvinceMap({super.key, required this.shapes, required this.visited, this.onTap});

  final ProvinceShapes shapes;
  final Set<String> visited;
  final ValueChanged<String>? onTap;

  String? _hit(MapLayout layout, Offset local) {
    final point = layout.toMap(local);
    for (final entry in shapes.paths.entries) {
      if (entry.value.contains(point)) return entry.key;
    }
    for (final island in shapes.archipelagos) {
      final radius = (island.radius * layout.scale).clamp(16, 60) / layout.scale;
      if ((point - island.center).distance <= radius) return island.code;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final layout = MapLayout(shapes, size);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: onTap == null
              ? null
              : (details) {
                  final code = _hit(layout, details.localPosition);
                  if (code != null) onTap!(code);
                },
          child: Semantics(
            label: 'Bản đồ 34 tỉnh/thành, đã đến ${visited.length}',
            child: CustomPaint(
              size: size,
              painter: _ProvincePainter(
                shapes: shapes,
                layout: layout,
                visited: visited,
                visitedColor: AppColors.blue,
                otherColor: AppColors.mapUnvisited,
                borderColor: Colors.white,
                labelColor: scheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ProvincePainter extends CustomPainter {
  _ProvincePainter({
    required this.shapes,
    required this.layout,
    required this.visited,
    required this.visitedColor,
    required this.otherColor,
    required this.borderColor,
    required this.labelColor,
  });

  final ProvinceShapes shapes;
  final MapLayout layout;
  final Set<String> visited;
  final Color visitedColor;
  final Color otherColor;
  final Color borderColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final origin = layout.toScreen(Offset.zero);
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(layout.scale);
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8 / layout.scale
      ..color = borderColor;
    for (final entry in shapes.paths.entries) {
      final fill = Paint()..color = visited.contains(entry.key) ? visitedColor : otherColor;
      canvas.drawPath(entry.value, fill);
      canvas.drawPath(entry.value, border);
    }
    canvas.restore();

    for (final island in shapes.archipelagos) {
      final center = layout.toScreen(island.center);
      final radius = (island.radius * layout.scale).clamp(6.0, 40.0);
      final color = visited.contains(island.code) ? visitedColor : labelColor;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = color.withValues(alpha: 0.7),
      );
      final text = TextPainter(
        text: TextSpan(
          text: island.label,
          style: TextStyle(fontSize: (radius * 0.45).clamp(7.0, 12.0), color: color),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      // Keep the label inside the canvas: Trường Sa sits near the right edge.
      final left = (center.dx - text.width / 2)
          .clamp(0.0, math.max(0.0, size.width - text.width))
          .toDouble();
      text.paint(canvas, Offset(left, center.dy + radius + 2));
    }
  }

  @override
  bool shouldRepaint(_ProvincePainter old) =>
      old.visited != visited || old.layout.scale != layout.scale || old.shapes != shapes;
}

/// "Đã đến x/34".
class VisitedCounter extends ConsumerWidget {
  const VisitedCounter({super.key, this.style});

  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(visitedControllerProvider).value?.length ?? 0;
    return Text('Đã đến $count/${kProvinces.length}', style: style);
  }
}
