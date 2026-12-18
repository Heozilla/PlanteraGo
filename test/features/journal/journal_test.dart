import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/features/itinerary/itinerary_repository.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/features/journal/journal_repository.dart';
import 'package:planterago/features/trips/trips_repository.dart';

import '../../support/app_harness.dart';
import '../itinerary/itinerary_test.dart' show FakeItineraryRepository, itemJson;
import '../trips/trips_test.dart' show FakeTripsRepository, tripJson;

class FakeJournalRepository implements JournalRepository {
  final entries = <JournalEntry>[];
  final sent = <JournalDraft>[];
  var _next = 0;

  JournalEntry _entry(String id, JournalDraft d, {String author = 'An', bool mine = true}) =>
      JournalEntry(
        id: id,
        day: d.day,
        itemId: d.itemId,
        placeName: d.itemId == null ? null : 'Hồ Xuân Hương',
        text: d.text,
        photoKeys: d.photoKeys,
        photoUrls: [for (final k in d.photoKeys) 'https://media.test/$k'],
        authorName: author,
        mine: mine,
        canDelete: mine,
        createdAt: DateTime.utc(2027, 1, 2, 3),
      );

  void seed(JournalDraft d, {String author = 'Bình', bool mine = false}) =>
      entries.add(_entry('j${_next++}', d, author: author, mine: mine));

  @override
  Future<List<JournalEntry>> list(String tripId) async => [...entries];

  @override
  Future<JournalEntry> add(String tripId, JournalDraft draft) async {
    sent.add(draft);
    final e = _entry('j${_next++}', draft);
    entries.add(e);
    return e;
  }

  @override
  Future<JournalEntry> update(String tripId, String id, JournalDraft draft) async {
    sent.add(draft);
    final e = _entry(id, draft);
    entries[entries.indexWhere((x) => x.id == id)] = e;
    return e;
  }

  @override
  Future<void> remove(String tripId, String id) async => entries.removeWhere((e) => e.id == id);
}

Future<(AppHarness, FakeJournalRepository)> openJournal(
  WidgetTester tester, {
  String role = 'owner',
  void Function(FakeJournalRepository)? seed,
}) async {
  final journal = FakeJournalRepository();
  seed?.call(journal);
  final harness = AppHarness(
    tester,
    today: DateTime(2027, 1, 2),
    overrides: [
      itineraryRepositoryProvider.overrideWithValue(
        FakeItineraryRepository(
          trip: tripJson(id: 't1', role: role),
          items: [itemJson('i1', day: '2027-01-02', title: 'Hồ Xuân Hương')],
        ),
      ),
      tripCacheProvider.overrideWithValue(MemoryTripCache()),
      tripsRepositoryProvider.overrideWithValue(FakeTripsRepository([tripJson(id: 't1')])),
      journalRepositoryProvider.overrideWithValue(journal),
    ],
  );
  await harness.open('/trips/t1');
  await harness.tapText('Nhật ký');
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
  return (harness, journal);
}

void main() {
  testWidgets('journal_write_entry_linked_to_place', (tester) async {
    final (h, repo) = await openJournal(tester);
    expect(find.textContaining('Chưa có kỷ niệm nào'), findsOneWidget);

    await h.tapKey('journal.add');
    // Today (2 Jan) is inside the trip, so the form starts on day 2.
    expect(find.text('Ngày 2 · T7 02/01'), findsOneWidget);

    // Neither text nor photos: refused with a hint.
    await h.tapKey('journal.save');
    expect(find.text('Hãy viết vài dòng hoặc thêm ít nhất một ảnh'), findsOneWidget);
    expect(repo.sent, isEmpty);

    await tester.tap(find.byKey(const ValueKey('journal.item.2027-01-02 00:00:00.000')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('08:00 · Hồ Xuân Hương').last);
    await tester.pumpAndSettle();
    await h.enter('journal.text', '  Hoàng hôn trên hồ rất đẹp  ');
    await h.tapKey('journal.save');

    expect(repo.sent.single.text, 'Hoàng hôn trên hồ rất đẹp');
    expect(repo.sent.single.itemId, 'i1');
    expect(repo.sent.single.day, DateTime(2027, 1, 2));
    expect(find.text('Hoàng hôn trên hồ rất đẹp'), findsOneWidget);
    expect(find.text('Hồ Xuân Hương'), findsWidgets);
  });

  testWidgets('journal_viewer_reads_without_write_controls', (tester) async {
    await openJournal(
      tester,
      role: 'viewer',
      seed: (r) => r.seed(
        JournalDraft(day: DateTime(2027, 1, 1), itemId: null, text: 'Tới nơi rồi', photoKeys: []),
      ),
    );
    expect(find.text('Tới nơi rồi'), findsOneWidget);
    expect(find.text('Bình'), findsOneWidget);
    expect(find.byKey(const Key('journal.add')), findsNothing);
    expect(find.byKey(const Key('journal.menu.j0')), findsNothing);
  });

  testWidgets('journal_author_deletes_entry', (tester) async {
    final (h, repo) = await openJournal(
      tester,
      seed: (r) => r.entries.add(
        JournalEntry(
          id: 'mine',
          day: DateTime(2027, 1, 1),
          itemId: null,
          placeName: null,
          text: 'Của tôi',
          photoKeys: const [],
          photoUrls: const [],
          authorName: 'An',
          mine: true,
          canDelete: true,
          createdAt: DateTime.utc(2027, 1, 1),
        ),
      ),
    );
    await h.tapKey('journal.menu.mine');
    await h.tapText('Xoá');
    await h.tapKey('journal.confirmDelete');
    expect(repo.entries, isEmpty);
    expect(find.textContaining('Chưa có kỷ niệm nào'), findsOneWidget);
  });
}
