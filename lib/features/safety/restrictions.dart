import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../itinerary/trip_cache.dart';
import '../itinerary/trip_detail_controller.dart';
import '../journal/journal_repository.dart';
import '../members/members_repository.dart';
import '../trips/trips_repository.dart';

/// A personal block spans trips. A ban removes membership in just one trip.
Future<void> changeRestriction(
  WidgetRef ref,
  String id, {
  required String? tripId,
  required bool ban,
  required bool remove,
}) async {
  final dio = ref.read(apiClientProvider);
  final container = ProviderScope.containerOf(ref.context, listen: false);
  final cache = ref.read(tripCacheProvider);
  final session = cache.session;
  final path = ban
      ? '/trips/$tripId/bans'
      : remove
      ? '/me/blocks'
      : '/trips/$tripId/blocks';
  await apiCall(() => remove ? dio.delete<void>('$path/$id') : dio.put<void>('$path/$id'));
  if (cache.session != session) return;
  container.invalidate(membersProvider);
  container.invalidate(tripsProvider);
  if (!ban) {
    container.invalidate(journalProvider);
    final purge = remove ? null : cache.removeWhere((_) => true);
    container.invalidate(tripDetailProvider);
    await purge;
  }
}

final _restrictionsProvider = FutureProvider.autoDispose.family<List<dynamic>, String?>((
  ref,
  tripId,
) async {
  final dio = ref.watch(apiClientProvider);
  final res = await apiCall(
    () => dio.get<List<dynamic>>(tripId == null ? '/me/blocks' : '/trips/$tripId/bans'),
  );
  return res.data!;
});

Future<void> showRestrictions(BuildContext context, {String? tripId}) async {
  final ban = tripId != null;
  final provider = _restrictionsProvider(tripId);
  String? busy;
  String? error;
  await showDialog<void>(
    context: context,
    builder: (context) => Consumer(
      builder: (context, ref, _) => StatefulBuilder(
        builder: (context, change) => AlertDialog(
          title: Text(ban ? 'Danh sách cấm tham gia' : 'Người đã chặn'),
          content: SizedBox(
            width: double.maxFinite,
            child: ref
                .watch(provider)
                .when(
                  data: (rows) => ListView(
                    shrinkWrap: true,
                    children: [
                      if (error != null)
                        Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      if (rows.isEmpty) Text(ban ? 'Chưa cấm ai tham gia.' : 'Bạn chưa chặn ai.'),
                      for (final row in rows)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(row['display_name'] as String),
                          trailing: TextButton(
                            onPressed: busy != null
                                ? null
                                : () async {
                                    change(() {
                                      busy = row['user_id'] as String;
                                      error = null;
                                    });
                                    try {
                                      await changeRestriction(
                                        ref,
                                        busy!,
                                        tripId: tripId,
                                        ban: ban,
                                        remove: true,
                                      );
                                      if (context.mounted) ref.invalidate(provider);
                                    } on ApiError catch (e) {
                                      error = e.message;
                                    } finally {
                                      if (context.mounted) change(() => busy = null);
                                    }
                                  },
                            child: Text(ban ? 'Bỏ cấm' : 'Bỏ chặn'),
                          ),
                        ),
                    ],
                  ),
                  loading: () => const LinearProgressIndicator(),
                  error: (_, _) => TextButton(
                    onPressed: () => ref.invalidate(provider),
                    child: const Text('Không tải được. Thử lại'),
                  ),
                ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Đóng'))],
        ),
      ),
    ),
  );
}
