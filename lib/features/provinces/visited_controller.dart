import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'visited_repository.dart';

/// Visited provinces by code. Toggling updates the map at once and undoes the change if the
/// server refuses (the error is rethrown for a snackbar).
class VisitedController extends AsyncNotifier<Map<String, VisitedProvince>> {
  @override
  Future<Map<String, VisitedProvince>> build() async {
    final rows = await ref.read(visitedRepositoryProvider).list();
    return {for (final row in rows) row.code: row};
  }

  Future<void> toggle(String code) async {
    final before = state.value ?? const {};
    final wasVisited = before.containsKey(code);
    final after = Map.of(before);
    if (wasVisited) {
      after.remove(code);
    } else {
      after[code] = VisitedProvince(code: code, source: 'manual');
    }
    state = AsyncData(after);
    try {
      final repo = ref.read(visitedRepositoryProvider);
      await (wasVisited ? repo.unmark(code) : repo.mark(code));
    } catch (_) {
      state = AsyncData(before);
      rethrow;
    }
  }
}

final visitedControllerProvider =
    AsyncNotifierProvider<VisitedController, Map<String, VisitedProvince>>(VisitedController.new);
