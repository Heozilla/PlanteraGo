import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';

class VisitedProvince {
  const VisitedProvince({required this.code, required this.source, this.tripId});

  final String code;

  /// `manual` (tapped on the map) or `trip` (added when a trip there ended).
  final String source;
  final String? tripId;

  factory VisitedProvince.fromJson(Map<String, dynamic> json) => VisitedProvince(
    code: json['province_code'] as String,
    source: json['source'] as String,
    tripId: json['trip_id'] as String?,
  );
}

/// `/me/visited-provinces`. Methods throw [ApiError].
class VisitedRepository {
  VisitedRepository(this._dio);

  final Dio _dio;

  Future<List<VisitedProvince>> list() => apiCall(() async {
    final response = await _dio.get<List<dynamic>>('/me/visited-provinces');
    return [
      for (final row in response.data!) VisitedProvince.fromJson(row as Map<String, dynamic>),
    ];
  });

  Future<void> mark(String code) => apiCall(() => _dio.put<void>('/me/visited-provinces/$code'));

  Future<void> unmark(String code) =>
      apiCall(() => _dio.delete<void>('/me/visited-provinces/$code'));
}

final visitedRepositoryProvider = Provider<VisitedRepository>(
  (ref) => VisitedRepository(ref.watch(apiClientProvider)),
);
