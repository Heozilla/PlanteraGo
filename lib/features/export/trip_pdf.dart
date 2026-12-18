import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format.dart';
import '../itinerary/item_tile.dart';
import '../itinerary/models.dart';
import '../itinerary/trip_detail_controller.dart';
import '../provinces/provinces.dart';

/// The fonts embedded in the PDF: the PDF's own fonts have no Vietnamese letters.
class PdfFonts {
  const PdfFonts(this.regular, this.bold);

  final ByteData regular;
  final ByteData bold;

  static Future<PdfFonts> load() async => PdfFonts(
    await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
    await rootBundle.load('assets/fonts/Roboto-Bold.ttf'),
  );
}

final pdfFontsProvider = FutureProvider<PdfFonts>((ref) => PdfFonts.load());

const _blue = PdfColor.fromInt(0xFF0066FA);
const _muted = PdfColor.fromInt(0xFF64748B);
const _line = PdfColor.fromInt(0xFFE2E8F0);
const _soft = PdfColor.fromInt(0xFFEEF5FF);

/// Emoji and other symbols the embedded font lacks would print as empty boxes: drop them.
String pdfText(String text) => text
    .replaceAll(
      RegExp(r'[\u{10000}-\u{10FFFF}\u{2600}-\u{27BF}\u{FE00}-\u{FE0F}\u{200D}]', unicode: true),
      '',
    )
    .replaceAll(RegExp(r'[ ]{2,}'), ' ')
    .trim();

/// "PlanteraGo - Đà Lạt cuối tuần.pdf", without characters file systems reject.
String tripPdfFileName(String tripName) {
  final safe = tripName
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return 'PlanteraGo - ${safe.isEmpty ? 'Lich trinh' : safe}.pdf';
}

/// The whole itinerary as an A4 PDF, readable without the app or a connection.
Future<Uint8List> buildTripPdf(TripDetail detail, PdfFonts fonts, {DateTime? now}) {
  final trip = detail.trip;
  final province = kProvinceByCode[trip.provinceCode]?.name ?? trip.provinceCode;
  final exportedAt = (now ?? DateTime.now()).toLocal();
  final doc = pw.Document(title: trip.name, author: 'PlanteraGo', creator: 'PlanteraGo');
  final theme = pw.ThemeData.withFont(
    base: pw.Font.ttf(fonts.regular),
    bold: pw.Font.ttf(fonts.bold),
  );
  final days = trip.days;
  final allItems = detail.items.values.toList();
  final total = totalCost(allItems) ?? 0;

  pw.Widget item(Item it) {
    final time = it.endTime == null ? '${it.startTime}' : '${it.startTime} – ${it.endTime}';
    final place = it.place;
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 7),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _line, width: 0.6)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 78,
            child: pw.Text(time, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          ),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(pdfText(it.title), style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
                pw.Text(it.kind.label, style: const pw.TextStyle(color: _muted, fontSize: 9)),
                if (place != null)
                  pw.Text(
                    [
                      pdfText(place.name),
                      if (place.address != null && place.address != place.name)
                        pdfText(place.address!),
                    ].join(' – '),
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                if (it.note != null && it.note!.trim().isNotEmpty)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 2),
                    child: pw.Text(
                      pdfText(it.note!),
                      style: const pw.TextStyle(fontSize: 10, color: _muted),
                    ),
                  ),
              ],
            ),
          ),
          if (it.estCostVnd != null)
            pw.SizedBox(
              width: 90,
              child: pw.Text(formatVnd(it.estCostVnd!), textAlign: pw.TextAlign.right),
            ),
        ],
      ),
    );
  }

  final body = <pw.Widget>[
    pw.Text(
      pdfText(trip.name),
      style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: _blue),
    ),
    pw.SizedBox(height: 4),
    pw.Text('${formatDateRange(trip.startDate, trip.endDate)} · $province'),
    if (trip.destination != null) pw.Text('Điểm đến: ${pdfText(trip.destination!.name)}'),
    pw.Text(
      'Xuất lúc ${two(exportedAt.hour)}:${two(exportedAt.minute)} ${formatDate(exportedAt)}'
      '${detail.offline ? ' (từ bản lưu tạm, có thể chưa mới nhất)' : ''}',
      style: const pw.TextStyle(fontSize: 9, color: _muted),
    ),
    if (total > 0)
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 8),
        child: pw.Text(
          'Tổng chi phí dự kiến: ${formatVnd(total)}',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
        ),
      ),
    pw.SizedBox(height: 12),
  ];
  for (var i = 0; i < days.length; i++) {
    final items = detail.itemsOn(days[i]);
    final dayCost = totalCost(items) ?? 0;
    body.add(
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 10, bottom: 2),
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: const pw.BoxDecoration(
          color: _soft,
          borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
        ),
        child: pw.Row(
          children: [
            pw.Expanded(
              child: pw.Text(
                dayLabel(i, days[i]),
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: _blue),
              ),
            ),
            if (dayCost > 0) pw.Text(formatVnd(dayCost), style: const pw.TextStyle(color: _blue)),
          ],
        ),
      ),
    );
    if (items.isEmpty) {
      body.add(
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 6),
          child: pw.Text('Chưa có mục nào.', style: const pw.TextStyle(color: _muted)),
        ),
      );
    } else {
      body.addAll(items.map(item));
    }
  }

  doc.addPage(
    pw.MultiPage(
      theme: theme,
      pageFormat: PdfPageFormat.a4,
      // The default of 20 pages is too few for a long trip with many items.
      maxPages: 500,
      margin: const pw.EdgeInsets.fromLTRB(36, 36, 36, 40),
      footer: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('PlanteraGo', style: const pw.TextStyle(fontSize: 9, color: _muted)),
          pw.Text(
            'Trang ${context.pageNumber}/${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 9, color: _muted),
          ),
        ],
      ),
      build: (_) => body,
    ),
  );
  return doc.save();
}
