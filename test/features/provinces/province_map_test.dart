import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/api/api_error.dart';
import 'package:planterago/features/provinces/geo.dart';
import 'package:planterago/features/provinces/province_map.dart';
import 'package:planterago/features/provinces/provinces.dart';
import 'package:planterago/features/provinces/visited_controller.dart';
import 'package:planterago/features/provinces/visited_repository.dart';

ProvinceShapes loadShapes() =>
    ProvinceShapes.parse(File('assets/geo/vn_provinces_34.json').readAsStringSync());

class FakeVisitedRepository implements VisitedRepository {
  FakeVisitedRepository([List<VisitedProvince>? initial]) : rows = initial ?? [];

  List<VisitedProvince> rows;
  final calls = <String>[];
  ApiError? failWith;

  @override
  Future<List<VisitedProvince>> list() async => List.of(rows);

  @override
  Future<void> mark(String code) async {
    calls.add('PUT $code');
    if (failWith != null) throw failWith!;
    rows.add(VisitedProvince(code: code, source: 'manual'));
  }

  @override
  Future<void> unmark(String code) async {
    calls.add('DELETE $code');
    if (failWith != null) throw failWith!;
    rows.removeWhere((r) => r.code == code);
  }
}

void main() {
  test('geojson_has_34_codes_matching_kProvinces', () {
    final raw = jsonDecode(File('assets/geo/vn_provinces_34.json').readAsStringSync()) as Map;
    final codes = [for (final f in raw['features'] as List) (f as Map)['properties']['code']];

    expect(codes.toSet(), kProvinces.map((p) => p.code).toSet());
    expect(codes, hasLength(34));
    expect(File('assets/geo/vn_provinces_34.json').lengthSync(), lessThan(400 * 1024));
  });

  test('kProvinces match the backend list', () {
    final backend = jsonDecode(File('backend/app/data/provinces.json').readAsStringSync()) as List;
    expect(
      [for (final p in kProvinces) '${p.code} ${p.name}'],
      [for (final p in backend) '${(p as Map)['code']} ${p['name']}'],
    );
  });

  test('Hoàng Sa and Trường Sa belong to Đà Nẵng and Khánh Hòa', () {
    final shapes = loadShapes();
    expect(shapes.archipelagos.map((a) => (a.label, a.code)), [
      ('QĐ. Hoàng Sa', '48'),
      ('QĐ. Trường Sa', '56'),
    ]);
  });

  testWidgets('tap_inside_hanoi_reports_its_code', (tester) async {
    final shapes = loadShapes();
    final tapped = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            height: 600,
            child: ProvinceMap(shapes: shapes, visited: const {}, onTap: tapped.add),
          ),
        ),
      ),
    );

    final box = tester.getRect(find.byType(ProvinceMap));
    final layout = MapLayout(shapes, box.size);
    for (final code in ['01', '79', '48']) {
      await tester.tapAt(box.topLeft + layout.toScreen(shapes.labelPoint(code)));
    }
    // Hoàng Sa islands, far offshore, still count as Đà Nẵng.
    await tester.tapAt(box.topLeft + layout.toScreen(shapes.archipelagos.first.center));

    expect(tapped, ['01', '79', '48', '48']);
  });

  testWidgets('counter_shows_visited_count', (tester) async {
    final repo = FakeVisitedRepository([
      const VisitedProvince(code: '01', source: 'manual'),
      const VisitedProvince(code: '68', source: 'trip'),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          visitedRepositoryProvider.overrideWithValue(repo),
          provinceShapesProvider.overrideWith((ref) async => loadShapes()),
        ],
        child: const MaterialApp(home: Scaffold(body: VisitedCounter())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Đã đến 2/34'), findsOneWidget);
  });

  test('toggle_calls_put_then_delete', () async {
    final repo = FakeVisitedRepository();
    final container = ProviderContainer(
      overrides: [visitedRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    await container.read(visitedControllerProvider.future);
    final controller = container.read(visitedControllerProvider.notifier);

    await controller.toggle('01');
    expect(container.read(visitedControllerProvider).value!.keys, ['01']);
    await controller.toggle('01');
    expect(container.read(visitedControllerProvider).value, isEmpty);
    expect(repo.calls, ['PUT 01', 'DELETE 01']);
  });

  test('toggle reverts the optimistic change on error', () async {
    final repo = FakeVisitedRepository()..failWith = ApiError.network;
    final container = ProviderContainer(
      overrides: [visitedRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    await container.read(visitedControllerProvider.future);

    await expectLater(
      container.read(visitedControllerProvider.notifier).toggle('79'),
      throwsA(isA<ApiError>()),
    );
    expect(container.read(visitedControllerProvider).value, isEmpty);
  });

  test('province_center_is_inside_vietnam_near_the_capital', () {
    final shapes = loadShapes();

    final hanoi = shapes.centerOf('01')!;
    expect(hanoi.lat, closeTo(21.0, 0.4));
    expect(hanoi.lng, closeTo(105.8, 0.4));

    for (final code in shapes.paths.keys) {
      final c = shapes.centerOf(code)!;
      expect(c.lat, inInclusiveRange(8.0, 23.5), reason: code);
      expect(c.lng, inInclusiveRange(102.0, 110.0), reason: code);
    }
    expect(shapes.centerOf('99'), isNull);
  });
}
