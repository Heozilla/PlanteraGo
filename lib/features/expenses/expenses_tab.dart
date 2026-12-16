import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../itinerary/models.dart';
import '../itinerary/trip_detail_controller.dart';
import 'expense_sheets.dart';
import 'expenses_repository.dart';

/// "Chi tiêu" tab: shared trip budget and expense entries.
class ExpensesTab extends ConsumerWidget {
  const ExpensesTab({super.key, required this.detail});

  final TripDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (detail.offline) {
      return const _Message(icon: Icons.cloud_off, text: 'Cần có mạng để xem quỹ chi tiêu.');
    }
    final tripId = detail.trip.id;
    final async = ref.watch(expensesProvider(tripId));
    return switch (async) {
      AsyncData(:final value) => _content(context, ref, value),
      AsyncError() => _Message(
        icon: Icons.error_outline,
        text: 'Không tải được quỹ chi tiêu. Kéo xuống để thử lại.',
        onRefresh: () => ref.refresh(expensesProvider(tripId).future),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }

  Widget _content(BuildContext context, WidgetRef ref, ExpensesOverview overview) {
    final tripId = detail.trip.id;
    final estimated = totalCost(detail.items.values);
    final canEdit = detail.canEdit;
    final items = overview.items;

    return RefreshIndicator(
      onRefresh: () => ref.read(expensesProvider(tripId).notifier).refresh(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
        children: [
          _BudgetSummaryCard(
            overview: overview,
            estimatedCostVnd: estimated,
            canEdit: canEdit,
            onEditBudget: () =>
                showBudgetSheet(context, tripId: tripId, currentBudget: overview.budgetVnd),
          ),
          const SizedBox(height: 18),
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 8),
            child: Text(
              items.isEmpty ? 'Khoản chi' : 'Khoản chi (${items.length})',
              style: Theme.of(context).textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
            ),
          ),
          if (items.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  const Icon(Icons.receipt_long_outlined, size: 36, color: AppColors.blue),
                  const SizedBox(height: 10),
                  Text(
                    canEdit
                        ? 'Chưa có khoản chi nào. Ghi lại các khoản chi chung của nhóm.'
                        : 'Chưa có khoản chi nào.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textSecondary, height: 1.4),
                  ),
                ],
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.border),
                boxShadow: AppColors.cardShadows,
              ),
              clipBehavior: Clip.antiAlias,
              child: Material(
                color: Colors.transparent,
                child: Column(
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 68),
                      _ExpenseTile(
                        item: items[i],
                        onTap: () => canEdit
                            ? showExpenseForm(
                                context,
                                tripId: tripId,
                                defaultDate: items[i].spentOn,
                                item: items[i],
                              )
                            : showExpenseDetails(context, items[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BudgetSummaryCard extends StatelessWidget {
  const _BudgetSummaryCard({
    required this.overview,
    required this.estimatedCostVnd,
    required this.canEdit,
    required this.onEditBudget,
  });

  final ExpensesOverview overview;
  final int? estimatedCostVnd;
  final bool canEdit;
  final VoidCallback onEditBudget;

  @override
  Widget build(BuildContext context) {
    final budget = overview.budgetVnd;
    final spent = overview.totalSpentVnd;
    final remaining = overview.remainingVnd;
    final over = remaining != null && remaining < 0;
    final progress = budget == null
        ? 0.0
        : budget == 0
        ? (spent > 0 ? 1.0 : 0.0)
        : (spent / budget).clamp(0.0, 1.0);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
        boxShadow: AppColors.cardShadows,
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.account_balance_wallet_outlined, color: AppColors.blue, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Quỹ chuyến đi',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (canEdit)
                TextButton.icon(
                  key: const Key('expense.budget.edit'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  ),
                  onPressed: onEditBudget,
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: Text(budget == null ? 'Đặt quỹ' : 'Sửa quỹ'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Đã chi: ${formatVnd(spent)}',
            key: const Key('expense.totalSpent'),
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          if (budget != null) ...[
            const SizedBox(height: 6),
            Text(
              'Tổng quỹ: ${formatVnd(budget)}',
              style: const TextStyle(color: AppColors.textSecondary, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                backgroundColor: AppColors.border,
                valueColor: AlwaysStoppedAnimation<Color>(
                  over ? AppColors.accentOrange : AppColors.blue,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Builder(
              builder: (context) {
                final rem = remaining ?? (budget - spent);
                return Text(
                  rem < 0 ? 'Vượt quỹ ${formatVnd(-rem)}' : 'Còn lại ${formatVnd(rem)}',
                  key: const Key('expense.remaining'),
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: rem < 0 ? AppColors.accentOrange : const Color(0xFF15803D),
                  ),
                );
              },
            ),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Chưa đặt tổng quỹ cho chuyến đi này.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
            ),
          if (estimatedCostVnd != null) ...[
            const SizedBox(height: 8),
            Text(
              'Dự kiến theo lịch trình: ${formatVnd(estimatedCostVnd!)}',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }
}

class _ExpenseTile extends StatelessWidget {
  const _ExpenseTile({required this.item, required this.onTap});

  final ExpenseItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: Key('expense.item.${item.id}'),
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.payments_outlined, color: AppColors.blue, size: 20),
      ),
      title: Text(
        item.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.textPrimary),
      ),
      subtitle: Text(
        '${formatDate(item.spentOn)} · Thêm bởi ${item.createdByName}',
        style: const TextStyle(color: AppColors.textSecondary, fontSize: 12.5),
      ),
      trailing: Text(
        formatVnd(item.amountVnd),
        style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.textPrimary),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.onRefresh});

  final IconData icon;
  final String text;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final body = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(32),
      children: [
        const SizedBox(height: 40),
        Icon(icon, size: 40, color: AppColors.blue),
        const SizedBox(height: 12),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textSecondary, height: 1.4),
        ),
      ],
    );
    return onRefresh == null ? body : RefreshIndicator(onRefresh: onRefresh!, child: body);
  }
}
