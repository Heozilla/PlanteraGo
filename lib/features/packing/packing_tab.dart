import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/theme/app_colors.dart';
import '../itinerary/trip_detail_controller.dart';
import 'packing_repository.dart';

/// "Đồ mang" tab: one checklist for the whole group. Editors add, tick and remove; viewers read.
class PackingTab extends ConsumerStatefulWidget {
  const PackingTab({super.key, required this.detail});

  final TripDetail detail;

  @override
  ConsumerState<PackingTab> createState() => _PackingTabState();
}

class _PackingTabState extends ConsumerState<PackingTab> {
  final _input = TextEditingController();
  bool _adding = false;

  String get _tripId => widget.detail.trip.id;
  bool get _canEdit => widget.detail.canEdit;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on ApiError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _add() async {
    final title = _input.text.trim();
    if (title.isEmpty || _adding) return;
    setState(() => _adding = true);
    try {
      await _run(() async {
        await ref.read(packingProvider(_tripId).notifier).add(title);
        _input.clear();
      });
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.detail.offline) {
      return const _Message(icon: Icons.cloud_off, text: 'Cần có mạng để xem đồ cần mang.');
    }
    final packing = ref.watch(packingProvider(_tripId));
    return switch (packing) {
      AsyncData(:final value) => _list(value),
      AsyncError() => _Message(
        icon: Icons.error_outline,
        text: 'Không tải được danh sách. Kéo xuống để thử lại.',
        onRefresh: () => ref.refresh(packingProvider(_tripId).future),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }

  Widget _list(List<PackingItem> items) {
    final done = items.where((i) => i.checked).length;
    return Column(
      children: [
        if (_canEdit)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('packing.input'),
                    controller: _input,
                    maxLength: 120,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _add(),
                    decoration: const InputDecoration(
                      hintText: 'Thêm món cần mang, ví dụ: sạc dự phòng',
                      counterText: '',
                      prefixIcon: Icon(Icons.luggage_outlined),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _input,
                  builder: (context, value, _) => IconButton.filled(
                    key: const Key('packing.add'),
                    tooltip: 'Thêm',
                    style: IconButton.styleFrom(
                      backgroundColor: AppColors.blue,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppColors.border,
                      disabledForegroundColor: AppColors.textMuted,
                    ),
                    onPressed: _adding || value.text.trim().isEmpty ? null : _add,
                    icon: const Icon(Icons.add),
                  ),
                ),
              ],
            ),
          ),
        if (items.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
            child: Row(
              children: [
                Text(
                  'Đã chuẩn bị $done/${items.length}',
                  key: const Key('packing.progress'),
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: done / items.length,
                      minHeight: 6,
                      backgroundColor: AppColors.border,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.read(packingProvider(_tripId).notifier).refresh(),
            child: items.isEmpty
                ? _Message(
                    icon: Icons.checklist,
                    text: _canEdit
                        ? 'Chưa có món nào. Thêm những thứ cả nhóm cần mang theo.'
                        : 'Chưa có món nào.',
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 32),
                    itemCount: items.length,
                    itemBuilder: (context, i) => _tile(items[i]),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _tile(PackingItem item) {
    final notifier = ref.read(packingProvider(_tripId).notifier);
    final tile = CheckboxListTile(
      key: Key('packing.item.${item.id}'),
      value: item.checked,
      controlAffinity: ListTileControlAffinity.leading,
      onChanged: _canEdit ? (_) => _run(() => notifier.toggle(item)) : null,
      title: Text(
        item.title,
        style: TextStyle(
          decoration: item.checked ? TextDecoration.lineThrough : null,
          color: item.checked ? AppColors.textSecondary : AppColors.textPrimary,
        ),
      ),
      subtitle: item.checked && item.checkedByName != null
          ? Text('${item.checkedByName} đã chuẩn bị', style: const TextStyle(fontSize: 12))
          : null,
      secondary: _canEdit
          ? IconButton(
              key: Key('packing.remove.${item.id}'),
              tooltip: 'Xoá',
              icon: const Icon(Icons.close, size: 20),
              onPressed: () => _run(() => notifier.remove(item)),
            )
          : null,
    );
    return tile;
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.onRefresh});

  final IconData icon;
  final String text;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final body = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(32),
      children: [
        const SizedBox(height: 40),
        Icon(icon, size: 40, color: AppColors.blue),
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textSecondary, height: 1.4),
        ),
      ],
    );
    return onRefresh == null ? body : RefreshIndicator(onRefresh: onRefresh!, child: body);
  }
}
