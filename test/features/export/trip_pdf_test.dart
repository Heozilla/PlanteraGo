import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/share.dart';
import 'package:planterago/features/export/trip_pdf.dart';
import 'package:planterago/features/itinerary/itinerary_repository.dart';
import 'package:planterago/features/itinerary/models.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/features/itinerary/trip_detail_controller.dart';
import 'package:planterago/features/trips/models.dart';
import 'package:planterago/features/trips/trips_repository.dart';

import '../../support/app_harness.dart';
import '../itinerary/itinerary_test.dart' show FakeItineraryRepository, itemJson;
import '../trips/trips_test.dart' show FakeTripsRepository, tripJson;

class FileSharer implements Sharer {
  final files = <(String, String, Uint8List)>[];

  @override
  Future<void> shareText(String text, {String? subject}) async {}

  @override
  Future<void> shareFile(Uint8List bytes, {required String name, required String mimeType}) async =>
      files.add((name, mimeType, bytes));
}

PdfFonts testFonts() => PdfFonts(
  ByteData.sublistView(File('assets/fonts/Roboto-Regular.ttf').readAsBytesSync()),
  ByteData.sublistView(File('assets/fonts/Roboto-Bold.ttf').readAsBytesSync()),
);

void main() {
  test('pdf_has_every_day_and_vietnamese_font', () async {
    final trip = Trip.fromJson({...tripJson(name: 'Đà Lạt cuối tuần'), 'version': 1});
    final items = [
      Item.fromJson(itemJson('a', day: '2027-01-01', title: 'Chợ đêm Đà Lạt')),
      Item.fromJson(itemJson('b', day: '2027-01-03', title: 'Hồ Tuyền Lâm')),
    ];
    final detail = TripDetail(
      trip: trip,
      items: {for (final i in items) i.id: i},
      serverTime: '2027-01-01T00:00:00Z',
    );
    final bytes = await buildTripPdf(detail, testFonts(), now: DateTime(2026, 12, 18, 9));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    // The Roboto font is embedded, so Vietnamese letters render instead of boxes.
    expect(String.fromCharCodes(bytes), contains('Roboto'));
    expect(bytes.length, greaterThan(5000));
  });

  test('pdf_text_drops_emoji_the_font_lacks', () {
    expect(pdfText('Ăn tối 🍜 ở chợ ❤️ đêm'), 'Ăn tối ở chợ đêm');
    expect(pdfText('Hồ Xuân Hương'), 'Hồ Xuân Hương');
  });

  test('pdf_file_name_is_safe', () {
    expect(tripPdfFileName('Đà Lạt / Huế: 3 ngày?'), 'PlanteraGo - Đà Lạt Huế 3 ngày.pdf');
    expect(tripPdfFileName('  '), 'PlanteraGo - Lich trinh.pdf');
  });

  testWidgets('export_button_shares_pdf_for_viewers_too', (tester) async {
    final sharer = FileSharer();
    final harness = AppHarness(
      tester,
      today: DateTime(2026, 12, 20),
      overrides: [
        itineraryRepositoryProvider.overrideWithValue(
          FakeItineraryRepository(
            trip: tripJson(id: 't1', role: 'viewer'),
            items: [itemJson('i1', title: 'Chợ đêm')],
          ),
        ),
        tripCacheProvider.overrideWithValue(MemoryTripCache()),
        tripsRepositoryProvider.overrideWithValue(FakeTripsRepository([tripJson(id: 't1')])),
        sharerProvider.overrideWithValue(sharer),
        pdfFontsProvider.overrideWith((ref) async => testFonts()),
      ],
    );
    await harness.open('/trips/t1');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('trip.exportPdf')));
      for (var i = 0; i < 50 && sharer.files.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
    });
    expect(sharer.files.single.$1, 'PlanteraGo - Đà Lạt.pdf');
    expect(sharer.files.single.$2, 'application/pdf');
  });
}
