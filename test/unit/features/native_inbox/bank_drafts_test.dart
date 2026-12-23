import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:finai/features/dashboard/domain/dashboard_repository.dart';
import 'package:finai/features/jars/domain/jar_repository.dart';
import 'package:finai/features/native_inbox/application/bank_drafts.dart';
import 'package:finai/features/native_inbox/application/native_inbox_consumer.dart';
import 'package:finai/features/native_inbox/domain/native_event.dart';
import 'package:finai/features/receipts/domain/expense_reconciliation.dart';

import 'native_inbox_consumer_test.dart' show MemoryInbox;

class MemoryDrafts implements BankDraftStore {
  final rows = <String, Map<String, Object?>>{};
  bool failStage = false;

  @override
  Future<List<Map<String, Object?>>> list() async => rows.values
      .where((row) => ['draft', 'saving'].contains(row['state']))
      .toList();

  @override
  Future<void> stage(Map<String, Object?> draft) async {
    if (failStage) throw StateError('disk failed');
    rows.putIfAbsent(draft['key'] as String, () => Map.of(draft));
  }

  @override
  Future<void> change(Map<String, Object?> draft, String expected) async {
    final key = draft['key'] as String;
    if (rows[key]?['state'] != expected) throw StateError('stale draft');
    rows[key] = Map.of(draft);
  }
}

class ReceiptWriter implements ExpenseWriter {
  final receipts = <String, ExpenseDraft>{};
  final called = Completer<void>();
  Completer<void>? response;
  int calls = 0;
  bool reject = false;

  @override
  Future<List<ExpenseSource>> getExpenseSources() async => [];

  @override
  Future<void> recordExpense(ExpenseDraft draft) async {
    calls++;
    if (reject) {
      throw const FinanceRuleException('bad request', statusCode: 400);
    }
    final previous = receipts.putIfAbsent(draft.requestId!, () => draft);
    expect(draft.title, previous.title);
    expect(draft.amount, previous.amount);
    expect(draft.occurredAt, previous.occurredAt);
    if (!called.isCompleted) called.complete();
    await response?.future;
  }
}

class FakeEditor implements TransactionEditor {
  final incomes = <ExpenseDraft>[];
  final updates = <String, ExpenseDraft>{};
  final deletes = <String>[];
  FinanceRuleException? failure;

  @override
  Future<void> recordIncome(ExpenseDraft draft) async {
    if (failure case final error?) throw error;
    incomes.add(draft);
  }

  @override
  Future<void> updateTransaction(String id, ExpenseDraft draft) async {
    if (failure case final error?) throw error;
    updates[id] = draft;
  }

  @override
  Future<void> deleteTransaction(String id, String requestId) async {
    if (failure case final error?) throw error;
    deletes.add('$id|$requestId');
  }
}

class FakeLedger implements ExpenseReconciler {
  FakeLedger({this.matches = const [], this.linked});
  final List<ExpenseMatch> matches;
  final ExpenseMatch? linked;

  @override
  Future<ExpenseMatchResult> findExpenseMatches({
    required int amount,
    required String day,
    required List<ExpenseEvidence> evidence,
    required bool includeNearby,
  }) async => ExpenseMatchResult(matches, linked: linked);

  @override
  Future<ExpenseReconcileResult> reconcileExpense(
    ExpenseReconcileCommand command,
  ) => throw UnimplementedError();
}

NativeEvent notice(String id, {bool income = false, String content = ''}) =>
    NativeEvent(
      id: id,
      kind: 'bankNotification',
      receivedAt: DateTime.utc(2026, 11, 27),
      data: {
        'bankId': 'tpb',
        'bankName': 'TPBank',
        'sourceKey': 'same-bank-event',
        'text': '${income ? '+' : '-'}35.000 VND$content',
      },
    );

void main() {
  test(
    'pending giữ lại khi lưu nháp lỗi, trùng live chỉ tạo một hàng',
    () async {
      final event = notice('before-flutter');
      final inbox = MemoryInbox()..pending.add(event);
      final store = MemoryDrafts()..failStage = true;
      final writer = ReceiptWriter();
      final drafts = BankDrafts(store, writer);
      final consumer = NativeInboxConsumer(port: inbox, handle: drafts.stage);
      await consumer.recover();
      expect(inbox.acked, isEmpty);
      expect(inbox.pending, [event]);
      store.failStage = false;
      consumer.start();
      inbox.events.add(event);
      await Future<void>.delayed(Duration.zero);
      await drafts.stage(notice('redelivered-with-new-id'));
      expect(await store.list(), hasLength(1));
      expect(inbox.pending, isEmpty);
      expect(writer.calls, 0);
      consumer.dispose();
      await inbox.events.close();
    },
  );

  test('mất phản hồi sau commit và bấm hai lần dùng lại cùng khóa', () async {
    final store = MemoryDrafts();
    final writer = ReceiptWriter()..response = Completer<void>();
    final first = BankDrafts(store, writer);
    await first.stage(notice('notice'));
    final key = (await store.list()).single['key'] as String;
    final saving = first.confirm(key);
    final failed = expectLater(saving, throwsStateError);
    await writer.called.future;
    await first.confirm(key);
    expect(writer.calls, 1);
    writer.response!.completeError(StateError('lost response'));
    await failed;

    writer.response = null;
    final reopened = BankDrafts(store, writer);
    final frozen = (await store.list()).single;
    expect(frozen['state'], 'saving');
    await reopened.confirm(key);
    await reopened.confirm(key);
    expect(writer.calls, 2);
    expect(writer.receipts, hasLength(1));
    await reopened.stage(notice('redelivered'));
    expect(await store.list(), isEmpty);
  });

  test('tự phân loại, sửa danh mục được và gửi đúng danh mục', () async {
    final store = MemoryDrafts();
    final writer = ReceiptWriter();
    final drafts = BankDrafts(store, writer);
    await drafts.stage(notice('notice', content: '\nND: tra sua Phuc Long'));
    var row = (await store.list()).single;
    expect(row['category'], 'food');
    expect(row['categoryAuto'], isTrue);
    await store.change({...row, 'category': 'shopping'}, 'draft');
    await drafts.confirm(row['key'] as String);
    expect(writer.receipts.values.single.category, FinanceCategory.shopping);

    // Bản cũ đang chờ kết quả từng gửi "Khác" thì phải gửi lại đúng như vậy.
    final old = MemoryDrafts();
    old.rows['bank:cu'] = {
      ...row,
      'key': 'bank:cu',
      'state': 'saving',
      'category': null,
    };
    final retry = ReceiptWriter();
    await BankDrafts(old, retry).confirm('bank:cu');
    expect(retry.receipts.values.single.category, FinanceCategory.other);
  });

  test(
    'ghi bị từ chối cho phép sửa, khoản thu chỉ nằm trong hàng chờ',
    () async {
      final store = MemoryDrafts();
      final writer = ReceiptWriter()..reject = true;
      final drafts = BankDrafts(store, writer);
      await drafts.stage(notice('notice'));
      await expectLater(
        drafts.confirm((await store.list()).single['key'] as String),
        throwsA(isA<FinanceRuleException>()),
      );
      final row = (await store.list()).single;
      expect(row['state'], 'draft');
      await store.change({'key': row['key'], 'state': 'skipped'}, 'draft');
      await drafts.stage(notice('redelivered'));
      expect(await store.list(), isEmpty);

      final incomeStore = MemoryDrafts();
      final incomeDrafts = BankDrafts(incomeStore, writer);
      await incomeDrafts.stage(notice('income', income: true));
      await expectLater(
        incomeDrafts.confirm(
          (await incomeStore.list()).single['key'] as String,
        ),
        throwsStateError,
      );
      expect(writer.calls, 1);
    },
  );

  test(
    'khoản thu ghi qua API ghi thu, máy chủ cũ thì khoản được giữ',
    () async {
      final store = MemoryDrafts();
      final editor = FakeEditor()
        ..failure = const FinanceRuleException('chưa có', statusCode: 404);
      final drafts = BankDrafts(store, ReceiptWriter(), editor: editor);
      await drafts.stage(
        notice('income', income: true, content: '\nND: luong thang 12'),
      );
      final key = drafts.pending.single['key'] as String;
      expect(drafts.pending.single['title'], 'luong thang 12');
      await expectLater(
        drafts.record(key),
        throwsA(isA<FinanceRuleException>()),
      );
      expect(drafts.pending.single['state'], 'draft');
      editor.failure = null;
      expect(await drafts.record(key), BankRecordResult.saved);
      expect(drafts.pending, isEmpty);
      expect(editor.incomes.single.amount, 35000);
      expect(editor.incomes.single.requestId, key);
      expect(editor.incomes.single.category, FinanceCategory.other);
    },
  );

  test(
    'sổ có khoản giống thì chưa ghi; đã đối soát thì chỉ đóng nháp',
    () async {
      final same = ExpenseMatch(
        id: 't1',
        title: 'Trà sữa',
        amount: 35000,
        occurredAt: DateTime.utc(2026, 11, 27),
        sourceKinds: const [],
      );
      final writer = ReceiptWriter();
      final similar = BankDrafts(
        MemoryDrafts(),
        writer,
        reconciler: FakeLedger(matches: [same]),
      );
      await similar.stage(notice('a'));
      final key = similar.pending.single['key'] as String;
      expect(await similar.record(key), BankRecordResult.similar);
      expect(similar.pending, hasLength(1));

      final linked = BankDrafts(
        MemoryDrafts(),
        writer,
        reconciler: FakeLedger(linked: same),
      );
      await linked.stage(notice('a'));
      expect(await linked.record(key), BankRecordResult.saved);
      expect(linked.pending, isEmpty);
      expect(writer.calls, 0);
    },
  );

  test('bỏ qua báo cho màn hình và không ghi sổ', () async {
    final writer = ReceiptWriter();
    final drafts = BankDrafts(MemoryDrafts(), writer);
    await drafts.stage(notice('a'));
    var changes = 0;
    drafts.addListener(() => changes++);
    await drafts.skip(drafts.pending.single['key'] as String);
    expect(drafts.pending, isEmpty);
    expect(changes, 1);
    expect(writer.calls, 0);
  });
}
