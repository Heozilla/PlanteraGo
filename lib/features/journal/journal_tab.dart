import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/user_avatar.dart';
import '../itinerary/item_tile.dart';
import '../itinerary/trip_detail_controller.dart';
import '../safety/report_screen.dart';
import 'journal_repository.dart';
import 'journal_sheet.dart';

/// "Nhật ký" tab: the group's memories, day by day, with photos.
class JournalTab extends ConsumerWidget {
  const JournalTab({super.key, required this.detail});

  final TripDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (detail.offline) {
      return const _Message(icon: Icons.cloud_off, text: 'Cần có mạng để xem nhật ký.');
    }
    final tripId = detail.trip.id;
    return switch (ref.watch(journalProvider(tripId))) {
      AsyncData(:final value) => _content(context, ref, value),
      AsyncError() => _Message(
        icon: Icons.error_outline,
        text: 'Không tải được nhật ký. Kéo xuống để thử lại.',
        onRefresh: () => ref.refresh(journalProvider(tripId).future),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }

  Widget _content(BuildContext context, WidgetRef ref, List<JournalEntry> entries) {
    final tripId = detail.trip.id;
    Future<void> refresh() => ref.read(journalProvider(tripId).notifier).refresh();
    if (entries.isEmpty) {
      return _Message(
        icon: Icons.auto_stories_outlined,
        text: detail.canEdit
            ? 'Chưa có kỷ niệm nào. Ghi lại khoảnh khắc đáng nhớ: vài dòng cảm nghĩ, vài tấm ảnh '
                  'ở từng địa điểm.'
            : 'Chưa có kỷ niệm nào.',
        onRefresh: refresh,
      );
    }
    final start = detail.trip.startDate;
    final children = <Widget>[];
    DateTime? lastDay;
    for (final entry in entries) {
      if (entry.day != lastDay) {
        lastDay = entry.day;
        final index = entry.day.difference(start).inDays;
        children.add(
          Padding(
            padding: EdgeInsets.fromLTRB(4, children.isEmpty ? 0 : 14, 4, 8),
            child: Text(
              index >= 0 ? dayLabel(index, entry.day) : formatDate(entry.day),
              style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.textPrimary),
            ),
          ),
        );
      }
      children.add(_EntryCard(detail: detail, entry: entry));
      children.add(const SizedBox(height: 10));
    }
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(
        key: const Key('journal.list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
        children: children,
      ),
    );
  }
}

class _EntryCard extends ConsumerWidget {
  const _EntryCard({required this.detail, required this.entry});

  final TripDetail detail;
  final JournalEntry entry;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xoá bài nhật ký?'),
        content: const Text('Bài viết và ảnh của nó sẽ bị xoá với cả nhóm.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
          FilledButton(
            key: const Key('journal.confirmDelete'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xoá'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(journalProvider(detail.trip.id).notifier).remove(entry);
    } on ApiError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final canEdit = entry.mine && detail.canEdit;
    return Container(
      key: Key('journal.entry.${entry.id}'),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              UserAvatar(name: entry.authorName, radius: 16),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.authorName,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '${entry.memoryTime} · ${formatDate(entry.day)}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (canEdit || entry.canDelete || !entry.mine)
                PopupMenuButton<String>(
                  key: Key('journal.menu.${entry.id}'),
                  tooltip: 'Tuỳ chọn',
                  onSelected: (value) {
                    if (value == 'edit') {
                      showJournalSheet(context, detail: detail, entry: entry);
                    } else if (value == 'report') {
                      ReportScreen(
                        tripId: detail.trip.id,
                        kind: 'journal',
                        targetId: entry.id,
                        title: 'Báo cáo bài nhật ký',
                      ).open(context);
                    } else if (value == 'delete') {
                      _delete(context, ref);
                    }
                  },
                  itemBuilder: (context) => [
                    if (!entry.mine)
                      const PopupMenuItem(value: 'report', child: Text('Báo cáo nội dung')),
                    if (canEdit) const PopupMenuItem(value: 'edit', child: Text('Sửa')),
                    if (entry.canDelete) const PopupMenuItem(value: 'delete', child: Text('Xoá')),
                  ],
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (entry.placeName != null) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Icon(Icons.place_outlined, size: 16, color: AppColors.blue),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          entry.placeName!,
                          style: const TextStyle(
                            color: AppColors.blue,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],
                if (entry.text.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(entry.text, style: const TextStyle(height: 1.45)),
                ],
                if (entry.photoUrls.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _PhotoGrid(entry: entry, tripId: detail.trip.id),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PhotoGrid extends StatelessWidget {
  const _PhotoGrid({required this.entry, required this.tripId});

  final JournalEntry entry;
  final String tripId;
  List<String> get urls => entry.photoUrls;

  void _open(BuildContext context, int index) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PhotoViewerScreen(entry: entry, tripId: tripId, initialIndex: index),
    ),
  );

  Widget _tile(BuildContext context, int index) => GestureDetector(
    onTap: () => _open(context, index),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: CachedNetworkImage(
        imageUrl: urls[index],
        fit: BoxFit.cover,
        placeholder: (_, _) => const ColoredBox(color: AppColors.surfaceSoft),
        errorWidget: (_, _, _) => const ColoredBox(
          color: AppColors.surfaceSoft,
          child: Icon(Icons.broken_image_outlined, color: AppColors.textMuted),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (urls.length == 1) {
      return AspectRatio(aspectRatio: 4 / 3, child: _tile(context, 0));
    }
    return GridView.count(
      crossAxisCount: urls.length == 2 || urls.length == 4 ? 2 : 3,
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      children: [for (var i = 0; i < urls.length; i++) _tile(context, i)],
    );
  }
}

/// Full-screen photos: swipe between them, pinch to zoom.
class PhotoViewerScreen extends StatefulWidget {
  const PhotoViewerScreen({
    super.key,
    required this.entry,
    required this.tripId,
    this.initialIndex = 0,
  });

  final JournalEntry entry;
  final String tripId;
  final int initialIndex;

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  late final _controller = PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      actions: [
        if (!widget.entry.mine)
          IconButton(
            tooltip: 'Báo cáo ảnh',
            icon: const Icon(Icons.flag_outlined),
            onPressed: () => ReportScreen(
              tripId: widget.tripId,
              kind: 'journal',
              targetId: widget.entry.id,
              photoKey: widget.entry.photoKeys[_index],
              title: 'Báo cáo ảnh',
            ).open(context),
          ),
      ],
    ),
    body: PageView.builder(
      controller: _controller,
      onPageChanged: (i) => _index = i,
      itemCount: widget.entry.photoUrls.length,
      itemBuilder: (_, i) => InteractiveViewer(
        maxScale: 4,
        child: Center(
          child: CachedNetworkImage(imageUrl: widget.entry.photoUrls[i], fit: BoxFit.contain),
        ),
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.onRefresh});

  final IconData icon;
  final String text;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final body = LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 40, color: AppColors.blue),
                  const SizedBox(height: 12),
                  Text(
                    text,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textSecondary, height: 1.45),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final refresh = onRefresh;
    return refresh == null ? body : RefreshIndicator(onRefresh: refresh, child: body);
  }
}
