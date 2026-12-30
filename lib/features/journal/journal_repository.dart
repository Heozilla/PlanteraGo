import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/format.dart';
import '../itinerary/models.dart';
import '../itinerary/trip_detail_controller.dart';

/// Most photos one journal entry can hold (the server enforces the same limit).
const maxJournalPhotos = 6;

/// A trip memory: text and photos for one day, optionally tied to an itinerary item.
class JournalEntry {
  const JournalEntry({
    required this.id,
    required this.day,
    required this.itemId,
    required this.placeName,
    required this.text,
    required this.photoKeys,
    required this.photoUrls,
    required this.authorName,
    required this.mine,
    required this.canDelete,
    required this.createdAt,
    required this.memoryTime,
  });

  final String id;
  final DateTime day;
  final String? itemId;
  final String? placeName;
  final String text;
  final List<String> photoKeys;
  final List<String> photoUrls;
  final String authorName;
  final bool mine;
  final bool canDelete;
  final DateTime createdAt;
  final ClockTime memoryTime;

  factory JournalEntry.fromJson(Map<String, dynamic> json) {
    final createdAt = DateTime.parse(json['created_at'] as String);
    final memoryTime = json['memory_time'] as String?;
    // A server still running 1.0.9 only sends the posting timestamp.
    final posted = vietnamClock(createdAt);
    return JournalEntry(
      id: json['id'] as String,
      day: DateTime.parse(json['day'] as String),
      itemId: json['item_id'] as String?,
      placeName: json['place_name'] as String?,
      text: json['text'] as String? ?? '',
      photoKeys: [for (final k in json['photo_keys'] as List) k as String],
      photoUrls: [for (final u in json['photo_urls'] as List) u as String],
      authorName: json['author_name'] as String,
      mine: json['mine'] as bool,
      canDelete: json['can_delete'] as bool,
      createdAt: createdAt,
      memoryTime: memoryTime == null
          ? ClockTime.hm(posted.hour, posted.minute)
          : ClockTime.parse(memoryTime),
    );
  }
}

/// What the form sends when writing or editing an entry.
class JournalDraft {
  const JournalDraft({
    required this.day,
    required this.memoryTime,
    required this.itemId,
    required this.text,
    required this.photoKeys,
  });

  final DateTime day;
  final ClockTime memoryTime;
  final String? itemId;
  final String text;
  final List<String> photoKeys;

  Map<String, dynamic> toJson() => {
    'day': apiDate(day),
    'memory_time': '$memoryTime',
    'item_id': itemId,
    'text': text,
    'photo_keys': photoKeys,
  };
}

/// `/trips/{id}/journal`. Every method throws [ApiError].
class JournalRepository {
  JournalRepository(this._dio);

  final Dio _dio;

  Future<List<JournalEntry>> list(String tripId) => apiCall(() async {
    final response = await _dio.get<List<dynamic>>('/trips/$tripId/journal');
    return [for (final e in response.data!) JournalEntry.fromJson(e as Map<String, dynamic>)];
  });

  Future<JournalEntry> add(String tripId, JournalDraft draft) => apiCall(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/trips/$tripId/journal',
      data: draft.toJson(),
    );
    return JournalEntry.fromJson(response.data!);
  });

  Future<JournalEntry> update(String tripId, String id, JournalDraft draft) => apiCall(() async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/trips/$tripId/journal/$id',
      data: draft.toJson(),
    );
    return JournalEntry.fromJson(response.data!);
  });

  Future<void> remove(String tripId, String id) =>
      apiCall(() => _dio.delete<void>('/trips/$tripId/journal/$id'));
}

final journalRepositoryProvider = Provider<JournalRepository>(
  (ref) => JournalRepository(ref.watch(apiClientProvider)),
);

/// Same order as the server, including ties when two members pick the same minute.
List<JournalEntry> _sorted(Iterable<JournalEntry> entries) => [...entries]
  ..sort((a, b) {
    final byDay = a.day.compareTo(b.day);
    if (byDay != 0) return byDay;
    final byTime = a.memoryTime.compareTo(b.memoryTime);
    if (byTime != 0) return byTime;
    final byCreation = a.createdAt.compareTo(b.createdAt);
    return byCreation != 0 ? byCreation : a.id.compareTo(b.id);
  });

/// A trip's journal, reloaded when the 15-second changes feed says someone wrote in it.
class JournalController extends AsyncNotifier<List<JournalEntry>> {
  JournalController(this.tripId);

  final String tripId;

  JournalRepository get _repo => ref.read(journalRepositoryProvider);

  @override
  Future<List<JournalEntry>> build() {
    ref.listen<int?>(tripDetailProvider(tripId).select((s) => s.value?.journalRevision), (
      previous,
      next,
    ) {
      if (previous != null && next != null && next > previous) unawaited(_silentRefresh());
    });
    return ref.watch(journalRepositoryProvider).list(tripId);
  }

  Future<void> _silentRefresh() async {
    try {
      await refresh();
    } on Object {
      // A failed background reload is retried at the next change.
    }
  }

  Future<void> refresh() async => state = AsyncData(await _repo.list(tripId));

  Future<void> add(JournalDraft draft) async {
    final saved = await _repo.add(tripId, draft);
    state = AsyncData(_sorted([...?state.value, saved]));
  }

  Future<void> edit(JournalEntry entry, JournalDraft draft) async {
    final saved = await _repo.update(tripId, entry.id, draft);
    state = AsyncData(_sorted([for (final e in state.value ?? []) e.id == saved.id ? saved : e]));
  }

  Future<void> remove(JournalEntry entry) async {
    await _repo.remove(tripId, entry.id);
    state = AsyncData([
      for (final e in state.value ?? <JournalEntry>[])
        if (e.id != entry.id) e,
    ]);
  }
}

final journalProvider = AsyncNotifierProvider.autoDispose
    .family<JournalController, List<JournalEntry>, String>(JournalController.new);
