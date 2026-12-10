import 'package:flutter_test/flutter_test.dart';
import 'package:planterago/main.dart';

void main() {
  testWidgets('Splash hiện logo và tên app, rồi chuyển sang màn hình chính', (tester) async {
    await tester.pumpWidget(const PlanteraGoApp());

    expect(find.bySemanticsLabel('Logo PlanteraGo'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('PlanteraGo'), findsOneWidget);
    expect(find.text('Lên lịch cùng nhau · Đi muôn nơi'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1200)); // hết thời gian splash
    await tester.pumpAndSettle();
    expect(find.text('Sắp ra mắt'), findsOneWidget);
  });
}
