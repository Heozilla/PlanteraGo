import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/features/itinerary/itinerary_repository.dart';
import 'package:planterago/features/itinerary/models.dart';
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
        memoryTime: d.memoryTime,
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
  test('server memory time overrides posting time, with a Vietnam-time legacy fallback', () {
    final json = <String, dynamic>{
      'id': 'j1',
      'day': '2027-01-01',
      'photo_keys': [],
      'photo_urls': [],
      'author_name': 'An',
      'mine': true,
      'can_delete': true,
      'created_at': '2027-01-03T18:02:56Z',
    };
    final legacy = JournalEntry.fromJson(json);
    expect(legacy.day, DateTime(2027, 1, 1));
    expect(legacy.memoryTime.toString(), '01:02');
    final edited = JournalEntry.fromJson({...json, 'memory_time': '19:10'});
    expect(edited.memoryTime.toString(), '19:10');
    expect(edited.createdAt, legacy.createdAt);
  });

  testWidgets('choose a memory time, reopen and change both trip day and time', (tester) async {
    final (h, repo) = await openJournal(tester);
    Future<void> pickTime(int hour, int minute) async {
      await h.tapKey('journal.time');
      final dialog = find.byType(TimePickerDialog);
      expect(dialog, findsOneWidget);
      final inputs = find.descendant(of: dialog, matching: find.byType(TextField));
      await tester.enterText(inputs.first, hour.toString().padLeft(2, '0'));
      await tester.enterText(inputs.last, minute.toString().padLeft(2, '0'));
      final ok = MaterialLocalizations.of(tester.element(dialog)).okButtonLabel;
      await tester.tap(find.text(ok));
      await tester.pumpAndSettle();
    }

    await h.tapKey('journal.add');
    await pickTime(18, 5);
    await h.enter('journal.text', 'Buổi chiều');
    await h.tapKey('journal.save');
    expect(repo.sent.single.toJson()['memory_time'], '18:05');
    expect(find.text('18:05 · 02/01/2027'), findsOneWidget);
    await h.tapKey('journal.menu.j0');
    await h.tapText('Sửa');
    expect(find.text('18:05'), findsOneWidget);
    await h.tapKey('journal.day');
    await h.tapText('Ngày 1 · T6 01/01');
    await pickTime(0, 0);
    await h.tapKey('journal.save');
    expect(repo.sent.last.toJson()['day'], '2027-01-01');
    expect(repo.sent.last.toJson()['memory_time'], '00:00');
    expect(find.text('00:00 · 01/01/2027'), findsOneWidget);
  });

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
        JournalDraft(
          day: DateTime(2027, 1, 1),
          memoryTime: ClockTime.hm(8, 30),
          itemId: null,
          text: 'Tới nơi rồi',
          photoKeys: [],
        ),
      ),
    );
    expect(find.text('Tới nơi rồi'), findsOneWidget);
    expect(find.text('Bình'), findsOneWidget);
    expect(find.byKey(const Key('journal.add')), findsNothing);
    await tester.tap(find.byKey(const Key('journal.menu.j0')));
    await tester.pumpAndSettle();
    expect(find.text('Xoá'), findsNothing);
    expect(find.text('Sửa'), findsNothing);
    await tester.tap(find.text('Báo cáo nội dung'));
    await tester.pumpAndSettle();
    expect(find.text('Báo cáo bài nhật ký'), findsOneWidget);
  });

  testWidgets('journal_author_deletes_entry', (tester) async {
    final (h, repo) = await openJournal(
      tester,
      seed: (r) => r.entries.add(
        JournalEntry(
          id: 'mine',
          memoryTime: ClockTime.hm(9, 0),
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
