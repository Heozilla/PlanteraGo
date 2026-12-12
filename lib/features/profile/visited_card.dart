import 'package:material_ui/material_ui.dart';

/// Slot for the 34-province map on the "Tôi" tab; the map itself arrives in Task 16.
class VisitedProvincesCard extends StatelessWidget {
  const VisitedProvincesCard({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.map_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text('Tỉnh/thành đã đến', style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 8),
            const Text('Bản đồ 34 tỉnh/thành bạn đã đặt chân đến sẽ hiện ở đây.'),
          ],
        ),
      ),
    );
  }
}
