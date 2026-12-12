import 'package:material_ui/material_ui.dart';

import 'route_repository.dart';

/// "12,4 km · 38 phút" with the travel mode.
class RouteSummaryCard extends StatelessWidget {
  const RouteSummaryCard({super.key, required this.route, required this.mode});

  final RouteSummary route;
  final TravelMode mode;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(modeIcon(mode), size: 20, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Text(
              '${formatDistance(route.distanceM)} · ${formatDuration(route.durationS)}',
              key: const Key('route.summary'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ],
        ),
      ),
    );
  }
}

IconData modeIcon(TravelMode mode) => switch (mode) {
  TravelMode.twoWheeler => Icons.two_wheeler,
  TravelMode.drive => Icons.directions_car,
  TravelMode.walk => Icons.directions_walk,
};

/// Travel time between two timeline items: "🛵 5 phút · 1,2 km".
class LegRow extends StatelessWidget {
  const LegRow({super.key, required this.leg, required this.mode});

  final Leg leg;
  final TravelMode mode;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.only(left: 92, bottom: 8),
      child: Row(
        children: [
          Icon(modeIcon(mode), size: 14, color: style?.color),
          const SizedBox(width: 4),
          Text('${formatDuration(leg.durationS)} · ${formatDistance(leg.distanceM)}', style: style),
        ],
      ),
    );
  }
}
