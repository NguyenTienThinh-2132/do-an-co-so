import 'package:flutter/material.dart';

import '../../../app/theme/app_theme.dart';
import '../../../core/widgets/money_text.dart';
import '../../dashboard/domain/dashboard_repository.dart';
import '../../dashboard/presentation/widgets/dashboard_cards.dart';
import '../../jars/domain/jar_repository.dart';
import '../../receipts/domain/expense_reconciliation.dart';
import '../application/bank_drafts.dart';
import '../domain/bank_category.dart';
import 'bank_draft_editor.dart';

typedef BankDraft = Map<String, Object?>;

/// Các khoản đọc từ thông báo ngân hàng, chưa tính vào số dư cho tới khi ghi.
class PendingBankList extends StatefulWidget {
  const PendingBankList({
    super.key,
    required this.drafts,
    required this.visible,
    this.onReview,
    this.limit,
    this.onShowAll,
  });
  final BankDrafts drafts;
  final bool visible;

  /// Mở biểu mẫu khoản chi để chọn hũ, danh mục và đối soát.
  final Future<void> Function(BankDraft draft)? onReview;
  final int? limit;
  final VoidCallback? onShowAll;

  @override
  State<PendingBankList> createState() => _PendingBankListState();
}

class _PendingBankListState extends State<PendingBankList> {
  bool _busy = false;
  String? _message, _messageKey;

  /// Báo kết quả ngay dưới khoản [key], hoặc cuối danh sách khi không có khóa.
  Future<void> _run(Future<String?> Function() action, [String? key]) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
      _messageKey = key;
    });
    String? message;
    try {
      message = await action();
    } on FinanceRuleException catch (failure) {
      message = failure.message;
    } on FormatException catch (failure) {
      message = failure.message;
    } catch (_) {
      message = 'Chưa làm được. Khoản này vẫn được giữ, bạn thử lại nhé.';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _message = message;
      });
    }
  }

  Future<void> _record(BankDraft draft) => _run(() async {
    final result = await widget.drafts.record(draft['key'] as String);
    if (result == BankRecordResult.saved) return null;
    if (widget.onReview != null) await widget.onReview!(draft);
    return widget.onReview == null
        ? 'Sổ đã có khoản giống. Hãy kiểm tra trước khi ghi.'
        : null;
  }, draft['key'] as String);

  Future<void> _recordAll() => _run(() async {
    var saved = 0, left = 0;
    String? reason;
    for (final draft in widget.drafts.pending) {
      if (!widget.drafts.canRecord(draft)) continue;
      try {
        final result = await widget.drafts.record(draft['key'] as String);
        if (result == BankRecordResult.saved) {
          saved++;
        } else {
          left++;
          reason = 'sổ đã có khoản giống';
        }
      } on FinanceWriteUncertain {
        rethrow;
      } on FinanceRuleException catch (failure) {
        left++;
        reason = failure.message;
      }
    }
    return left == 0
        ? 'Đã ghi $saved khoản.'
        : 'Đã ghi $saved khoản, còn $left khoản cần xem lại: $reason';
  });

  Future<void> _open(BankDraft draft) async {
    if (draft['state'] == 'draft' &&
        draft['direction'] == 'expense' &&
        widget.onReview != null) {
      return _run(() async {
        await widget.onReview!(draft);
        return null;
      }, draft['key'] as String);
    }
    final edited = await showDialog<BankDraft>(
      context: context,
      builder: (_) => BankDraftEditor(draft: draft),
    );
    if (edited == null || !mounted) return;
    await _run(() async {
      await widget.drafts.change(edited);
      return null;
    }, draft['key'] as String);
  }

  Widget _row(BankDraft draft) {
    final income = draft['direction'] == 'income';
    final saving = draft['state'] == 'saving';
    final (icon, color, label) = categoryAppearance(
      income ? FinanceCategory.other : bankDraftCategory(draft),
    );
    final at = DateTime.parse(draft['occurredAt'] as String).toLocal();
    final amount = draft['amount'] as int;
    final tint = income ? AppColors.green : color;
    final (title, content) = _texts(draft);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          onTap: _busy ? null : () => _open(draft),
          leading: Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              income ? Icons.account_balance_outlined : icon,
              color: tint,
              size: 21,
            ),
          ),
          title: Text(
            widget.visible ? title : 'Giao dịch ngân hàng',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${income ? 'Tiền vào' : label} · ${at.day}/${at.month} · '
                '${saving ? 'Chưa rõ kết quả' : 'Chờ xác nhận'}',
                style: const TextStyle(fontSize: 10, color: AppColors.primary),
              ),
              if (content.isNotEmpty)
                Text(
                  widget.visible ? content : 'Nội dung đã ẩn',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, color: AppColors.muted),
                ),
            ],
          ),
          trailing: MoneyText(
            income ? amount : -amount,
            visible: widget.visible,
            signed: true,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: income ? AppColors.green : AppColors.ink,
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (!saving)
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        await widget.drafts.skip(draft['key'] as String);
                        return null;
                      }, draft['key'] as String),
                child: const Text('Bỏ qua'),
              ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _busy || !widget.drafts.canRecord(draft)
                  ? null
                  : () => _record(draft),
              child: Text(saving ? 'Thử lại' : 'Ghi'),
            ),
          ],
        ),
        if (_message != null && _messageKey == draft['key']) _notice(),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _notice() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      _message!,
      style: TextStyle(
        fontSize: 12,
        color: _messageKey == null
            ? AppColors.primary
            : Theme.of(context).colorScheme.error,
      ),
    ),
  );

  /// Tên lấy từ chính nội dung thì hiện tên ngân hàng để không lặp hai dòng.
  (String, String) _texts(BankDraft draft) {
    final title = draft['title'] as String;
    final content = (draft['note'] as String? ?? '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return content.startsWith(title)
        ? ('Giao dịch ${draft['bank'] ?? 'ngân hàng'}', content)
        : (title, content);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.drafts,
    builder: (context, _) {
      final all = widget.drafts.pending;
      final rows = widget.limit == null ? all : all.take(widget.limit!);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final draft in rows) ...[_row(draft), const Divider(height: 1)],
          if (_message != null &&
              !rows.any((draft) => draft['key'] == _messageKey))
            _notice(),
          if (widget.limit == null && all.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Text('Không còn khoản nào chờ xác nhận.'),
            ),
          if (widget.limit == null && all.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: FilledButton.tonal(
                onPressed: _busy ? null : _recordAll,
                child: Text(
                  _busy ? 'Đang ghi...' : 'Ghi tất cả ${all.length} khoản',
                ),
              ),
            ),
          if (widget.limit != null && all.length > widget.limit!)
            TextButton(
              onPressed: widget.onShowAll,
              child: Text('Xem ${all.length} khoản chờ xác nhận'),
            ),
        ],
      );
    },
  );
}

/// Dải nhắc ngay dưới số dư, ẩn khi không có khoản chờ.
class PendingBankBanner extends StatelessWidget {
  const PendingBankBanner({
    super.key,
    required this.drafts,
    required this.onTap,
  });
  final BankDrafts drafts;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: drafts,
    builder: (context, _) => drafts.pending.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Material(
              color: AppColors.lilac,
              borderRadius: BorderRadius.circular(16),
              child: ListTile(
                onTap: onTap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                leading: const Icon(
                  Icons.mark_email_unread_outlined,
                  color: AppColors.primary,
                ),
                title: Text(
                  '${drafts.pending.length} khoản ngân hàng chờ xác nhận',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
                subtitle: const Text(
                  'Chưa tính vào số dư',
                  style: TextStyle(fontSize: 11),
                ),
                trailing: const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.primary,
                ),
              ),
            ),
          ),
  );
}
