import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import 'models.dart';

/// "Everything" for the first load of a trip.
const sinceTheBeginning = '1970-01-01T00:00:00+00:00';

/// Itinerary items and the changes feed. Every method throws [ApiError].
class ItineraryRepository {
  ItineraryRepository(this._dio);

  final Dio _dio;

  Future<ChangesPayload> changes(String tripId, String since) => apiCall(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/trips/$tripId/changes',
      queryParameters: {'since': since},
    );
    return ChangesPayload.fromJson(response.data!);
  });

  Future<Item> create(String tripId, ItemDraft draft) => apiCall(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/trips/$tripId/items',
      data: draft.toCreate(),
    );
    return Item.fromJson(response.data!);
  });

  /// 409 `version_conflict` carries the current item in `extra['current']`.
  Future<Item> update(
    String tripId,
    String itemId, {
    required int version,
    required Map<String, dynamic> changes,
  }) => apiCall(() async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/trips/$tripId/items/$itemId',
      data: {'version': version, ...changes},
    );
    return Item.fromJson(response.data!);
  });

  Future<void> delete(String tripId, String itemId) =>
      apiCall(() => _dio.delete<void>('/trips/$tripId/items/$itemId'));
}

final itineraryRepositoryProvider = Provider<ItineraryRepository>(
  (ref) => ItineraryRepository(ref.watch(apiClientProvider)),
);
