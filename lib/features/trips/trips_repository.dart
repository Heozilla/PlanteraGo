import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../itinerary/trip_cache.dart';
import 'models.dart';

/// `/trips` endpoints. Every method throws [ApiError].
class TripsRepository {
  TripsRepository(this._dio);

  final Dio _dio;

  Future<List<TripSummary>> list() => apiCall(() async {
    final response = await _dio.get<List<dynamic>>('/trips');
    return [for (final row in response.data!) TripSummary.fromJson(row as Map<String, dynamic>)];
  });

  Future<Trip> get(String id) => apiCall(() async {
    final response = await _dio.get<Map<String, dynamic>>('/trips/$id');
    return Trip.fromJson(response.data!);
  });

  Future<Trip> create(TripDraft draft) => apiCall(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/trips',
      data: {
        'name': draft.name,
        'province_code': draft.provinceCode,
        'start_date': apiDate(draft.startDate),
        'end_date': apiDate(draft.endDate),
        'destination': draft.destination?.toInput(),
        'cover_key': draft.coverKey,
      },
    );
    return Trip.fromJson(response.data!);
  });

  /// Sends only [changes] (API field names) plus the [version] the user edited.
  /// 409 `version_conflict` carries the current trip; 409 `items_outside_range` asks to resend
  /// with [confirmDeleteItems].
  Future<Trip> update(
    String id, {
    required int version,
    required Map<String, dynamic> changes,
    bool confirmDeleteItems = false,
  }) => apiCall(() async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/trips/$id',
      data: {'version': version, ...changes, if (confirmDeleteItems) 'confirm_delete_items': true},
    );
    return Trip.fromJson(response.data!);
  });

  Future<void> delete(String id) => apiCall(() => _dio.delete<void>('/trips/$id'));

  Future<List<Member>> members(String id) => apiCall(() async {
    final response = await _dio.get<List<dynamic>>('/trips/$id/members');
    return [for (final row in response.data!) Member.fromJson(row as Map<String, dynamic>)];
  });
}

final tripsRepositoryProvider = Provider<TripsRepository>(
  (ref) => TripsRepository(ref.watch(apiClientProvider)),
);

/// The trips tab list; invalidate it after creating, editing or leaving a trip.
final tripsProvider = FutureProvider.autoDispose<List<TripSummary>>((ref) async {
  final cache = ref.watch(tripCacheProvider);
  final session = cache.session;
  final trips = await ref.watch(tripsRepositoryProvider).list();
  if (ref.mounted && cache.session == session) {
    // /trips returns all memberships, without pagination.
    final ids = trips.map((trip) => trip.id).toSet();
    await cache.removeWhere((id) => !ids.contains(id));
  }
  return trips;
});

final tripProvider = FutureProvider.autoDispose.family<Trip, String>((ref, id) async {
  final cache = ref.watch(tripCacheProvider);
  final access = cache.accessFor(id);
  try {
    return await ref.watch(tripsRepositoryProvider).get(id);
  } on ApiError catch (e) {
    if (cache.accessFor(id) == access && (e.status == 403 || e.status == 404)) {
      await cache.remove(id);
    }
    rethrow;
  }
});
