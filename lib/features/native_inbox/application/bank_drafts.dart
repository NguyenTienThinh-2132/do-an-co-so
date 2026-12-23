import 'package:flutter/foundation.dart';

import '../../dashboard/domain/dashboard_repository.dart';
import '../../jars/domain/jar_repository.dart';
import '../../receipts/domain/expense_reconciliation.dart';
import '../domain/bank_category.dart';
import '../domain/bank_notification_parser.dart';
import '../domain/native_event.dart';

abstract interface class BankDraftStore {
  Future<List<Map<String, Object?>>> list();
  Future<void> stage(Map<String, Object?> draft);
  Future<void> change(Map<String, Object?> draft, String expected);
}

/// Kết quả bấm Ghi: đã lưu, hoặc sổ đã có khoản giống cần người dùng xem lại.
enum BankRecordResult { saved, similar }

class BankDrafts extends ChangeNotifier {
  BankDrafts(this.store, this.writer, {this.editor, this.reconciler});

  final BankDraftStore store;
  final ExpenseWriter? writer;
  final TransactionEditor? editor;
  final ExpenseReconciler? reconciler;
  final Set<String> _saving = {};
  List<Map<String, Object?>> _pending = const [];
  bool _disposed = false;

  /// Các khoản chờ xác nhận, mới nhất trước.
  List<Map<String, Object?>> get pending => _pending;

  Future<void> reload() async {
    try {
      final rows = await store.list();
      if (_disposed) return;
      _pending = List.unmodifiable(rows);
      notifyListeners();
    } catch (_) {
      // Giữ danh sách cũ, lần mở lại sau sẽ đọc lại.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  bool canRecord(Map<String, Object?> draft) =>
      draft['direction'] == 'income' ? editor != null : writer != null;

  Future<void> change(Map<String, Object?> draft) async {
    await store.change(draft, 'draft');
    await reload();
  }

  Future<void> skip(String key) => change({'key': key, 'state': 'skipped'});

  /// Ghi một khoản. Khoản chi giống một giao dịch cùng ngày thì chưa ghi, tránh
  /// tính hai lần khi đã nhập tay hoặc quét hóa đơn.
  Future<BankRecordResult> record(String key) async {
    final draft = _pending.where((row) => row['key'] == key).firstOrNull;
    final ledger = reconciler;
    if (draft != null &&
        ledger != null &&
        draft['state'] == 'draft' &&
        draft['direction'] == 'expense') {
      final day = vietnamDay(DateTime.parse(draft['occurredAt'] as String));
      final known = draft['estimatedDate'] != true;
      final result = await ledger.findExpenseMatches(
        amount: draft['amount'] as int,
        day: day,
        includeNearby: false,
        evidence: [
          ExpenseEvidence(
            kind: ExpenseEvidenceKind.bank,
            key: key.replaceFirst('bank:', ''),
            day: known ? day : null,
            timeKnown: known,
          ),
        ],
      );
      if (result.linked != null) {
        // Thông báo này đã gắn với một khoản trong sổ, chỉ đóng bản nháp.
        await change({...draft, 'state': 'saved'});
        return BankRecordResult.saved;
      }
      if (result.matches.isNotEmpty) {
        return BankRecordResult.similar;
      }
    }
    await confirm(key);
    return BankRecordResult.saved;
  }

  Future<bool> stage(NativeEvent event) async {
    final parsed = const BankNotificationParser().parse(event);
    if (parsed.status != BankNoticeStatus.parsed) return false;
    final source = event.data['sourceKey'];
    final key =
        'bank:${source is String && source.isNotEmpty ? source : event.id}';
    final posted = event.data['postedAt'];
    final date =
        parsed.transactionAt ??
        (posted is int
            ? DateTime.fromMillisecondsSinceEpoch(posted, isUtc: true)
            : event.receivedAt);
    final note = parsed.description;
    final content = note?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
    await store.stage({
      'key': key,
      'state': 'draft',
      'title': content.isEmpty
          ? 'Giao dịch ${event.data['bankName'] ?? 'ngân hàng'}'
          : String.fromCharCodes(content.runes.take(60)),
      'bank': event.data['bankName'],
      'amount': parsed.amountVnd,
      'note': note != null && note.length <= 500 ? note : null,
      'direction': parsed.direction!.name,
      if (parsed.direction == BankMoneyDirection.expense) ...{
        'category': classifyBankExpense(note).name,
        'categoryAuto': true,
      },
      'occurredAt': date.toUtc().toIso8601String(),
      'estimatedDate': parsed.transactionAt == null,
    });
    await reload();
    return true;
  }

  Future<void> confirm(String key) async {
    if (!_saving.add(key)) return;
    try {
      final draft = (await store.list())
          .where((row) => row['key'] == key)
          .firstOrNull;
      if (draft == null) return;
      if (!canRecord(draft)) {
        throw StateError('Chưa có API ghi giao dịch này.');
      }
      final income = draft['direction'] == 'income';
      final title = (draft['title'] as String).trim();
      final amount = draft['amount'] as int;
      final date = DateTime.parse(draft['occurredAt'] as String);
      if (title.isEmpty ||
          title.length > 80 ||
          amount <= 0 ||
          amount > 999999999999) {
        throw const FormatException(
          'Cần tên giao dịch và số tiền từ 1 đến 999.999.999.999 VND.',
        );
      }
      final category = income
          ? FinanceCategory.other
          : bankDraftCategory(draft);
      final frozen = {
        ...draft,
        'title': title,
        'category': category.name,
        'state': 'saving',
      };
      if (draft['state'] == 'draft') await store.change(frozen, 'draft');
      try {
        final entry = ExpenseDraft(
          title: title,
          amount: amount,
          category: category,
          occurredAt: date,
          requestId: key,
          note: draft['note'] as String?,
        );
        await (income
            ? editor!.recordIncome(entry)
            : writer!.recordExpense(entry));
      } on FinanceRuleException catch (error) {
        // Mọi lỗi 4xx đều bị từ chối trước khi ghi sổ, trả về nháp để sửa.
        final status = error.statusCode ?? 0;
        if (status >= 400 && status < 500) {
          await store.change({...frozen, 'state': 'draft'}, 'saving');
        }
        rethrow;
      }
      await store.change({'key': key, 'state': 'saved'}, 'saving');
    } finally {
      _saving.remove(key);
      await reload();
    }
  }
}
