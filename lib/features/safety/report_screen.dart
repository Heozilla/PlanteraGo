import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/widgets/primary_button.dart';
import '../expenses/expenses_repository.dart';
import '../itinerary/trip_detail_controller.dart';
import '../members/members_repository.dart';
import '../packing/packing_repository.dart';
import '../trips/trips_repository.dart';

const _reasons = {
  'harassment': 'Quấy rối hoặc bắt nạt',
  'hate': 'Thù ghét hoặc phân biệt đối xử',
  'sexual': 'Nội dung tình dục',
  'child_safety': 'Xâm hại trẻ em',
  'violence': 'Bạo lực hoặc đe doạ',
  'privacy': 'Xâm phạm quyền riêng tư',
  'spam': 'Spam, giả mạo hoặc lừa đảo',
  'copyright': 'Vi phạm bản quyền',
  'other': 'Lý do khác',
};

/// A trip report may point to one specific shared item. Invite reports never join the trip.
class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({
    super.key,
    required this.tripId,
    required this.title,
    this.kind = 'trip',
    this.targetId,
    this.photoKey,
    this.invite,
    this.detail,
  });

  final String tripId, title, kind;
  final String? targetId, photoKey;
  final InviteRef? invite;
  final TripDetail? detail;

  Future<void> open(BuildContext context) async {
    final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => this));
    if (sent == true && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('PlanteraGo đã nhận báo cáo của bạn.')));
    }
  }

  @override
  ConsumerState<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends ConsumerState<ReportScreen> {
  final _details = TextEditingController();
  String? _reason, _error, _item;
  late String _kind = widget.kind;
  bool _busy = false;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy || _reason == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final dio = ref.read(apiClientProvider);
    final invite = widget.invite;
    try {
      await apiCall(
        () => dio.post<void>(
          invite == null ? '/trips/${widget.tripId}/reports' : '/invites/report',
          data: {
            if (invite == null) ...{
              'kind': _kind,
              'target_id': _item ?? widget.targetId ?? widget.tripId,
              if (widget.photoKey != null) 'photo_key': widget.photoKey,
            } else ...{
              'trip_id': widget.tripId,
              ...invite.query,
            },
            'reason': _reason,
            'details': _details.text.trim(),
          },
        ),
      );
      if (mounted) Navigator.pop(context, true);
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
    final id = widget.tripId;
    final detail = widget.detail;
    final options = switch (_kind) {
      'item' => AsyncData({
        for (final i in detail!.items.values)
          i.id: '${formatDate(i.day)} · ${i.startTime} · ${i.title}',
      }),
      'expense' =>
        ref
            .watch(expensesProvider(id))
            .whenData(
              (v) => {for (final e in v.items) e.id: '${formatDate(e.spentOn)} · ${e.title}'},
            ),
      'packing' =>
        ref.watch(packingProvider(id)).whenData((v) => {for (final i in v) i.id: i.title}),
      _ => null,
    };
    final choices = options?.value;
    final selected = choices?.containsKey(_item) == true ? _item : null;
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(key: Key('report.back')),
        title: Text(widget.title),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Nhóm phụ trách của PlanteraGo sẽ xem xét báo cáo. Các thành viên trong chuyến đi không thấy người gửi.',
            ),
            if (detail != null) ...[
              const SizedBox(height: 20),
              _choice(
                'Nội dung',
                _kind,
                const {
                  'trip': 'Tên, ảnh bìa hoặc điểm đến',
                  'item': 'Lịch trình, ghi chú hoặc ghim',
                  'expense': 'Khoản chi',
                  'packing': 'Đồ cần mang',
                },
                (v) => setState(() {
                  _kind = v;
                  _item = null;
                }),
              ),
            ],
            if (options != null) ...[
              const SizedBox(height: 16),
              if (options.hasError)
                TextButton(
                  onPressed: () {
                    if (_kind == 'packing') ref.invalidate(packingProvider(id));
                    if (_kind == 'expense') ref.invalidate(expensesProvider(id));
                  },
                  child: const Text('Không tải được danh sách. Thử lại'),
                )
              else if (choices == null)
                const LinearProgressIndicator()
              else if (choices.isEmpty)
                const Text('Danh sách trống. Hãy chọn nội dung khác.')
              else
                _choice(
                  'Chọn mục cần báo cáo',
                  selected,
                  choices,
                  (v) => setState(() => _item = v),
                ),
            ],
            const SizedBox(height: 20),
            _choice('Lý do báo cáo', _reason, _reasons, (v) => setState(() => _reason = v)),
            const SizedBox(height: 16),
            TextField(
              key: const Key('report.details'),
              controller: _details,
              enabled: !_busy,
              maxLength: 500,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Mô tả thêm (tuỳ chọn)',
                alignLabelWithHint: true,
                hintText: 'Không gửi mật khẩu, mã mời hay thông tin riêng tư.',
                border: OutlineInputBorder(),
              ),
            ),
            FormErrorBanner(_error),
            const SizedBox(height: 12),
            PrimaryButton(
              key: const Key('report.send'),
              label: 'Gửi báo cáo',
              busy: _busy,
              onPressed:
                  _reason == null || (options != null && (selected == null || options.hasError))
                  ? null
                  : _send,
            ),
          ],
        ),
      ),
    );
  }

  Widget _choice(
    String label,
    String? value,
    Map<String, String> choices,
    ValueChanged<String> select,
  ) => DropdownButtonFormField<String>(
    key: ValueKey((label, value)),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    items: [
      for (final e in choices.entries)
        DropdownMenuItem(
          value: e.key,
          child: Text(e.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: _busy
        ? null
        : (v) {
            if (v != null) select(v);
          },
  );
}

/// Existing members can still submit reports if they defer the new terms.
Future<void> reportFromTerms(BuildContext context) async {
  final trip = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Chọn chuyến đi'),
      content: SizedBox(
        width: double.maxFinite,
        child: Consumer(
          builder: (context, ref, _) => ref
              .watch(tripsProvider)
              .when(
                data: (trips) => trips.isEmpty
                    ? const Text(
                        'Bạn chưa tham gia chuyến đi nào. Xem cách báo cáo qua email trong điều khoản.',
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final t in trips)
                            ListTile(
                              title: Text(t.name),
                              onTap: () => Navigator.pop(context, t.id),
                            ),
                        ],
                      ),
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => TextButton(
                  onPressed: () => ref.invalidate(tripsProvider),
                  child: const Text('Không tải được. Thử lại'),
                ),
              ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ'))],
    ),
  );
  if (trip != null && context.mounted) {
    await ReportScreen(tripId: trip, title: 'Báo cáo chuyến đi').open(context);
  }
}
