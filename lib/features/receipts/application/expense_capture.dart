import '../../../core/types/result.dart';
import '../../dashboard/domain/dashboard_repository.dart';
import '../../native_inbox/application/bank_drafts.dart';
import '../../native_inbox/domain/bank_category.dart';
import '../../native_inbox/domain/bank_notification_parser.dart';
import '../../native_inbox/domain/native_event.dart';
import '../../native_inbox/domain/native_inbox_port.dart';
import '../data/receipt_scanner.dart';
import '../domain/expense_reconciliation.dart';

class BankExpense {
  const BankExpense._(
    this.event,
    this.amount,
    this.bank,
    this.title,
    this.occurredAt, {
    this.draftKey,
    this.note,
    this.estimatedDate = false,
    this.category = FinanceCategory.other,
  });
  final NativeEvent? event;
  final int amount;
  final String bank, title;
  final DateTime? occurredAt;
  final String? draftKey, note;
  final bool estimatedDate;
  final FinanceCategory category;

  static BankExpense? fromDraft(Map<String, Object?> draft) {
    if (draft['state'] != 'draft' || draft['direction'] != 'expense') {
      return null;
    }
    return BankExpense._(
      null,
      draft['amount'] as int,
      'Ngân hàng',
      draft['title'] as String,
      DateTime.parse(draft['occurredAt'] as String),
      draftKey: draft['key'] as String,
      note: draft['note'] as String?,
      estimatedDate: draft['estimatedDate'] == true,
      category: bankDraftCategory(draft),
    );
  }

  static BankExpense? fromEvent(NativeEvent event) {
    final reading = const BankNotificationParser().parse(event);
    final amount = reading.amountVnd;
    if (reading.status != BankNoticeStatus.parsed ||
        reading.direction != BankMoneyDirection.expense ||
        amount == null ||
        amount <= 0 ||
        amount > 999999999999) {
      return null;
    }
    final bank = event.data['bankName'];
    final title = reading.description?.trim();
    return BankExpense._(
      event,
      amount,
      bank is String ? bank : 'Ngân hàng',
      title == null || title.isEmpty ? 'Khoản chi ngân hàng' : title,
      reading.transactionAt,
      category: classifyBankExpense(reading.description),
    );
  }

  ExpenseEvidence get evidence {
    final fingerprint = event?.data['sourceKey'];
    return ExpenseEvidence(
      kind: ExpenseEvidenceKind.bank,
      key: draftKey != null
          ? draftKey!.substring('bank:'.length)
          : (fingerprint is String && fingerprint.isNotEmpty
                ? fingerprint
                : event!.id),
      day: occurredAt == null || estimatedDate ? null : vietnamDay(occurredAt!),
      timeKnown: occurredAt != null && !estimatedDate,
    );
  }
}

class ExpenseCapture {
  const ExpenseCapture({
    required this.ledger,
    this.scanner,
    this.inbox,
    this.drafts,
  });
  final ExpenseReconciler ledger;
  final ReceiptScanner? scanner;
  final NativeInboxPort? inbox;
  final BankDraftStore? drafts;

  Future<List<BankExpense>> pending({
    required int amount,
    required String day,
    required bool includeNearby,
  }) async {
    final draftStore = drafts;
    final List<BankExpense> candidates;
    if (draftStore != null) {
      candidates = (await draftStore.list())
          .map(BankExpense.fromDraft)
          .nonNulls
          .toList();
    } else {
      final result = await inbox?.getPending();
      if (result is! Success<List<NativeEvent>>) return [];
      candidates = result.value
          .where((event) => event.kind == 'bankNotification')
          .map(BankExpense.fromEvent)
          .nonNulls
          .toList();
    }
    final center = DateTime.parse('${day}T00:00:00Z');
    final seen = <String>{};
    final expenses = <BankExpense>[];
    for (final expense in candidates) {
      if (expense.amount != amount) continue;
      final sourceDay = expense.evidence.day;
      if (sourceDay == null && !includeNearby) continue;
      if (sourceDay != null &&
          DateTime.parse('${sourceDay}T00:00:00Z')
                  .difference(center)
                  .inDays
                  .abs() >
              (includeNearby ? 3 : 0)) {
        continue;
      }
      if (seen.add(expense.evidence.key)) expenses.add(expense);
    }
    return expenses;
  }

  Future<bool> acknowledge(BankExpense? expense) async {
    if (expense == null) return true;
    try {
      final key = expense.draftKey;
      if (key != null) {
        final store = drafts;
        if (store == null) return false;
        await store.change({'key': key, 'state': 'saved'}, 'draft');
        return true;
      }
      return await inbox?.acknowledge([expense.event!.id]) is Success<void>;
    } catch (_) {
      return false;
    }
  }
}
