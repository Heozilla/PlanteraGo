import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/user_avatar.dart';
import '../provinces/provinces.dart';
import 'models.dart';

/// Cover photo, or the brand gradient when the trip has none.
class TripCover extends StatelessWidget {
  const TripCover({super.key, required this.url, this.height = 120, this.child});

  final String? url;
  final double height;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final photo = url;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (photo == null)
            DecoratedBox(
              key: const Key('trip.defaultCover'),
              decoration: const BoxDecoration(gradient: AppColors.brandGradient),
              child: Align(
                alignment: Alignment.bottomRight,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Icon(Icons.luggage, size: 40, color: Colors.white.withValues(alpha: 0.5)),
                ),
              ),
            )
          else
            CachedNetworkImage(
              imageUrl: photo,
              fit: BoxFit.cover,
              errorWidget: (context, url, error) =>
                  const DecoratedBox(decoration: BoxDecoration(gradient: AppColors.brandGradient)),
            ),
          ?child,
        ],
      ),
    );
  }
}

/// Small coloured label with the user's role in a trip.
class RoleBadge extends StatelessWidget {
  const RoleBadge(this.role, {super.key});

  final TripRole role;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (role) {
      TripRole.owner => (scheme.primary, scheme.onPrimary),
      TripRole.editor => (scheme.secondaryContainer, scheme.onSecondaryContainer),
      TripRole.viewer => (scheme.surfaceContainerHighest, scheme.onSurfaceVariant),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(20)),
      child: Text(
        role.label,
        style: TextStyle(color: foreground, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Overlapping member photos with "+N" for the rest.
class AvatarStack extends StatelessWidget {
  const AvatarStack({super.key, required this.avatars, required this.total, this.size = 26});

  final List<MemberAvatar> avatars;
  final int total;
  final double size;

  @override
  Widget build(BuildContext context) {
    final shown = avatars.take(4).toList();
    final extra = total - shown.length;
    final step = size * 0.7;
    final width = step * (shown.length - 1) + size + (extra > 0 ? step + 4 : 0);
    return SizedBox(
      width: width,
      height: size,
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * step,
              child: CircleAvatar(
                radius: size / 2,
                backgroundColor: Theme.of(context).colorScheme.surface,
                child: UserAvatar(
                  name: shown[i].displayName,
                  url: shown[i].avatarUrl,
                  radius: size / 2 - 1.5,
                ),
              ),
            ),
          if (extra > 0)
            Positioned(
              left: shown.length * step + 4,
              top: size / 2 - 9,
              child: Text('+$extra', style: Theme.of(context).textTheme.labelMedium),
            ),
        ],
      ),
    );
  }
}

class TripCard extends StatelessWidget {
  const TripCard({super.key, required this.trip, required this.onTap});

  final TripSummary trip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final province = kProvinceByCode[trip.provinceCode]?.shortName ?? trip.provinceCode;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TripCover(url: trip.coverUrl),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          trip.name,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      RoleBadge(trip.myRole),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      _Meta(icon: Icons.event, text: formatDateRange(trip.startDate, trip.endDate)),
                      _Meta(icon: Icons.place_outlined, text: province),
                    ],
                  ),
                  const SizedBox(height: 10),
                  AvatarStack(avatars: trip.memberAvatars, total: trip.memberCount),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Meta extends StatelessWidget {
  const _Meta({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(width: 4),
        Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
      ],
    );
  }
}
