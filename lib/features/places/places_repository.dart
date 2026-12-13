import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../trips/models.dart';

class PlaceSuggestion {
  const PlaceSuggestion({
    required this.googlePlaceId,
    required this.mainText,
    this.secondaryText,
    this.rating,
    this.ratingCount,
    this.distanceKm,
  });

  /// The provider's place id (VIETMAP ref id or Google place id), resolved by [PlacesRepository.details].
  final String googlePlaceId;
  final String mainText;
  final String? secondaryText;

  /// Only some providers (Google) give ratings.
  final double? rating;
  final int? ratingCount;
  final double? distanceKm;

  factory PlaceSuggestion.fromJson(Map<String, dynamic> json) => PlaceSuggestion(
    googlePlaceId: json['google_place_id'] as String,
    mainText: json['main_text'] as String,
    secondaryText: json['secondary_text'] as String?,
    rating: (json['rating'] as num?)?.toDouble(),
    ratingCount: json['rating_count'] as int?,
    distanceKm: (json['distance_km'] as num?)?.toDouble(),
  );
}

/// Search categories: label shown on the chip, Google type, and the words searched.
enum PlaceCategory {
  sightseeing('Tham quan', 'tourist_attraction', 'điểm tham quan'),
  food('Quán ăn', 'restaurant', 'quán ăn ngon'),
  cafe('Cà phê', 'cafe', 'quán cà phê'),
  stay('Lưu trú', 'lodging', 'khách sạn');

  const PlaceCategory(this.label, this.type, this.query);

  final String label;
  final String type;
  final String query;
}

/// A new Places session token (groups autocomplete calls with the details call for billing).
String newSessionToken() {
  final random = Random.secure();
  return List.generate(32, (_) => random.nextInt(16).toRadixString(16)).join();
}

/// `/places/*` (backend proxy for Google Places). Every method throws [ApiError].
class PlacesRepository {
  PlacesRepository(this._dio);

  final Dio _dio;

  Future<List<PlaceSuggestion>> autocomplete(
    String query, {
    double? lat,
    double? lng,
    String? sessionToken,
  }) => apiCall(() async {
    final response = await _dio.get<List<dynamic>>(
      '/places/autocomplete',
      queryParameters: {'q': query, 'lat': ?lat, 'lng': ?lng, 'session_token': ?sessionToken},
    );
    return [
      for (final row in response.data!) PlaceSuggestion.fromJson(row as Map<String, dynamic>),
    ];
  });

  /// Category or text search near a position. Hits have no coordinates: resolve the chosen one
  /// with [details].
  Future<List<PlaceSuggestion>> search(String query, {String? type, double? lat, double? lng}) =>
      apiCall(() async {
        final response = await _dio.get<List<dynamic>>(
          '/places/search',
          queryParameters: {'q': query, 'type': ?type, 'lat': ?lat, 'lng': ?lng},
        );
        return [
          for (final row in response.data!) PlaceSuggestion.fromJson(row as Map<String, dynamic>),
        ];
      });

  Future<Place> details(String googlePlaceId, {String? sessionToken}) => apiCall(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/places/details',
      queryParameters: {'id': googlePlaceId, 'session_token': ?sessionToken},
    );
    return Place.fromJson(response.data!);
  });
}

final placesRepositoryProvider = Provider<PlacesRepository>(
  (ref) => PlacesRepository(ref.watch(apiClientProvider)),
);
