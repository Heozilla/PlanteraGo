import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../itinerary/trip_detail_controller.dart';

/// One thing to bring, shared by the trip's members.
class PackingItem {
  const PackingItem({
    required this.id,
    required this.title,
    required this.checked,
    required this.checkedByName,
  });

  final String id;
  final String title;
  final bool checked;
  final String? checkedByName;

  factory PackingItem.fromJson(Map<String, dynamic> json) => PackingItem(
    id: json['id'] as String,
    title: json['title'] as String,
    checked: json['checked'] as bool,
    checkedByName: json['checked_by_name'] as String?,
  );
}

/// `/trips/{id}/packing`. Every method throws [ApiError].
class PackingRepository {
  PackingRepository(this._dio);

  final Dio _dio;

  Future<List<PackingItem>> list(String tripId) => apiCall(() async {
    final response = await _dio.get<List<dynamic>>('/trips/$tripId/packing');
    return [for (final row in response.data!) PackingItem.fromJson(row as Map<String, dynamic>)];
  });

  Future<PackingItem> add(String tripId, String title) => apiCall(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/trips/$tripId/packing',
      data: {'title': title},
    );
    return PackingItem.fromJson(response.data!);
  });

  Future<PackingItem> setChecked(String tripId, String id, bool checked) => apiCall(() async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/trips/$tripId/packing/$id',
      data: {'checked': checked},
    );
    return PackingItem.fromJson(response.data!);
  });

  Future<void> remove(String tripId, String id) =>
      apiCall(() => _dio.delete<void>('/trips/$tripId/packing/$id'));
}

final packingRepositoryProvider = Provider<PackingRepository>(
  (ref) => PackingRepository(ref.watch(apiClientProvider)),
);

/// A trip's packing list, in the order items were added.
class PackingController extends AsyncNotifier<List<PackingItem>> {
  PackingController(this.tripId);

  final String tripId;

  PackingRepository get _repo => ref.read(packingRepositoryProvider);

  @override
  Future<List<PackingItem>> build() {
    ref.listen<int?>(tripDetailProvider(tripId).select((s) => s.value?.packingRevision), (
      previous,
      next,
    ) {
      if (previous != null && next != null && next > previous) {
        unawaited(_silentRefresh());
      }
    });
    return ref.watch(packingRepositoryProvider).list(tripId);
  }

  Future<void> _silentRefresh() async {
    try {
      await refresh();
    } on Object {
      // Ignore transient network errors during background poll; next poll retries.
    }
  }

  Future<void> refresh() async => state = AsyncData(await _repo.list(tripId));

  Future<void> add(String title) async {
    final item = await _repo.add(tripId, title);
    state = AsyncData([...?state.value, item]);
  }

  Future<void> toggle(PackingItem item) async {
    final saved = await _repo.setChecked(tripId, item.id, !item.checked);
    state = AsyncData([
      for (final i in state.value ?? const <PackingItem>[]) i.id == saved.id ? saved : i,
    ]);
  }

  Future<void> remove(PackingItem item) async {
    await _repo.remove(tripId, item.id);
    state = AsyncData([...?state.value?.where((i) => i.id != item.id)]);
  }
}

final packingProvider = AsyncNotifierProvider.autoDispose
    .family<PackingController, List<PackingItem>, String>(PackingController.new);
