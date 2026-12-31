import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:planterago/core/api/api_client.dart';
import 'package:planterago/core/api/token_store.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/main.dart';

void main() {
  testWidgets('Splash hiện logo và tên app, rồi chuyển sang đăng nhập', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tokenStoreProvider.overrideWithValue(MemoryTokenStore()),
          tripCacheProvider.overrideWithValue(MemoryTripCache()),
        ],
        child: const PlanteraGoApp(),
      ),
    );

    expect(find.bySemanticsLabel('Logo PlanteraGo'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('PlanteraGo'), findsOneWidget);
    expect(find.text('Lên lịch cùng nhau · Đi muôn nơi'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1200)); // hết thời gian splash
    await tester.pumpAndSettle();
    expect(find.text('Chào mừng trở lại'), findsOneWidget);
  });
}
