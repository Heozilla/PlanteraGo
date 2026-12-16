import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/format.dart';
import '../itinerary/trip_detail_controller.dart';

/// One expense entry in a trip's shared budget log.
class ExpenseItem {
  const ExpenseItem({
    required this.id,
    required this.title,
    required this.amountVnd,
    required this.spentOn,
    required this.createdByName,
    required this.createdAt,
  });

  final String id;
  final String title;
  final int amountVnd;
  final DateTime spentOn;
  final String createdByName;
  final DateTime createdAt;

  factory ExpenseItem.fromJson(Map<String, dynamic> json) => ExpenseItem(
    id: json['id'] as String,
    title: json['title'] as String,
    amountVnd: json['amount_vnd'] as int,
    spentOn: parseApiDate(json['spent_on'] as String),
    createdByName: json['created_by_name'] as String,
    createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
  );
}

/// Overview of a trip's budget and expense items.
class ExpensesOverview {
  const ExpensesOverview({
    required this.budgetVnd,
    required this.totalSpentVnd,
    required this.remainingVnd,
    required this.items,
  });

  final int? budgetVnd;
  final int totalSpentVnd;
  final int? remainingVnd;
  final List<ExpenseItem> items;

  factory ExpensesOverview.fromJson(Map<String, dynamic> json) => ExpensesOverview(
    budgetVnd: json['budget_vnd'] as int?,
    totalSpentVnd: json['total_spent_vnd'] as int,
    remainingVnd: json['remaining_vnd'] as int?,
    items: [
      for (final row in json['items'] as List<dynamic>)
        ExpenseItem.fromJson(row as Map<String, dynamic>),
    ],
  );

  ExpensesOverview withItems(List<ExpenseItem> next, {int? budgetVnd, bool updateBudget = false}) {
    final sorted = [...next]..sort(_compareExpenses);
    final budget = updateBudget ? budgetVnd : this.budgetVnd;
    final total = sorted.fold<int>(0, (sum, item) => sum + item.amountVnd);
    return ExpensesOverview(
      budgetVnd: budget,
      totalSpentVnd: total,
      remainingVnd: budget == null ? null : budget - total,
      items: sorted,
    );
  }
}

int _compareExpenses(ExpenseItem a, ExpenseItem b) {
  final byDate = b.spentOn.compareTo(a.spentOn);
  if (byDate != 0) return byDate;
  final byCreated = b.createdAt.compareTo(a.createdAt);
  return byCreated != 0 ? byCreated : b.id.compareTo(a.id);
}

/// Input fields for creating or updating an expense entry.
class ExpenseDraft {
  const ExpenseDraft({required this.title, required this.amountVnd, required this.spentOn});

  final String title;
  final int amountVnd;
  final DateTime spentOn;

  Map<String, dynamic> toCreate() => {
    'title': title,
    'amount_vnd': amountVnd,
    'spent_on': apiDate(spentOn),
  };

  Map<String, dynamic> changesFrom(ExpenseItem item) => {
    if (title != item.title) 'title': title,
    if (amountVnd != item.amountVnd) 'amount_vnd': amountVnd,
    if (spentOn != item.spentOn) 'spent_on': apiDate(spentOn),
  };
}

/// `/trips/{id}/expenses`. Every method throws [ApiError].
class ExpensesRepository {
  ExpensesRepository(this._dio);

  final Dio _dio;

  Future<ExpensesOverview> overview(String tripId) => apiCall(() async {
    final response = await _dio.get<Map<String, dynamic>>('/trips/$tripId/expenses');
    return ExpensesOverview.fromJson(response.data!);
  });

  Future<ExpensesOverview> setBudget(String tripId, int? budgetVnd) => apiCall(() async {
    final response = await _dio.put<Map<String, dynamic>>(
      '/trips/$tripId/expenses/budget',
      data: {'budget_vnd': budgetVnd},
    );
    return ExpensesOverview.fromJson(response.data!);
  });

  Future<ExpenseItem> add(String tripId, ExpenseDraft draft) => apiCall(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/trips/$tripId/expenses',
      data: draft.toCreate(),
    );
    return ExpenseItem.fromJson(response.data!);
  });

  Future<ExpenseItem> update(String tripId, String id, Map<String, dynamic> changes) =>
      apiCall(() async {
        final response = await _dio.patch<Map<String, dynamic>>(
          '/trips/$tripId/expenses/$id',
          data: changes,
        );
        return ExpenseItem.fromJson(response.data!);
      });

  Future<void> remove(String tripId, String id) =>
      apiCall(() => _dio.delete<void>('/trips/$tripId/expenses/$id'));
}

final expensesRepositoryProvider = Provider<ExpensesRepository>(
  (ref) => ExpensesRepository(ref.watch(apiClientProvider)),
);

/// A trip's shared budget and expense log.
class ExpensesController extends AsyncNotifier<ExpensesOverview> {
  ExpensesController(this.tripId);

  final String tripId;

  ExpensesRepository get _repo => ref.read(expensesRepositoryProvider);

  @override
  Future<ExpensesOverview> build() {
    ref.listen<int?>(tripDetailProvider(tripId).select((s) => s.value?.expensesRevision), (
      previous,
      next,
    ) {
      if (previous != null && next != null && next > previous) {
        unawaited(_silentRefresh());
      }
    });
    return ref.watch(expensesRepositoryProvider).overview(tripId);
  }

  Future<void> _silentRefresh() async {
    try {
      await refresh();
    } on Object {
      // Ignore transient network errors during background poll; next poll retries.
    }
  }

  Future<void> refresh() async => state = AsyncData(await _repo.overview(tripId));

  Future<void> setBudget(int? budgetVnd) async {
    state = AsyncData(await _repo.setBudget(tripId, budgetVnd));
  }

  Future<void> add(ExpenseDraft draft) async {
    final saved = await _repo.add(tripId, draft);
    final current = state.value;
    if (current == null) {
      await refresh();
      return;
    }
    state = AsyncData(current.withItems([...current.items, saved]));
  }

  Future<void> updateExpense(ExpenseItem item, ExpenseDraft draft) async {
    final changes = draft.changesFrom(item);
    if (changes.isEmpty) return;
    final saved = await _repo.update(tripId, item.id, changes);
    final current = state.value;
    if (current == null) {
      await refresh();
      return;
    }
    state = AsyncData(
      current.withItems([for (final i in current.items) i.id == saved.id ? saved : i]),
    );
  }

  Future<void> remove(ExpenseItem item) async {
    await _repo.remove(tripId, item.id);
    final current = state.value;
    if (current == null) {
      await refresh();
      return;
    }
    state = AsyncData(current.withItems([...current.items.where((i) => i.id != item.id)]));
  }
}

final expensesProvider = AsyncNotifierProvider.autoDispose
    .family<ExpensesController, ExpensesOverview, String>(ExpensesController.new);
