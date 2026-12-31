import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/painting.dart';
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
  // Responses started before a session change or eviction must not restore deleted data.
  final _access = <String, Object>{};
  Object accessFor(String id) => _access.putIfAbsent(id, Object.new);
  int _session = 0;
  int get session => _session;

  Future<void> setUser(String? userId) {
    _session++;
    _access.clear();
    return _switchUser(userId);
  }

  Future<void> remove(String tripId) {
    _access.remove(tripId);
    return _purge((id) => id == tripId, lostAccess: true);
  }

  Future<void> removeWhere(bool Function(String) matches) {
    final before = _access.length;
    _access.removeWhere((id, _) => matches(id));
    return _purge(matches, lostAccess: before != _access.length);
  }

  Future<void> _switchUser(String? userId);
  Future<void> _purge(bool Function(String) matches, {required bool lostAccess});
  Future<CachedTrip?> read(String tripId);
  Future<void> write(String tripId, CachedTrip trip);
}

Future<void> _clearImages() async {
  // Journal photos, covers and avatars share a URL-based cache with no trip index.
  PaintingBinding.instance.imageCache
    ..clear()
    ..clearLiveImages();
  await CachedNetworkImageProvider.defaultCacheManager.emptyCache();
}

/// Only the signed-in account may restore its [keep] most recently opened trips.
class PrefsTripCache extends TripCache {
  PrefsTripCache({this.keep = 5, this.clearImages = _clearImages});

  final int keep;
  final Future<void> Function() clearImages;
  static const _root = 'trip_cache_';
  SharedPreferences? _prefs;
  String _prefix = '';

  String get _indexKey => '${_prefix}index';
  String _key(String id) => '$_prefix$id';

  @override
  Future<void> _switchUser(String? userId) async {
    final change = session;
    _prefs = null;
    final prefix = userId == null ? '' : '$_root$userId:';
    try {
      final prefs = await SharedPreferences.getInstance();
      if (change != session) return;
      // Old unscoped copies have no verifiable owner, including ones missing from the index.
      final stale = prefs
          .getKeys()
          .where((key) => key.startsWith(_root) && (userId == null || !key.startsWith(prefix)))
          .toList();
      final switched = _prefix.isNotEmpty && _prefix != prefix;
      _prefix = prefix;
      if (userId != null) _prefs = prefs;
      await Future.wait<void>([
        for (final key in stale) prefs.remove(key),
        if (userId == null || switched || stale.isNotEmpty) clearImages(),
      ]);
    } on Object {
      // A cache failure must not prevent signing in or ending a session.
    }
  }

  @override
  Future<CachedTrip?> read(String tripId) async {
    try {
      final raw = _prefs?.getString(_key(tripId));
      if (raw == null) return null;
      return CachedTrip.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write(String tripId, CachedTrip trip) async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      final index = [tripId, ...?prefs.getStringList(_indexKey)?.where((id) => id != tripId)];
      await Future.wait([
        prefs.setString(_key(tripId), jsonEncode(trip.toJson())),
        for (final old in index.skip(keep)) prefs.remove(_key(old)),
        prefs.setStringList(_indexKey, index.take(keep).toList()),
      ]);
    } on Object {
      // The online trip remains usable without local storage.
    }
  }

  @override
  Future<void> _purge(bool Function(String) matches, {required bool lostAccess}) async {
    final prefs = _prefs;
    if (prefs == null) return;
    final keys = prefs
        .getKeys()
        .where(
          (key) =>
              key.startsWith(_prefix) && key != _indexKey && matches(key.substring(_prefix.length)),
        )
        .toList();
    try {
      if (keys.isEmpty) {
        // Images may outlive the five most recently opened trips.
        if (lostAccess) await clearImages();
        return;
      }
      final index = prefs.get(_indexKey);
      await Future.wait<void>([
        for (final key in keys) prefs.remove(key),
        if (index is List)
          prefs.setStringList(
            _indexKey,
            index.whereType<String>().where((id) => !matches(id)).toList(),
          ),
        clearImages(),
      ]);
    } on Object {
      // Still let the user leave a trip if disk cleanup fails.
    }
  }
}

class MemoryTripCache extends TripCache {
  final data = <String, CachedTrip>{};
  String? _userId;

  @override
  Future<void> _switchUser(String? userId) async {
    if (userId == null || (_userId != null && userId != _userId)) data.clear();
    _userId = userId;
  }

  @override
  Future<CachedTrip?> read(String tripId) async => data[tripId];

  @override
  Future<void> write(String tripId, CachedTrip trip) async => data[tripId] = trip;

  @override
  Future<void> _purge(bool Function(String) matches, {required bool lostAccess}) async {
    data.removeWhere((id, _) => matches(id));
  }
}

final tripCacheProvider = Provider<TripCache>((ref) => PrefsTripCache());
