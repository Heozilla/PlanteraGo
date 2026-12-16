import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:planterago/core/format.dart';
import 'package:planterago/features/expenses/expenses_repository.dart';
import 'package:planterago/features/itinerary/itinerary_repository.dart';
import 'package:planterago/features/itinerary/trip_cache.dart';
import 'package:planterago/features/trips/trips_repository.dart';

import '../../support/app_harness.dart';
import '../itinerary/itinerary_test.dart' show FakeItineraryRepository;
import '../trips/trips_test.dart' show FakeTripsRepository, tripJson;

class FakeExpensesRepository implements ExpensesRepository {
  FakeExpensesRepository({this.budgetVnd, List<ExpenseItem>? items}) : items = [...?items];

  int? budgetVnd;
  final List<ExpenseItem> items;
  var _next = 0;

  ExpensesOverview _snapshot() {
    final base = ExpensesOverview(
      budgetVnd: budgetVnd,
      totalSpentVnd: 0,
      remainingVnd: budgetVnd,
      items: const [],
    );
    return base.withItems(items);
  }

  @override
  Future<ExpensesOverview> overview(String tripId) async => _snapshot();

  @override
  Future<ExpensesOverview> setBudget(String tripId, int? budgetVnd) async {
    this.budgetVnd = budgetVnd;
    return _snapshot();
  }

  @override
  Future<ExpenseItem> add(String tripId, ExpenseDraft draft) async {
    final item = ExpenseItem(
      id: 'e${_next++}',
      title: draft.title,
      amountVnd: draft.amountVnd,
      spentOn: draft.spentOn,
      createdByName: 'An',
      createdAt: DateTime(2026, 12, 20, 12, _next),
    );
    items.add(item);
    return item;
  }

  @override
  Future<ExpenseItem> update(String tripId, String id, Map<String, dynamic> changes) async {
    final i = items.indexWhere((e) => e.id == id);
    final old = items[i];
    final updated = ExpenseItem(
      id: id,
      title: (changes['title'] as String?) ?? old.title,
      amountVnd: (changes['amount_vnd'] as int?) ?? old.amountVnd,
      spentOn: changes.containsKey('spent_on')
          ? parseApiDate(changes['spent_on'] as String)
          : old.spentOn,
      createdByName: old.createdByName,
      createdAt: old.createdAt,
    );
    items[i] = updated;
    return updated;
  }

  @override
  Future<void> remove(String tripId, String id) async => items.removeWhere((e) => e.id == id);
}

Future<(AppHarness, FakeExpensesRepository, FakeItineraryRepository)> openExpenses(
  WidgetTester tester, {
  String role = 'owner',
  int? budgetVnd,
  List<ExpenseItem> existing = const [],
}) async {
  final itinerary = FakeItineraryRepository(
    trip: tripJson(id: 't1', role: role),
  );
  final expenses = FakeExpensesRepository(budgetVnd: budgetVnd, items: existing);
  final harness = AppHarness(
    tester,
    today: DateTime(2026, 12, 20),
    overrides: [
      itineraryRepositoryProvider.overrideWithValue(itinerary),
      tripCacheProvider.overrideWithValue(MemoryTripCache()),
      tripsRepositoryProvider.overrideWithValue(FakeTripsRepository([tripJson(id: 't1')])),
      expensesRepositoryProvider.overrideWithValue(expenses),
    ],
  );
  await harness.open('/trips/t1');
  await harness.tapText('Chi tiêu');
  return (harness, expenses, itinerary);
}

void main() {
  testWidgets('expenses_set_budget_add_over_budget_edit_and_delete', (tester) async {
    final (h, repo, _) = await openExpenses(tester);
    expect(find.text('Đã chi: 0 đ'), findsOneWidget);
    expect(find.textContaining('Chưa có khoản chi nào'), findsOneWidget);

    await h.tapKey('expense.budget.edit');
    await h.enter('expense.budget.input', '3500000');
    final budgetField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('expense.budget.input')),
        matching: find.byType(TextField),
      ),
    );
    expect(budgetField.controller!.text, '3.500.000');
    await h.enter('expense.budget.input', '1000000');
    await h.tapKey('expense.budget.save');
    expect(find.text('Tổng quỹ: 1.000.000 đ'), findsOneWidget);
    expect(find.text('Còn lại 1.000.000 đ'), findsOneWidget);

    await h.tapKey('expense.add');
    await h.enter('expense.title', 'Cọc homestay');
    await h.enter('expense.amount', '600000');
    final amountField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('expense.amount')),
        matching: find.byType(TextField),
      ),
    );
    expect(amountField.controller!.text, '600.000');
    await h.tapKey('expense.save');
    expect(find.text('Cọc homestay'), findsOneWidget);
    expect(find.text('Đã chi: 600.000 đ'), findsOneWidget);
    expect(find.text('Còn lại 400.000 đ'), findsOneWidget);

    await h.tapKey('expense.add');
    await h.enter('expense.title', 'Vé xe');
    await h.enter('expense.amount', '500000');
    await h.tapKey('expense.save');
    expect(find.text('Đã chi: 1.100.000 đ'), findsOneWidget);
    expect(find.text('Vượt quỹ 100.000 đ'), findsOneWidget);

    await h.tapText('Vé xe');
    final editAmountField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const Key('expense.amount')),
        matching: find.byType(TextField),
      ),
    );
    expect(editAmountField.controller!.text, '500.000');
    await h.enter('expense.amount', '300000');
    await h.tapKey('expense.save');
    expect(find.text('Đã chi: 900.000 đ'), findsOneWidget);
    expect(find.text('Còn lại 100.000 đ'), findsOneWidget);

    await h.tapText('Vé xe');
    await h.tapKey('expense.delete');
    await h.tapKey('expense.confirmDelete');
    expect(find.text('Vé xe'), findsNothing);
    expect(find.text('Đã chi: 600.000 đ'), findsOneWidget);
    expect(find.text('Còn lại 400.000 đ'), findsOneWidget);
    expect(repo.items, hasLength(1));

    await h.tapKey('expense.budget.edit');
    await h.tapKey('expense.budget.clear');
    expect(find.text('Chưa đặt tổng quỹ cho chuyến đi này.'), findsOneWidget);
  });

  testWidgets('expenses_viewer_reads_only', (tester) async {
    final (h, _, _) = await openExpenses(
      tester,
      role: 'viewer',
      budgetVnd: 1000000,
      existing: [
        ExpenseItem(
          id: 'x',
          title: 'Ăn trưa',
          amountVnd: 250000,
          spentOn: DateTime(2026, 12, 20),
          createdByName: 'An',
          createdAt: DateTime(2026, 12, 20, 12),
        ),
      ],
    );
    expect(find.text('Tổng quỹ: 1.000.000 đ'), findsOneWidget);
    expect(find.text('Còn lại 750.000 đ'), findsOneWidget);
    expect(find.text('Ăn trưa'), findsOneWidget);
    expect(find.byKey(const Key('expense.add')), findsNothing);
    expect(find.byKey(const Key('expense.budget.edit')), findsNothing);

    await h.tapText('Ăn trưa');
    expect(find.text('Thêm bởi An'), findsOneWidget);
    expect(find.byKey(const Key('expense.save')), findsNothing);
    expect(find.byKey(const Key('expense.delete')), findsNothing);
  });

  testWidgets('expenses_auto_refreshes_on_15s_changes_poll', (tester) async {
    final (_, repo, itinerary) = await openExpenses(tester);
    expect(find.text('Đã chi: 0 đ'), findsOneWidget);

    repo.items.add(
      ExpenseItem(
        id: 'e99',
        title: 'Lẩu gà lá é',
        amountVnd: 450000,
        spentOn: DateTime(2026, 12, 20),
        createdByName: 'Bình',
        createdAt: DateTime(2026, 12, 20, 19),
      ),
    );
    itinerary.pending.add({
      'trip': null,
      'items': <Object>[],
      'deleted_item_ids': <String>[],
      'members_changed': false,
      'expenses_changed': true,
    });

    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();

    expect(find.text('Lẩu gà lá é'), findsOneWidget);
    expect(find.text('Đã chi: 450.000 đ'), findsOneWidget);
  });

  test('format_vnd_handles_zero_positive_and_negative', () {
    expect(formatVnd(0), '0 đ');
    expect(formatVnd(1250000), '1.250.000 đ');
    expect(formatVnd(-250000), '-250.000 đ');
  });

  test('vnd_input_formatter_formats_and_handles_dot_backspace', () {
    expect(formatVndDigits(''), '');
    expect(formatVndDigits('003500000'), '3.500.000');
    expect(parseVndInput('3.500.000'), 3500000);
    expect(parseVndInput(''), isNull);

    final formatter = VndInputFormatter();
    final typed = formatter.formatEditUpdate(
      const TextEditingValue(text: ''),
      const TextEditingValue(text: '3500000', selection: TextSelection.collapsed(offset: 7)),
    );
    expect(typed.text, '3.500.000');
    expect(typed.selection.baseOffset, 9);

    // Backspace right after the dot in '3.500' removes '3' and yields '500'.
    final backspacedDot = formatter.formatEditUpdate(
      const TextEditingValue(text: '3.500', selection: TextSelection.collapsed(offset: 2)),
      const TextEditingValue(text: '3500', selection: TextSelection.collapsed(offset: 1)),
    );
    expect(backspacedDot.text, '500');
    expect(backspacedDot.selection.baseOffset, 0);
  });
}
