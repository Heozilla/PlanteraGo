import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/media/upload_image.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/primary_button.dart';
import '../itinerary/clock_time_field.dart';
import '../itinerary/item_tile.dart';
import '../itinerary/models.dart';
import '../itinerary/trip_detail_controller.dart';
import 'journal_repository.dart';

/// Opens the form to write a memory, or to edit [entry]. Returns true when saved.
Future<bool?> showJournalSheet(
  BuildContext context, {
  required TripDetail detail,
  JournalEntry? entry,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  // A swipe would close it without the "discard changes?" prompt that back/tap-outside get.
  enableDrag: false,
  builder: (_) => JournalSheet(detail: detail, entry: entry),
);

/// A photo in the form: already on the server (url) or just uploaded from this phone (path).
class _Photo {
  const _Photo({required this.key, this.url, this.path});

  final String key;
  final String? url;
  final String? path;
}

class JournalSheet extends ConsumerStatefulWidget {
  const JournalSheet({super.key, required this.detail, this.entry});

  final TripDetail detail;
  final JournalEntry? entry;

  @override
  ConsumerState<JournalSheet> createState() => JournalSheetState();
}

class JournalSheetState extends ConsumerState<JournalSheet> {
  final _text = TextEditingController();
  late DateTime _day;
  late ClockTime _time;
  String? _itemId;
  final _photos = <_Photo>[];
  int _uploading = 0;
  bool _busy = false;
  String? _error;
  late final String _initial;

  /// Photos uploaded while this form was open; whichever the saved post does not use are
  /// deleted when the form closes.
  final _uploaded = <String>[];
  bool _saved = false;
  late final ImageUploader _uploader = ref.read(imageUploaderProvider);

  List<DateTime> get _days => widget.detail.trip.days;

  String _snapshot() =>
      [_text.text, _day, _time, _itemId, for (final p in _photos) p.key].join('|');

  bool get _dirty => _snapshot() != _initial;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    if (entry != null) {
      _text.text = entry.text;
      _day = entry.day;
      _time = entry.memoryTime;
      _itemId = entry.itemId;
      for (var i = 0; i < entry.photoKeys.length; i++) {
        _photos.add(_Photo(key: entry.photoKeys[i], url: entry.photoUrls[i]));
      }
    } else {
      final today = ref.read(todayProvider);
      _day = _days.contains(today) ? today : _days.first;
      final now = vietnamClock();
      _time = ClockTime.hm(now.hour, now.minute);
    }
    _initial = _snapshot();
    _uploader; // read now: ref cannot be used from dispose()
  }

  @override
  void dispose() {
    final kept = _saved ? {for (final p in _photos) p.key} : const <String>{};
    _uploader.discard([
      for (final k in _uploaded)
        if (!kept.contains(k)) k,
    ]);
    _text.dispose();
    super.dispose();
  }

  Future<void> _addPhoto() async {
    FocusScope.of(context).unfocus();
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Chụp ảnh'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              key: const Key('journal.gallery'),
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Chọn từ thư viện'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final file = await pickPhoto(source: source);
    if (file == null || !mounted) return;
    setState(() {
      _uploading++;
      _error = null;
    });
    try {
      final key = await _uploader.upload(file, purpose: 'journal');
      if (!mounted) {
        // The sheet closed before dispose could see this upload.
        await _uploader.discard([key]);
        return;
      }
      _uploaded.add(key);
      setState(() => _photos.add(_Photo(key: key, path: file.path)));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _uploading--);
    }
  }

  Future<void> _save() async {
    if (_busy || _uploading > 0) return;
    final text = _text.text.trim();
    if (text.isEmpty && _photos.isEmpty) {
      setState(() => _error = 'Hãy viết vài dòng hoặc thêm ít nhất một ảnh');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final draft = JournalDraft(
      day: _day,
      memoryTime: _time,
      itemId: _itemId,
      text: text,
      photoKeys: [for (final p in _photos) p.key],
    );
    final navigator = Navigator.of(context);
    final controller = ref.read(journalProvider(widget.detail.trip.id).notifier);
    try {
      final entry = widget.entry;
      if (entry == null) {
        await controller.add(draft);
      } else {
        await controller.edit(entry, draft);
      }
      _saved = true;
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

  Future<void> _onPopBlocked() async {
    final navigator = Navigator.of(context);
    if (!_dirty) {
      navigator.pop();
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Bỏ bài viết?'),
        content: const Text('Những gì bạn vừa viết sẽ không được lưu.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Tiếp tục viết'),
          ),
          FilledButton(
            key: const Key('journal.discard'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Bỏ'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) navigator.pop();
  }

  Widget _photoTile(_Photo photo) {
    final image = photo.path != null
        ? Image.file(File(photo.path!), fit: BoxFit.cover)
        : CachedNetworkImage(imageUrl: photo.url!, fit: BoxFit.cover);
    return Stack(
      children: [
        Positioned.fill(
          child: ClipRRect(borderRadius: BorderRadius.circular(12), child: image),
        ),
        Positioned(
          top: 2,
          right: 2,
          child: IconButton.filled(
            tooltip: 'Bỏ ảnh',
            visualDensity: VisualDensity.compact,
            style: IconButton.styleFrom(backgroundColor: Colors.black54),
            onPressed: _busy ? null : () => setState(() => _photos.remove(photo)),
            icon: const Icon(Icons.close, size: 16, color: Colors.white),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.detail.itemsOn(_day);
    final itemIds = {for (final i in items) i.id};
    final canAddPhoto = _photos.length + _uploading < maxJournalPhotos && !_busy;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _onPopBlocked();
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.entry == null ? 'Viết nhật ký' : 'Sửa nhật ký',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<DateTime>(
                key: const Key('journal.day'),
                initialValue: _days.contains(_day) ? _day : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Ngày kỷ niệm',
                  prefixIcon: Icon(Icons.calendar_today_outlined),
                ),
                items: [
                  for (var i = 0; i < _days.length; i++)
                    DropdownMenuItem(value: _days[i], child: Text(dayLabel(i, _days[i]))),
                ],
                onChanged: _busy
                    ? null
                    : (day) => setState(() {
                        if (day == null) return;
                        _day = day;
                        if (!{for (final i in widget.detail.itemsOn(day)) i.id}.contains(_itemId)) {
                          _itemId = null;
                        }
                      }),
              ),
              const SizedBox(height: 12),
              ClockTimeField(
                key: const Key('journal.time'),
                label: 'Giờ kỷ niệm (giờ Việt Nam)',
                value: '$_time',
                onTap: _busy
                    ? null
                    : () async {
                        final picked = await pickClockTime(context, _time);
                        if (picked != null && mounted) setState(() => _time = picked);
                      },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                key: ValueKey('journal.item.$_day'),
                initialValue: itemIds.contains(_itemId) ? _itemId : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Gắn với địa điểm (không bắt buộc)',
                  prefixIcon: Icon(Icons.place_outlined),
                ),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Không gắn')),
                  for (final item in items)
                    DropdownMenuItem<String?>(
                      value: item.id,
                      child: Text(
                        '${item.startTime} · ${item.title}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _busy ? null : (id) => setState(() => _itemId = id),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('journal.text'),
                controller: _text,
                enabled: !_busy,
                minLines: 4,
                maxLines: 10,
                maxLength: 2000,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Hôm nay thế nào? Kể lại một kỷ niệm đáng nhớ…',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Ảnh (${_photos.length}/$maxJournalPhotos)',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              GridView.count(
                crossAxisCount: 3,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (final photo in _photos) _photoTile(photo),
                  for (var i = 0; i < _uploading; i++)
                    Container(
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Center(child: CircularProgressIndicator()),
                    ),
                  if (canAddPhoto)
                    InkWell(
                      key: const Key('journal.addPhoto'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: _addPhoto,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add_a_photo_outlined, color: AppColors.blue),
                            SizedBox(height: 4),
                            Text('Thêm ảnh', style: TextStyle(color: AppColors.blue)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 20),
              PrimaryButton(
                key: const Key('journal.save'),
                label: _uploading > 0 ? 'Đang tải ảnh…' : 'Lưu kỷ niệm',
                busy: _busy,
                onPressed: _uploading > 0 ? null : _save,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
