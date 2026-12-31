import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/media/upload_image.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/primary_button.dart';
import '../itinerary/trip_cache.dart';
import '../itinerary/trip_detail_controller.dart';
import '../places/place_search_sheet.dart';
import '../provinces/provinces.dart';
import 'models.dart';
import 'province_picker.dart';
import 'trip_card.dart';
import 'trips_repository.dart';

/// A sanity cap only; the backend checks the same number.
const maxTripDays = 365;
const maxTripNameLength = 80;

/// The same rules as the backend (end not before start, at most [maxTripDays] days), plus:
/// the trip may not start before [earliest] (today for a new trip).
String? validateTripDates(DateTime? start, DateTime? end, {DateTime? earliest}) {
  if (start == null || end == null) return 'Vui lòng chọn ngày đi và ngày về';
  if (earliest != null && start.isBefore(earliest)) return 'Ngày đi không được ở trong quá khứ';
  if (end.isBefore(start)) return 'Ngày kết thúc không được trước ngày bắt đầu';
  if (tripDays(start, end) > maxTripDays) return 'Chuyến đi dài tối đa $maxTripDays ngày';
  return null;
}

/// Create a trip, or edit one when [tripId] is given (editors and owner only).
class TripFormScreen extends ConsumerStatefulWidget {
  const TripFormScreen({super.key, this.tripId});

  final String? tripId;

  @override
  ConsumerState<TripFormScreen> createState() => TripFormScreenState();
}

class TripFormScreenState extends ConsumerState<TripFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  String? _provinceCode;
  DateTime? _start;
  DateTime? _end;
  bool _submitted = false;

  /// The trip as last loaded (edit mode): its version is sent with the update.
  Trip? _original;
  String? _coverKey;
  XFile? _cover;
  bool _removeCover = false;
  Place? _destination;

  bool _busy = false;
  String? _error;

  bool get _editing => widget.tripId != null;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Used by the date picker, and by tests.
  void setDates(DateTime start, DateTime end) => setState(() {
    _start = start;
    _end = end;
  });

  void _fillFrom(Trip trip) {
    _original = trip;
    _name.text = trip.name;
    _provinceCode = trip.provinceCode;
    _start = trip.startDate;
    _end = trip.endDate;
    _coverKey = null;
    _cover = null;
    _removeCover = false;
    _destination = trip.destination;
  }

  /// Closing a picker would otherwise hand focus back to the name field and pop the keyboard.
  void _dropFocus() => FocusManager.instance.primaryFocus?.unfocus();

  Future<void> _pickDestination() async {
    _dropFocus();
    final place = await showPlaceSearchSheet(
      context,
      current: _destination,
      provinceCode: _provinceCode,
    );
    if (place != null && mounted) setState(() => _destination = place);
  }

  /// The first day the picker allows: today, or the trip's own start when editing a trip
  /// that has already begun (so it can still be edited).
  DateTime get _earliest {
    final now = ref.read(todayProvider);
    final today = DateTime(now.year, now.month, now.day);
    final start = _original?.startDate;
    return start != null && start.isBefore(today) ? start : today;
  }

  /// Two compact month calendars (arrows between months, tap the month to jump to a year):
  /// first the start day, then the end day. Easier for long trips than one long scrolling range.
  Future<void> _pickDates() async {
    _dropFocus();
    final earliest = _earliest;
    final today = ref.read(todayProvider);
    final last = DateTime(today.year + 3, 12, 31);
    DateTime within(DateTime? value, DateTime first, DateTime lastDay) =>
        value == null || value.isBefore(first)
        ? first
        : value.isAfter(lastDay)
        ? lastDay
        : value;

    final start = await showDatePicker(
      context: context,
      initialDate: within(_start, earliest, last),
      firstDate: earliest,
      lastDate: last,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      helpText: 'Chọn ngày đi',
      cancelText: 'Huỷ',
      confirmText: 'Tiếp',
    );
    if (start == null || !mounted) return;
    final endLast = start.add(const Duration(days: maxTripDays - 1));
    final end = await showDatePicker(
      context: context,
      initialDate: within(_end, start, endLast),
      firstDate: start,
      lastDate: endLast,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      helpText: 'Chọn ngày về',
      cancelText: 'Huỷ',
      confirmText: 'Xong',
    );
    if (end != null) setDates(start, end);
  }

  Future<void> _pickProvince() async {
    _dropFocus();
    final code = await showProvincePicker(context, selected: _provinceCode);
    if (code != null) setState(() => _provinceCode = code);
  }

  Future<void> _pickCover() async {
    _dropFocus();
    final file = await ref.read(galleryPickerProvider)();
    if (file == null || !mounted) return;
    setState(() {
      _cover = file;
      _coverKey = null;
      _removeCover = false;
      _error = null;
    });
  }

  Map<String, dynamic> _changes(Trip original) => {
    if (_name.text.trim() != original.name) 'name': _name.text.trim(),
    if (_provinceCode != original.provinceCode) 'province_code': _provinceCode,
    if (_start != original.startDate) 'start_date': apiDate(_start!),
    if (_end != original.endDate) 'end_date': apiDate(_end!),
    if (_coverKey != null) 'cover_key': _coverKey else if (_removeCover) 'cover_key': null,
    if (_destination?.googlePlaceId != original.destination?.googlePlaceId ||
        _destination?.lat != original.destination?.lat ||
        _destination?.lng != original.destination?.lng ||
        _destination?.name != original.destination?.name)
      'destination': _destination?.toInput(),
  };

  Future<void> _save({bool confirmDeleteItems = false}) async {
    setState(() => _submitted = true);
    final datesError = validateTripDates(_start, _end, earliest: _earliest);
    if (!_form.currentState!.validate() || _provinceCode == null || datesError != null) return;
    if (_busy) return;
    final router = GoRouter.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_cover != null) {
        _coverKey ??= await ref.read(imageUploaderProvider).upload(_cover!, purpose: 'trip_cover');
        if (!mounted) return;
      }
      final repo = ref.read(tripsRepositoryProvider);
      final Trip saved;
      final original = _original;
      if (original == null) {
        saved = await repo.create(
          TripDraft(
            name: _name.text.trim(),
            provinceCode: _provinceCode!,
            startDate: _start!,
            endDate: _end!,
            coverKey: _coverKey,
            destination: _destination,
          ),
        );
      } else {
        final changes = _changes(original);
        saved = changes.isEmpty
            ? original
            : await repo.update(
                original.id,
                version: original.version,
                changes: changes,
                confirmDeleteItems: confirmDeleteItems,
              );
        if (!mounted) return;
        ref.invalidate(tripProvider(original.id));
        ref.invalidate(tripDetailProvider(original.id));
      }
      if (!mounted) return;
      ref.invalidate(tripsProvider);
      router.go('/trips/${saved.id}');
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e.code == 'version_conflict') {
        await _onConflict(e);
      } else if (e.code == 'items_outside_range') {
        await _onShrink(e);
      } else {
        setState(() => _error = e.message);
      }
      return;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _onConflict(ApiError e) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Có người vừa sửa chuyến đi này'),
        content: const Text(
          'Chuyến đi đã được thay đổi trên máy khác. Tải bản mới nhất rồi sửa lại nếu cần.',
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tải lại')),
        ],
      ),
    );
    final current = e.extra?['current'];
    if (!mounted) return;
    if (current is Map<String, dynamic>) {
      setState(() => _fillFrom(Trip.fromJson(current)));
    } else {
      final trip = await ref.refresh(tripProvider(widget.tripId!).future);
      if (mounted) setState(() => _fillFrom(trip));
    }
  }

  Future<void> _onShrink(ApiError e) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xoá các mục ngoài ngày mới?'),
        content: Text('${e.message}. Các mục này sẽ bị xoá nếu bạn tiếp tục.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
          FilledButton(
            key: const Key('trip.confirmShrink'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xoá và lưu'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _save(confirmDeleteItems: true);
  }

  Future<void> _delete(Trip trip) async {
    final router = GoRouter.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xoá chuyến đi?'),
        content: Text(
          '"${trip.name}" sẽ bị xoá với mọi thành viên, kể cả lịch trình. Không thể hoàn tác.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
          FilledButton(
            key: const Key('trip.confirmDelete'),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xoá'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final cache = ref.read(tripCacheProvider);
      final session = cache.session;
      await ref.read(tripsRepositoryProvider).delete(trip.id);
      if (cache.session != session) return;
      await cache.remove(trip.id);
      if (!mounted) return;
      ref.invalidate(tripsProvider);
      router.go('/trips');
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_editing) return _scaffold('Tạo chuyến đi', null);
    final trip = ref.watch(tripProvider(widget.tripId!));
    return switch (trip) {
      AsyncData(value: final t) when !t.myRole.canEdit => Scaffold(
        appBar: AppBar(title: const Text('Sửa chuyến đi')),
        body: const Center(child: Text('Bạn chỉ có quyền xem chuyến đi này')),
      ),
      AsyncData(value: final t) => () {
        if (_original == null) _fillFrom(t);
        return _scaffold('Sửa chuyến đi', t);
      }(),
      AsyncError(:final error) => Scaffold(
        appBar: AppBar(title: const Text('Sửa chuyến đi')),
        body: Center(child: Text(error is ApiError ? error.message : 'Không tải được chuyến đi')),
      ),
      _ => const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }

  Widget _scaffold(String title, Trip? trip) {
    final theme = Theme.of(context);
    final province = _provinceCode == null ? null : kProvinceByCode[_provinceCode!];
    final datesError = _submitted ? validateTripDates(_start, _end, earliest: _earliest) : null;
    final hasCover = !_removeCover && (_cover != null || trip?.coverUrl != null);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                  boxShadow: AppColors.cardShadows,
                ),
                clipBehavior: Clip.antiAlias,
                child: _cover != null
                    ? SizedBox(
                        height: 172,
                        child: Image.file(File(_cover!.path), fit: BoxFit.cover),
                      )
                    : TripCover(url: _removeCover ? null : trip?.coverUrl, height: 172),
              ),
              const SizedBox(height: 6),
              Wrap(
                children: [
                  TextButton.icon(
                    onPressed: _busy ? null : _pickCover,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(hasCover ? 'Đổi ảnh bìa' : 'Thêm ảnh bìa'),
                  ),
                  if (hasCover)
                    TextButton.icon(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                              _removeCover = true;
                              _coverKey = null;
                              _cover = null;
                            }),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Gỡ ảnh'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              FormErrorBanner(_error),
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppColors.border),
                  boxShadow: AppColors.cardShadows,
                ),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AppTextField(
                      key: const Key('trip.name'),
                      controller: _name,
                      label: 'Tên chuyến đi',
                      icon: Icons.edit_outlined,
                      maxLength: maxTripNameLength,
                      enabled: !_busy,
                      validator: (value) =>
                          (value ?? '').trim().isEmpty ? 'Vui lòng nhập tên chuyến đi' : null,
                    ),
                    const SizedBox(height: 16),
                    _PickerField(
                      key: const Key('trip.province'),
                      icon: Icons.place_outlined,
                      label: 'Tỉnh/thành điểm đến',
                      value: province?.shortName,
                      error: _submitted && _provinceCode == null
                          ? 'Vui lòng chọn tỉnh/thành'
                          : null,
                      onTap: _busy ? null : _pickProvince,
                    ),
                    const SizedBox(height: 16),
                    _PickerField(
                      key: const Key('trip.dates'),
                      icon: Icons.date_range,
                      label: 'Ngày đi – ngày về',
                      value: _start != null && _end != null
                          ? '${formatDateRange(_start!, _end!)} · ${tripDays(_start!, _end!)} ngày'
                          : null,
                      error: datesError,
                      onTap: _busy ? null : _pickDates,
                    ),
                    const SizedBox(height: 16),
                    _PickerField(
                      key: const Key('trip.destination'),
                      icon: Icons.location_city_outlined,
                      label: 'Địa điểm cụ thể (không bắt buộc)',
                      value: _destination?.name,
                      error: null,
                      onTap: _busy ? null : _pickDestination,
                    ),
                    if (_destination != null)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _busy ? null : () => setState(() => _destination = null),
                          child: const Text('Bỏ địa điểm'),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              PrimaryButton(
                key: const Key('trip.save'),
                label: _editing ? 'Lưu thay đổi' : 'Tạo chuyến đi',
                busy: _busy,
                onPressed: _save,
              ),
              if (trip != null && trip.myRole.isOwner) ...[
                const SizedBox(height: 16),
                TextButton.icon(
                  key: const Key('trip.delete'),
                  style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                  onPressed: _busy ? null : () => _delete(trip),
                  icon: const Icon(Icons.delete_forever_outlined),
                  label: const Text('Xoá chuyến đi'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Looks like a text field; opens a picker when tapped.
class _PickerField extends StatelessWidget {
  const _PickerField({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.error,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String? value;
  final String? error;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: InputDecorator(
        isEmpty: value == null,
        decoration: InputDecoration(
          labelText: label,
          errorText: error,
          prefixIcon: Icon(icon, color: AppColors.textSecondary),
          suffixIcon: const Icon(Icons.expand_more, color: AppColors.textSecondary),
        ),
        child: value == null ? null : Text(value!),
      ),
    );
  }
}
