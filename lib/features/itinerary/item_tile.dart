import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import 'models.dart';

String formatVnd(int amount) {
  final digits = amount.toString();
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write('.');
    out.write(digits[i]);
  }
  return '$out đ';
}

/// One timeline entry: time column, kind dot and line, card with title, place and note.
class ItemTile extends StatelessWidget {
  const ItemTile({
    super.key,
    required this.item,
    required this.overlaps,
    required this.isLast,
    this.onTap,
  });

  final Item item;
  final bool overlaps;
  final bool isLast;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final time = item.endTime == null ? '${item.startTime}' : '${item.startTime}\n${item.endTime}';
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 48,
            child: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Text(
                time,
                textAlign: TextAlign.right,
                style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          SizedBox(
            width: 36,
            child: Column(
              children: [
                const SizedBox(height: 10),
                CircleAvatar(
                  radius: 13,
                  backgroundColor: item.kind.color,
                  child: Icon(item.kind.icon, size: 15, color: Colors.white),
                ),
                if (!isLast)
                  Expanded(child: Container(width: 2, color: theme.colorScheme.outlineVariant)),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: Key('item.${item.id}'),
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: Text(item.title, style: theme.textTheme.titleSmall)),
                            if (overlaps)
                              Tooltip(
                                message: 'Trùng giờ với mục khác',
                                child: Icon(
                                  Icons.warning_amber_rounded,
                                  key: Key('item.overlap.${item.id}'),
                                  size: 18,
                                  color: theme.colorScheme.error,
                                ),
                              ),
                          ],
                        ),
                        if (item.place != null) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(
                                Icons.place_outlined,
                                size: 14,
                                color: theme.colorScheme.primary,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  item.place!.name,
                                  style: theme.textTheme.bodySmall,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (item.note != null && item.note!.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            item.note!,
                            style: theme.textTheme.bodySmall,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        if (item.estCostVnd != null) ...[
                          const SizedBox(height: 4),
                          Text(formatVnd(item.estCostVnd!), style: theme.textTheme.labelSmall),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Ngày 1 · T6 01/01".
String dayLabel(int index, DateTime day) {
  const weekdays = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
  return 'Ngày ${index + 1} · ${weekdays[day.weekday - 1]} ${two(day.day)}/${two(day.month)}';
}
