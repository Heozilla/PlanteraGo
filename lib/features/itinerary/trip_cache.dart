import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What is kept of a trip to show it without network: the API bodies of the trip and its
/// items, and the feed time they are current to.
class CachedTrip {
  const CachedTrip({required this.tripJson, required this.itemsJson, required this.serverTime});

  final Map<String, dynamic> tripJson;
  final List<Map<String, dynamic>> itemsJson;
  final String serverTime;

  Map<String, dynamic> toJson() => {
    'trip': tripJson,
    'items': itemsJson,
    'server_time': serverTime,
  };

  factory CachedTrip.fromJson(Map<String, dynamic> json) => CachedTrip(
    tripJson: json['trip'] as Map<String, dynamic>,
    itemsJson: [for (final i in json['items'] as List) i as Map<String, dynamic>],
    serverTime: json['server_time'] as String,
  );
}

/// Read-only copies of the last few opened trips.
abstract class TripCache {
  Future<CachedTrip?> read(String tripId);
  Future<void> write(String tripId, CachedTrip trip);
  Future<void> remove(String tripId);

  /// Forgets every cached trip: on logout, account deletion or an expired session, so the next
  /// person on this device never sees them.
  Future<void> clear();
}

/// shared_preferences, keys `trip_cache_<id>`, keeping the [keep] most recently opened.
class PrefsTripCache implements TripCache {
  PrefsTripCache({this.keep = 5});

  final int keep;
  static const _indexKey = 'trip_cache_index';

  String _key(String id) => 'trip_cache_$id';

  @override
  Future<CachedTrip?> read(String tripId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(tripId));
    if (raw == null) return null;
    try {
      return CachedTrip.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write(String tripId, CachedTrip trip) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(tripId), jsonEncode(trip.toJson()));
    final index = [tripId, ...?prefs.getStringList(_indexKey)?.where((id) => id != tripId)];
    for (final old in index.skip(keep)) {
      await prefs.remove(_key(old));
    }
    await prefs.setStringList(_indexKey, index.take(keep).toList());
  }

  @override
  Future<void> remove(String tripId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(tripId));
    final index = prefs.getStringList(_indexKey) ?? const [];
    await prefs.setStringList(_indexKey, index.where((id) => id != tripId).toList());
  }

  @override
  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where((k) => k.startsWith('trip_cache_')).toList()) {
      await prefs.remove(key);
    }
  }
}

class MemoryTripCache implements TripCache {
  final data = <String, CachedTrip>{};

  @override
  Future<CachedTrip?> read(String tripId) async => data[tripId];

  @override
  Future<void> write(String tripId, CachedTrip trip) async => data[tripId] = trip;

  @override
  Future<void> remove(String tripId) async => data.remove(tripId);

  @override
  Future<void> clear() async => data.clear();
}

final tripCacheProvider = Provider<TripCache>((ref) => PrefsTripCache());
