import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../trips/models.dart';
import 'itinerary_repository.dart';
import 'models.dart';
import 'trip_cache.dart';

/// One open trip: its details and items, kept current by [poll].
class TripDetail {
  const TripDetail({
    required this.trip,
    required this.items,
    required this.serverTime,
    this.offline = false,
    this.membersRevision = 0,
    this.expensesRevision = 0,
    this.packingRevision = 0,
    this.journalRevision = 0,
  });

  final Trip trip;

  /// Items by id.
  final Map<String, Item> items;
  final String serverTime;

  /// Showing the cached copy because the network is down: read only.
  final bool offline;

  /// Bumped whenever the feed says members changed, so the members tab reloads.
  final int membersRevision;

  /// Bumped whenever the feed says expenses changed, so the expenses tab reloads.
  final int expensesRevision;

  /// Bumped whenever the feed says packing items changed, so the packing tab reloads.
  final int packingRevision;

  /// Bumped whenever the feed says the journal changed, so the journal tab reloads.
  final int journalRevision;

  bool get canEdit => !offline && trip.myRole.canEdit;

  List<Item> itemsOn(DateTime day) =>
      items.values.where((i) => i.day == day).toList()..sort(compareItems);

  TripDetail copyWith({
    Trip? trip,
    Map<String, Item>? items,
    String? serverTime,
    bool? offline,
    int? membersRevision,
    int? expensesRevision,
    int? packingRevision,
    int? journalRevision,
  }) => TripDetail(
    trip: trip ?? this.trip,
    items: items ?? this.items,
    serverTime: serverTime ?? this.serverTime,
    offline: offline ?? this.offline,
    membersRevision: membersRevision ?? this.membersRevision,
    expensesRevision: expensesRevision ?? this.expensesRevision,
    packingRevision: packingRevision ?? this.packingRevision,
    journalRevision: journalRevision ?? this.journalRevision,
  );
}

/// The caller lost access to the trip (removed from it, or the trip was deleted).
class TripGone implements Exception {
  const TripGone();
}

class TripDetailController extends AsyncNotifier<TripDetail> {
  TripDetailController(this.tripId);

  final String tripId;
  late Object _access;
  Map<String, dynamic>? _tripJson;

  ItineraryRepository get _repo => ref.read(itineraryRepositoryProvider);

  @override
  Future<TripDetail> build() async {
    final cache = ref.watch(tripCacheProvider);
    final access = _access = cache.accessFor(tripId);
    try {
      final payload = await _repo.changes(tripId, sinceTheBeginning);
      if (!ref.mounted || cache.accessFor(tripId) != access) throw const TripGone();
      final detail = _apply(null, payload);
      await _save(cache, detail);
      if (cache.accessFor(tripId) != access) throw const TripGone();
      return detail;
    } on ApiError catch (e) {
      if (cache.accessFor(tripId) != access) rethrow;
      if (e.status == 403 || e.status == 404) await cache.remove(tripId);
      if (e.code != 'network') rethrow;
      final cached = await cache.read(tripId);
      if (cached == null || cache.accessFor(tripId) != access) rethrow;
      _tripJson = cached.tripJson;
      return TripDetail(
        trip: Trip.fromJson(cached.tripJson),
        items: {for (final j in cached.itemsJson) j['id'] as String: Item.fromJson(j)},
        serverTime: cached.serverTime,
        offline: true,
      );
    }
  }

  /// Fetches what changed since the last poll. Network errors are ignored (try again later);
  /// losing access throws [TripGone].
  Future<void> poll() async {
    final current = state.value;
    if (current == null) return;
    final cache = ref.read(tripCacheProvider);
    final access = _access;
    if (cache.accessFor(tripId) != access) throw const TripGone();
    try {
      final payload = await _repo.changes(tripId, current.serverTime);
      if (!ref.mounted || cache.accessFor(tripId) != access) return;
      final next = _apply(current, payload);
      state = AsyncData(next);
      await _save(cache, next);
    } on ApiError catch (e) {
      if (cache.accessFor(tripId) == access && (e.status == 403 || e.status == 404)) {
        await cache.remove(tripId);
        throw const TripGone();
      }
    }
  }

  TripDetail _apply(TripDetail? current, ChangesPayload payload) {
    if (payload.tripJson != null) _tripJson = payload.tripJson;
    final items = {...?current?.items};
    for (final item in payload.items) {
      items[item.id] = item;
    }
    for (final id in payload.deletedItemIds) {
      items.remove(id);
    }
    final trip = payload.tripJson != null ? Trip.fromJson(payload.tripJson!) : current!.trip;
    // Items on days the trip no longer has were deleted on the server too.
    items.removeWhere((_, i) => i.day.isBefore(trip.startDate) || i.day.isAfter(trip.endDate));
    return TripDetail(
      trip: trip,
      items: items,
      serverTime: payload.serverTime,
      membersRevision: (current?.membersRevision ?? 0) + (payload.membersChanged ? 1 : 0),
      expensesRevision: (current?.expensesRevision ?? 0) + (payload.expensesChanged ? 1 : 0),
      packingRevision: (current?.packingRevision ?? 0) + (payload.packingChanged ? 1 : 0),
      journalRevision: (current?.journalRevision ?? 0) + (payload.journalChanged ? 1 : 0),
    );
  }

  Future<void> _save(TripCache cache, TripDetail detail) async {
    final tripJson = _tripJson;
    if (tripJson == null) return;
    await cache.write(
      tripId,
      CachedTrip(
        tripJson: tripJson,
        itemsJson: [for (final i in detail.items.values) i.json],
        serverTime: detail.serverTime,
      ),
    );
  }

  /// Puts a saved item into the list at once (the next poll confirms it).
  void upsert(Item item) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(items: {...current.items, item.id: item}));
  }

  void remove(String itemId) {
    final current = state.value;
    if (current == null) return;
    state = AsyncData(current.copyWith(items: {...current.items}..remove(itemId)));
  }

  Future<Item> createItem(ItemDraft draft) async {
    final item = await _repo.create(tripId, draft);
    upsert(item);
    return item;
  }

  Future<Item> updateItem(Item item, ItemDraft draft) async {
    final changes = draft.changesFrom(item);
    if (changes.isEmpty) return item;
    final saved = await _repo.update(tripId, item.id, version: item.version, changes: changes);
    upsert(saved);
    return saved;
  }

  Future<void> deleteItem(Item item) async {
    await _repo.delete(tripId, item.id);
    remove(item.id);
  }
}

final tripDetailProvider = AsyncNotifierProvider.autoDispose
    .family<TripDetailController, TripDetail, String>(TripDetailController.new);
