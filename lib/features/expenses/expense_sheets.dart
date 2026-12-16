import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_error.dart';
import '../../core/format.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/primary_button.dart';
import 'expenses_repository.dart';

const _maxVnd = 1000000000000;

/// Set or clear the shared trip budget in a bottom sheet.
Future<bool?> showBudgetSheet(
  BuildContext context, {
  required String tripId,
  required int? currentBudget,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => BudgetFormSheet(tripId: tripId, currentBudget: currentBudget),
);

/// Add or edit an expense item in a bottom sheet.
Future<bool?> showExpenseForm(
  BuildContext context, {
  required String tripId,
  required DateTime defaultDate,
  ExpenseItem? item,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => ExpenseFormSheet(tripId: tripId, defaultDate: defaultDate, item: item),
);

/// Read-only view of an expense item, for viewers.
Future<void> showExpenseDetails(BuildContext context, ExpenseItem item) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            Text(
              formatVnd(item.amountVnd),
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.blue,
              ),
            ),
            const SizedBox(height: 10),
            Text('Ngày chi: ${formatDate(item.spentOn)}'),
            const SizedBox(height: 6),
            Text('Thêm bởi ${item.createdByName}', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      ),
    );

class BudgetFormSheet extends ConsumerStatefulWidget {
  const BudgetFormSheet({super.key, required this.tripId, required this.currentBudget});

  final String tripId;
  final int? currentBudget;

  @override
  ConsumerState<BudgetFormSheet> createState() => _BudgetFormSheetState();
}

class _BudgetFormSheetState extends ConsumerState<BudgetFormSheet> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: widget.currentBudget?.toString() ?? '');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save(int? budgetVnd) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      await ref.read(expensesProvider(widget.tripId).notifier).setBudget(budgetVnd);
      navigator.pop(true);
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  void _submit() {
    if (!_form.currentState!.validate() || _busy) return;
    _save(int.parse(_amount.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Quỹ chuyến đi', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              const Text(
                'Đặt tổng quỹ dự kiến của cả nhóm để theo dõi đã chi và số dư còn lại.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
              ),
              const SizedBox(height: 16),
              FormErrorBanner(_error),
              AppTextField(
                key: const Key('expense.budget.input'),
                controller: _amount,
                label: 'Mức quỹ (VND)',
                icon: Icons.account_balance_wallet_outlined,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                enabled: !_busy,
                onSubmitted: (_) => _submit(),
                validator: (value) {
                  final parsed = int.tryParse((value ?? '').trim());
                  if (parsed == null || parsed < 0 || parsed > _maxVnd) {
                    return 'Vui lòng nhập mức quỹ hợp lệ';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 20),
              PrimaryButton(
                key: const Key('expense.budget.save'),
                label: 'Lưu mức quỹ',
                busy: _busy,
                onPressed: _submit,
              ),
              if (widget.currentBudget != null) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  key: const Key('expense.budget.clear'),
                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  onPressed: _busy ? null : () => _save(null),
                  icon: const Icon(Icons.close),
                  label: const Text('Bỏ đặt mức quỹ'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class ExpenseFormSheet extends ConsumerStatefulWidget {
  const ExpenseFormSheet({super.key, required this.tripId, required this.defaultDate, this.item});

  final String tripId;
  final DateTime defaultDate;
  final ExpenseItem? item;

  @override
  ConsumerState<ExpenseFormSheet> createState() => ExpenseFormSheetState();
}

class ExpenseFormSheetState extends ConsumerState<ExpenseFormSheet> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _amount = TextEditingController();
  late DateTime _spentOn;
  bool _busy = false;
  String? _error;

  bool get _editing => widget.item != null;

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    if (item != null) {
      _title.text = item.title;
      _amount.text = '${item.amountVnd}';
      _spentOn = item.spentOn;
    } else {
      _spentOn = widget.defaultDate;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  /// Exposed for tests that exercise date selection without driving the calendar dialog.
  void setDate(DateTime date) =>
      setState(() => _spentOn = DateTime(date.year, date.month, date.day));

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _spentOn,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) setDate(picked);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate() || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final draft = ExpenseDraft(
      title: _title.text.trim(),
      amountVnd: int.parse(_amount.text.trim()),
      spentOn: _spentOn,
    );
    final navigator = Navigator.of(context);
    final notifier = ref.read(expensesProvider(widget.tripId).notifier);
    try {
      if (widget.item case final existing?) {
        await notifier.updateExpense(existing, draft);
      } else {
        await notifier.add(draft);
      }
      navigator.pop(true);
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _delete() async {
    final item = widget.item;
    if (item == null || _busy) return;
    final navigator = Navigator.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xoá khoản chi này?'),
        content: Text('"${item.title}" sẽ bị xoá khỏi quỹ chi tiêu của chuyến đi.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Huỷ')),
          FilledButton(
            key: const Key('expense.confirmDelete'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xoá'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(expensesProvider(widget.tripId).notifier).remove(item);
      navigator.pop(true);
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _editing ? 'Sửa khoản chi' : 'Thêm khoản chi',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              FormErrorBanner(_error),
              AppTextField(
                key: const Key('expense.title'),
                controller: _title,
                label: 'Tên khoản chi',
                icon: Icons.receipt_long_outlined,
                maxLength: 120,
                textInputAction: TextInputAction.next,
                enabled: !_busy,
                validator: (v) => (v ?? '').trim().isEmpty ? 'Vui lòng nhập tên khoản chi' : null,
              ),
              const SizedBox(height: 12),
              AppTextField(
                key: const Key('expense.amount'),
                controller: _amount,
                label: 'Số tiền (VND)',
                icon: Icons.payments_outlined,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                enabled: !_busy,
                onSubmitted: (_) => _save(),
                validator: (value) {
                  final parsed = int.tryParse((value ?? '').trim());
                  if (parsed == null || parsed <= 0 || parsed > _maxVnd) {
                    return 'Vui lòng nhập số tiền lớn hơn 0';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              InkWell(
                key: const Key('expense.date'),
                borderRadius: BorderRadius.circular(14),
                onTap: _busy ? null : _pickDate,
                child: InputDecorator(
                  decoration: const InputDecoration(
                    labelText: 'Ngày chi',
                    prefixIcon: Icon(Icons.event),
                    border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                  ),
                  child: Text(formatDate(_spentOn)),
                ),
              ),
              const SizedBox(height: 20),
              PrimaryButton(
                key: const Key('expense.save'),
                label: _editing ? 'Lưu' : 'Thêm khoản chi',
                busy: _busy,
                onPressed: _save,
              ),
              if (_editing) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  key: const Key('expense.delete'),
                  style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
                  onPressed: _busy ? null : _delete,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Xoá khoản chi'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
