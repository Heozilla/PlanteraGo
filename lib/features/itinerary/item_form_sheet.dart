import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre_gl/maplibre_gl.dart' show LatLng;
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/primary_button.dart';
import '../places/place_preview.dart';
import '../places/place_search_sheet.dart';
import '../trips/models.dart';
import 'item_tile.dart';
import 'models.dart';
import 'trip_detail_controller.dart';

/// Add or edit an itinerary item, in a bottom sheet. Returns true when something was saved.
Future<bool?> showItemForm(
  BuildContext context, {
  required String tripId,
  required List<DateTime> days,
  required DateTime day,
  Item? item,
  Place? place,
  LatLng? near,
  String? provinceCode,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  // A swipe would close it without the "discard changes?" prompt that back/tap-outside get.
  enableDrag: false,
  builder: (context) => ItemFormSheet(
    tripId: tripId,
    days: days,
    day: day,
    item: item,
    place: place,
    near: near,
    provinceCode: provinceCode,
  ),
);

/// Read-only view of an item, for viewers and offline mode.
Future<void> showItemDetails(BuildContext context, Item item) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  // Scrolls: a long note plus the map can be taller than the sheet.
  builder: (context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(item.kind.icon, color: item.kind.color),
            const SizedBox(width: 8),
            Text(item.kind.label),
            const Spacer(),
            Text(
              item.endTime == null ? '${item.startTime}' : '${item.startTime} – ${item.endTime}',
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(item.title, style: Theme.of(context).textTheme.titleLarge),
        if (item.place != null) ...[
          const SizedBox(height: 8),
          Text(item.place!.name),
          if (item.place!.address != null) Text(item.place!.address!),
          const SizedBox(height: 8),
          PlacePreview(place: item.place!, height: 150),
        ],
        if (item.note != null && item.note!.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(item.note!),
        ],
        if (item.estCostVnd != null) ...[
          const SizedBox(height: 8),
          Text('Chi phí dự kiến: ${formatVnd(item.estCostVnd!)}'),
        ],
        const SizedBox(height: 8),
        Text('Thêm bởi ${item.createdByName}', style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  ),
);

class ItemFormSheet extends ConsumerStatefulWidget {
  const ItemFormSheet({
    super.key,
    required this.tripId,
    required this.days,
    required this.day,
    this.item,
    this.place,
    this.near,
    this.provinceCode,
  });

  final String tripId;
  final List<DateTime> days;
  final DateTime day;
  final Item? item;

  /// Pre-filled place for a new item (e.g. a pin dropped on the map).
  final Place? place;

  /// Biases place search (the trip's destination).
  final LatLng? near;

  /// Trip province code used to highlight and zoom the map when [near] is null.
  final String? provinceCode;

  @override
  ConsumerState<ItemFormSheet> createState() => ItemFormSheetState();
}

class ItemFormSheetState extends ConsumerState<ItemFormSheet> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _note = TextEditingController();
  final _cost = TextEditingController();
  late DateTime _day;
  ClockTime _start = ClockTime.hm(8, 0);
  ClockTime? _end;
  bool _timeTouched = false;
  ItemKind _kind = ItemKind.sightseeing;
  Place? _place;

  /// The item as last loaded from the server (its version is sent with the update).
  Item? _item;
  bool _busy = false;
  String? _error;

  /// The form as it opened, to ask before throwing away what the user typed.
  late final String _initial;

  String _snapshot() => [
    _title.text,
    _note.text,
    _cost.text,
    _day,
    _start,
    _end,
    _kind,
    _place?.name,
    _place?.lat,
    _place?.lng,
  ].join('|');

  bool get _dirty => _snapshot() != _initial;

  @override
  void initState() {
    super.initState();
    _day = widget.day;
    _place = widget.place;
    if (widget.item != null) {
      _fill(widget.item!);
    } else {
      _start = _suggestFor(_day);
    }
    _initial = _snapshot();
  }

  /// Back button or a tap outside the sheet: close straight away unless something was typed.
  Future<void> _onPopBlocked() async {
    final navigator = Navigator.of(context);
    if (!_dirty) {
      navigator.pop();
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bỏ thay đổi?'),
        content: const Text('Những gì bạn vừa nhập cho mục này sẽ không được lưu.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Tiếp tục sửa'),
          ),
          FilledButton(
            key: const Key('item.discard'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Bỏ'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) navigator.pop();
  }

  /// A new item starts after the day's last item (see [suggestedStart]).
  ClockTime _suggestFor(DateTime day) {
    final detail = ref.read(tripDetailProvider(widget.tripId)).value;
    return suggestedStart(detail?.itemsOn(day) ?? const []);
  }

  @override
  void dispose() {
    for (final c in [_title, _note, _cost]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(Item item) {
    _item = item;
    _title.text = item.title;
    _note.text = item.note ?? '';
    _cost.text = item.estCostVnd == null ? '' : formatVndDigits('${item.estCostVnd}');
    _day = item.day;
    _start = item.startTime;
    _end = item.endTime;
    _kind = item.kind;
    _place = item.place;
  }

  Future<void> _pickPlace() async {
    final current = _place;
    final near = widget.near ?? (current == null ? null : LatLng(current.lat, current.lng));
    final place = await showPlaceSearchSheet(
      context,
      near: near,
      provinceCode: widget.provinceCode,
    );
    if (place != null && mounted) {
      setState(() {
        _place = place;
        if (_title.text.trim().isEmpty) _title.text = place.name;
      });
    }
  }

  /// Used by the time pickers, and by tests.
  void setTimes(ClockTime start, ClockTime? end) => setState(() {
    _timeTouched = true;
    _start = start;
    _end = end;
  });

  Future<ClockTime?> _pickTime(ClockTime initial) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
      initialEntryMode: TimePickerEntryMode.input,
    );
    return picked == null ? null : ClockTime.hm(picked.hour, picked.minute);
  }

  ItemDraft _draft() => ItemDraft(
    day: _day,
    startTime: _start,
    endTime: _end,
    kind: _kind,
    title: _title.text.trim(),
    place: _place,
    note: _note.text.trim().isEmpty ? null : _note.text.trim(),
    estCostVnd: int.tryParse(_cost.text.replaceAll('.', '')),
  );

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    if (_end != null && _end!.compareTo(_start) < 0) {
      setState(() => _error = 'Giờ kết thúc không được trước giờ bắt đầu');
      return;
    }
    final navigator = Navigator.of(context);
    final controller = ref.read(tripDetailProvider(widget.tripId).notifier);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final item = _item;
      if (item == null) {
        await controller.createItem(_draft());
      } else {
        await controller.updateItem(item, _draft());
      }
      navigator.pop(true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e.code == 'version_conflict') {
        await _onConflict(e);
      } else {
        setState(() => _error = e.message);
      }
    }
  }

  Future<void> _onConflict(ApiError e) async {
    final mine = _draft();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Có người vừa sửa mục này'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Bản mới nhất sẽ được tải lại. Nội dung bạn vừa nhập (giữ chạm để sao chép):',
              ),
              const SizedBox(height: 8),
              SelectableText(
                [mine.title, if (mine.note != null) mine.note!].join('\n'),
                key: const Key('item.conflict.mine'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Clipboard.setData(
              ClipboardData(text: [mine.title, if (mine.note != null) mine.note!].join('\n')),
            ),
            child: const Text('Sao chép'),
          ),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tải lại')),
        ],
      ),
    );
    final current = e.extra?['current'];
    if (!mounted || current is! Map<String, dynamic>) return;
    final latest = Item.fromJson(current);
    ref.read(tripDetailProvider(widget.tripId).notifier).upsert(latest);
    setState(() => _fill(latest));
  }

  Future<void> _delete() async {
    final item = _item;
    if (item == null) return;
    final navigator = Navigator.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xoá mục này?'),
        content: Text('"${item.title}" sẽ bị xoá khỏi lịch trình của cả nhóm.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
          FilledButton(
            key: const Key('item.confirmDelete'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xoá'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await ref.read(tripDetailProvider(widget.tripId).notifier).deleteItem(item);
      navigator.pop(true);
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = _item != null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _onPopBlocked();
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  editing ? 'Sửa mục lịch trình' : 'Thêm mục lịch trình',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                FormErrorBanner(_error),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final kind in ItemKind.values)
                      ChoiceChip(
                        avatar: Icon(kind.icon, size: 18),
                        label: Text(kind.label),
                        selected: _kind == kind,
                        onSelected: _busy ? null : (_) => setState(() => _kind = kind),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                AppTextField(
                  key: const Key('item.title'),
                  controller: _title,
                  label: 'Tiêu đề',
                  icon: Icons.title,
                  maxLength: 120,
                  enabled: !_busy,
                  validator: (v) => (v ?? '').trim().isEmpty ? 'Vui lòng nhập tiêu đề' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<DateTime>(
                  initialValue: _day,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Ngày',
                    prefixIcon: Icon(Icons.event),
                    border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                  ),
                  items: [
                    for (var i = 0; i < widget.days.length; i++)
                      DropdownMenuItem(
                        value: widget.days[i],
                        child: Text(dayLabel(i, widget.days[i]), overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (d) => setState(() {
                          _day = d ?? _day;
                          if (_item == null && !_timeTouched) _start = _suggestFor(_day);
                        }),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _TimeField(
                        key: const Key('item.start'),
                        label: 'Bắt đầu',
                        value: '$_start',
                        onTap: _busy
                            ? null
                            : () async {
                                final t = await _pickTime(_start);
                                if (t != null) setTimes(t, _end);
                              },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _TimeField(
                        key: const Key('item.end'),
                        label: 'Kết thúc',
                        value: _end?.toString(),
                        onTap: _busy
                            ? null
                            : () async {
                                final t = await _pickTime(_end ?? _start);
                                if (t != null) setTimes(_start, t);
                              },
                        onClear: _end == null || _busy ? null : () => setTimes(_start, null),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_place == null)
                  OutlinedButton.icon(
                    key: const Key('item.place'),
                    onPressed: _busy ? null : _pickPlace,
                    icon: const Icon(Icons.add_location_alt_outlined),
                    label: const Text('Thêm địa điểm'),
                  ),
                if (_place != null) ...[
                  ListTile(
                    onTap: _busy ? null : _pickPlace,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.place_outlined),
                    title: Text(_place!.name),
                    subtitle: _place!.address == null ? null : Text(_place!.address!),
                    trailing: IconButton(
                      tooltip: 'Bỏ địa điểm',
                      onPressed: _busy ? null : () => setState(() => _place = null),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                  PlacePreview(
                    place: _place!,
                    provinceCode: widget.provinceCode,
                    onChanged: _busy ? null : (place) => setState(() => _place = place),
                  ),
                ],
                const SizedBox(height: 12),
                AppTextField(
                  key: const Key('item.note'),
                  controller: _note,
                  label: 'Ghi chú (không bắt buộc)',
                  icon: Icons.notes,
                  enabled: !_busy,
                ),
                const SizedBox(height: 12),
                AppTextField(
                  key: const Key('item.cost'),
                  controller: _cost,
                  label: 'Chi phí dự kiến, VND (không bắt buộc)',
                  icon: Icons.payments_outlined,
                  keyboardType: TextInputType.number,
                  inputFormatters: [VndInputFormatter()],
                  enabled: !_busy,
                ),
                const SizedBox(height: 20),
                PrimaryButton(
                  key: const Key('item.save'),
                  label: editing ? 'Lưu' : 'Thêm vào lịch trình',
                  busy: _busy,
                  onPressed: _save,
                ),
                if (editing) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    key: const Key('item.delete'),
                    style: TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    ),
                    onPressed: _busy ? null : _delete,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Xoá mục'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A time shown like a text field; tap to pick, optional clear button.
class _TimeField extends StatelessWidget {
  const _TimeField({super.key, required this.label, required this.value, this.onTap, this.onClear});

  final String label;
  final String? value;
  final VoidCallback? onTap;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: InputDecorator(
        isEmpty: value == null,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: const Icon(Icons.schedule),
          suffixIcon: onClear == null
              ? null
              : IconButton(
                  tooltip: 'Bỏ giờ kết thúc',
                  onPressed: onClear,
                  icon: const Icon(Icons.close),
                ),
          border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
        ),
        child: value == null ? null : Text(value!),
      ),
    );
  }
}
