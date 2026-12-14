import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/user_avatar.dart';
import '../provinces/provinces.dart';
import 'models.dart';

/// Cover photo, or the brand gradient when the trip has none.
class TripCover extends StatelessWidget {
  const TripCover({super.key, required this.url, this.height = 148, this.child});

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
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(
                    top: -24,
                    right: -24,
                    child: Container(
                      width: 112,
                      height: 112,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: -36,
                    left: -20,
                    child: Container(
                      width: 128,
                      height: 128,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Icon(
                        Icons.luggage,
                        size: 40,
                        color: Colors.white.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            CachedNetworkImage(
              imageUrl: photo,
              fit: BoxFit.cover,
              errorWidget: (context, url, error) =>
                  const DecoratedBox(decoration: BoxDecoration(gradient: AppColors.brandGradient)),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Color(0x550F172A)],
                stops: [0.45, 1.0],
              ),
            ),
          ),
          ?child,
        ],
      ),
    );
  }
}

/// Small coloured label with the user's role in a trip.
class RoleBadge extends StatelessWidget {
  const RoleBadge(this.role, {super.key, this.frosted = false});

  final TripRole role;
  final bool frosted;

  @override
  Widget build(BuildContext context) {
    final (background, foreground, borderColor) = frosted
        ? switch (role) {
            TripRole.owner => (
              AppColors.blue.withValues(alpha: 0.92),
              Colors.white,
              Colors.white.withValues(alpha: 0.35),
            ),
            TripRole.editor => (
              const Color(0xEBFFFFFF),
              AppColors.blue,
              Colors.white.withValues(alpha: 0.65),
            ),
            TripRole.viewer => (
              const Color(0xD90F172A),
              Colors.white,
              Colors.white.withValues(alpha: 0.25),
            ),
          }
        : switch (role) {
            TripRole.owner => (AppColors.blue, Colors.white, Colors.transparent),
            TripRole.editor => (AppColors.surfaceSoft, AppColors.blue, Colors.transparent),
            TripRole.viewer => (
              const Color(0xFFF1F5F9),
              AppColors.textSecondary,
              Colors.transparent,
            ),
          };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: frosted ? Border.all(color: borderColor) : null,
      ),
      child: Text(
        role.label,
        style: TextStyle(color: foreground, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Overlapping member photos with "+N" for the rest.
class AvatarStack extends StatelessWidget {
  const AvatarStack({super.key, required this.avatars, required this.total, this.size = 28});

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
                backgroundColor: AppColors.surface,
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
              child: Text(
                '+$extra',
                style: Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: AppColors.textSecondary, fontWeight: FontWeight.w700),
              ),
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
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.cardShadows,
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TripCover(
                url: trip.coverUrl,
                child: Stack(
                  children: [
                    Positioned(top: 12, right: 12, child: RoleBadge(trip.myRole, frosted: true)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      trip.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        _MetaPill(
                          icon: Icons.event_outlined,
                          text: formatDateRange(trip.startDate, trip.endDate),
                        ),
                        _MetaPill(icon: Icons.place_outlined, text: province),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: AvatarStack(avatars: trip.memberAvatars, total: trip.memberCount),
                        ),
                        Container(
                          width: 30,
                          height: 30,
                          decoration: const BoxDecoration(
                            color: AppColors.surfaceSoft,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.arrow_forward_rounded,
                            size: 16,
                            color: AppColors.blue,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.blue),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
