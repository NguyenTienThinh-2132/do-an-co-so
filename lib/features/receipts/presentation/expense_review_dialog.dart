import 'package:flutter/material.dart';

import '../../../core/utils/money_format.dart';
import '../application/expense_capture.dart';
import '../domain/expense_reconciliation.dart';

class ExpenseReviewChoice {
  const ExpenseReviewChoice({this.target, this.pending, this.widen = false});
  final ExpenseMatch? target;
  final BankExpense? pending;
  final bool widen;
}

String _two(int value) => value.toString().padLeft(2, '0');

/// Always day first, whatever the app locale is.
String wallDayLabel(DateTime wall) =>
    '${_two(wall.day)}/${_two(wall.month)}/${wall.year}';

String vietnamTimeLabel(DateTime instant) {
  final wall = vietnamWallClock(instant);
  return '${wallDayLabel(wall)} · ${_two(wall.hour)}:${_two(wall.minute)}';
}

Future<ExpenseReviewChoice?> showExpenseReview(
  BuildContext context, {
  required int amount,
  required String day,
  required List<ExpenseMatch> matches,
  required List<BankExpense> pending,
  required bool includeNearby,
  required BankExpense? selectedBank,
}) => showDialog<ExpenseReviewChoice>(
  context: context,
  builder: (context) => AlertDialog(
    scrollable: true,
    title: const Text('Đối soát khoản chi'),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${formatVnd(amount)} · $day'),
        if (selectedBank != null) Text('Nguồn đã chọn: ${selectedBank.bank}'),
        const SizedBox(height: 12),
        if (matches.isEmpty && pending.isEmpty)
          const Text('Chưa tìm thấy khoản chi tương tự trong phạm vi đã chọn.'),
        if (matches.isNotEmpty) const Text('Khoản chi đã ghi'),
        for (final match in matches)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(match.title),
            subtitle: Text(
              '${formatVnd(match.amount)} · ${vietnamTimeLabel(match.occurredAt)}'
              '${match.sourceKinds.contains(ExpenseEvidenceKind.bank) ? '\nĐã có nguồn ngân hàng' : ''}'
              '${match.sourceKinds.contains(ExpenseEvidenceKind.receipt) ? '\nĐã có hóa đơn' : ''}',
            ),
            trailing: const Text('Ghép'),
            onTap: () =>
                Navigator.pop(context, ExpenseReviewChoice(target: match)),
          ),
        if (pending.isNotEmpty) const Text('Thông báo trừ tiền đang chờ'),
        for (final bank in pending)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(bank.bank),
            subtitle: Text(
              '${bank.title}\n'
              '${bank.occurredAt == null ? 'Chưa có ngày giao dịch' : vietnamTimeLabel(bank.occurredAt!)}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                Navigator.pop(context, ExpenseReviewChoice(pending: bank)),
          ),
        if (!includeNearby)
          TextButton.icon(
            onPressed: () =>
                Navigator.pop(context, const ExpenseReviewChoice(widen: true)),
            icon: const Icon(Icons.date_range_outlined),
            label: const Text('Tìm thêm trong 3 ngày trước và sau'),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Quay lại'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, const ExpenseReviewChoice()),
        child: Text(
          matches.isEmpty && pending.isEmpty
              ? 'Ghi một khoản chi'
              : 'Xác nhận là khoản chi riêng',
        ),
      ),
    ],
  ),
);
