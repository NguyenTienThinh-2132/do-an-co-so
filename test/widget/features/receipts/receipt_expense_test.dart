import 'package:finai/core/types/result.dart';
import 'package:finai/features/dashboard/domain/dashboard_repository.dart';
import 'package:finai/features/dashboard/presentation/widgets/expense_sheet.dart';
import 'package:finai/features/jars/domain/jar_repository.dart';
import 'package:finai/features/native_inbox/domain/native_event.dart';
import 'package:finai/features/native_inbox/domain/native_inbox_port.dart';
import 'package:finai/features/receipts/application/expense_capture.dart';
import 'package:finai/features/receipts/data/receipt_scanner.dart';
import 'package:finai/features/receipts/domain/expense_reconciliation.dart';
import 'package:finai/features/receipts/domain/receipt_parser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import '../../../unit/features/native_inbox/bank_drafts_test.dart'
    show MemoryDrafts;

final _instant = DateTime.utc(2026, 11, 25, 17, 5);
const _hash =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _save = ValueKey('save-expense');

Future<void> _tapSave(WidgetTester tester) async {
  final button = find.byKey(_save);
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _open(
  WidgetTester tester,
  ExpenseCapture capture, {
  BankExpense? bank,
  Future<List<ExpenseSource>> Function()? loadSources,
}) async {
  tester.view.physicalSize = const Size(390, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () => showModalBottomSheet<bool>(
                context: context,
                isScrollControlled: true,
                builder: (_) => ExpenseSheet(
                  date: _instant,
                  isDemo: false,
                  capture: capture,
                  bankExpense: bank,
                  onSave: (_) async =>
                      fail('A sourced expense must use reconciliation.'),
                  loadSources:
                      loadSources ??
                      () async => [
                        const ExpenseSource(
                          title: 'Pool',
                          availableAmount: 500000,
                        ),
                      ],
                ),
              ),
              child: const Text('Open'),
            );
          },
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

class _Scanner implements ReceiptScanner {
  _Scanner({this.printDate = false, this.dueDate});

  final bool printDate;
  final DateTime? dueDate;
  ReceiptImageSource? selected;
  String? merchant = 'Cà phê Mẫu';
  int amount = 85000;
  @override
  Future<ScannedReceipt?> takeRecovered() async => null;
  @override
  Future<ScannedReceipt?> scan(ReceiptImageSource source) async {
    selected = source;
    return ScannedReceipt(
      image: XFile('missing-for-test.png'),
      imageHash: _hash,
      reading: ReceiptReading(
        amounts: [ReceiptCandidate(amount, 'Phải trả', 9, 'Tổng')],
        dates: [
          ReceiptCandidate(
            ReceiptDate(
              DateTime.utc(2026, 11, 26, 0, 5),
              hasTime: true,
              source: printDate
                  ? ReceiptDateSource.printed
                  : ReceiptDateSource.document,
            ),
            printDate ? 'Ngày in' : 'Ngày lập',
            printDate ? 2 : 9,
            printDate ? 'Ngày in' : 'Ngày lập hóa đơn',
          ),
        ],
        merchants: [
          if (merchant case final name?)
            ReceiptCandidate(name, 'Tên quán', 9, 'Tên'),
        ],
        dueDates: [
          if (dueDate case final due?)
            ReceiptCandidate(
              ReceiptDate(due, hasTime: false, source: ReceiptDateSource.due),
              'Hạn thanh toán',
              9,
              'Hạn thanh toán',
            ),
        ],
        hasForeignCurrency: false,
      ),
    );
  }
}

class _Ledger implements ExpenseReconciler {
  final commands = <ExpenseReconcileCommand>[];
  ExpenseMatchResult result = const ExpenseMatchResult([]);
  bool uncertain = false;
  bool unavailable = false;
  @override
  Future<ExpenseMatchResult> findExpenseMatches({
    required int amount,
    required String day,
    required List<ExpenseEvidence> evidence,
    required bool includeNearby,
  }) async {
    if (unavailable) throw const FinanceRuleException('API chưa sẵn sàng.');
    return result;
  }

  @override
  Future<ExpenseReconcileResult> reconcileExpense(
    ExpenseReconcileCommand command,
  ) async {
    commands.add(command);
    if (uncertain) {
      uncertain = false;
      throw const FinanceWriteUncertain('Mất phản hồi sau lưu');
    }
    return ExpenseReconcileResult(
      command.targetId ?? 'created',
      command.targetId == null
          ? ExpenseResolution.created
          : ExpenseResolution.linked,
      command.expense.occurredAt,
    );
  }
}

class _Inbox implements NativeInboxPort {
  final acknowledged = <String>[];
  @override
  Future<Result<void>> acknowledge(List<String> ids) async {
    acknowledged.addAll(ids);
    return const Success(null);
  }

  @override
  Future<Result<List<NativeEvent>>> getPending() async => const Success([]);
  @override
  Stream<NativeEvent> watchIncoming() => const Stream.empty();
  @override
  Future<Result<bool>> isAccessGranted() async => const Success(true);
  @override
  Future<Result<void>> openAccessSettings() async => const Success(null);
  @override
  Future<Result<void>> setAllowedPackages(List<String> packages) async =>
      const Success(null);
}

void main() {
  testWidgets(
    'jar-only sources leave the selection empty and the scanner usable',
    (tester) async {
      await _open(
        tester,
        ExpenseCapture(ledger: _Ledger(), scanner: _Scanner()),
        loadSources: () async => [
          const ExpenseSource(
            title: 'Hũ mẫu',
            availableAmount: 500000,
            jarId: 'jar-1',
          ),
        ],
      );
      expect(tester.takeException(), isNull);
      final dropdown = find.byKey(const ValueKey('expense-source'));
      expect(
        tester.widget<DropdownButtonFormField<String>>(dropdown).initialValue,
        isNull,
      );
      expect(find.byKey(const ValueKey('scan-receipt')), findsOneWidget);
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Hũ mẫu').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<DropdownButtonFormField<String>>(dropdown).initialValue,
        'jar-1',
      );
    },
  );

  testWidgets(
    'invalid source list can retry without closing the receipt form',
    (tester) async {
      var attempt = 0;
      const pool = ExpenseSource(title: 'Pool', availableAmount: 500000);
      await _open(
        tester,
        ExpenseCapture(ledger: _Ledger(), scanner: _Scanner()),
        loadSources: () async => attempt++ == 0 ? [pool, pool] : [pool],
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('scan-receipt')), findsOneWidget);
      final retry = find.text('Tải lại nguồn tiền');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('expense-source')), findsOneWidget);
    },
  );

  testWidgets('keeps edited amount through rescan and API failure', (
    tester,
  ) async {
    final scanner = _Scanner();
    final ledger = _Ledger()..unavailable = true;
    await _open(tester, ExpenseCapture(ledger: ledger, scanner: scanner));
    final scan = find.byKey(const ValueKey('scan-receipt'));
    final amount = find.byKey(const ValueKey('expense-amount'));
    Future<void> pick() async {
      await tester.ensureVisible(scan);
      await tester.tap(scan);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chọn ảnh từ thư viện'));
      await tester.pumpAndSettle();
    }

    await pick();
    await tester.ensureVisible(amount);
    await tester.enterText(amount, '91000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    scanner.amount = 96000;
    await pick();
    expect(tester.widget<TextFormField>(amount).controller!.text, '91000');
    await _tapSave(tester);
    expect(find.text('API chưa sẵn sàng.'), findsOneWidget);
    expect(tester.widget<TextFormField>(amount).controller!.text, '91000');
    expect(ledger.commands, isEmpty);
  });

  testWidgets(
    'rescans replace or clear suggested titles and keep manual edits',
    (tester) async {
      final scanner = _Scanner();
      await _open(tester, ExpenseCapture(ledger: _Ledger(), scanner: scanner));
      final scanButton = find.byKey(const ValueKey('scan-receipt'));
      final titleField = find.byKey(const ValueKey('expense-title'));
      Future<void> scan() async {
        await tester.ensureVisible(scanButton);
        await tester.tap(scanButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Chọn ảnh từ thư viện'));
        await tester.pumpAndSettle();
      }

      String title() =>
          tester.widget<TextFormField>(titleField).controller!.text;

      await scan();
      expect(title(), 'Cà phê Mẫu');
      scanner.merchant = 'Quán khác';
      await scan();
      expect(title(), 'Quán khác');
      scanner.merchant = null;
      await scan();
      expect(title(), isEmpty);

      await tester.ensureVisible(titleField);
      await tester.enterText(titleField, 'Nội dung nhập tay');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      scanner.merchant = 'Cà phê Mẫu';
      await scan();
      expect(title(), 'Nội dung nhập tay');
    },
  );

  testWidgets(
    'offers identified print date and applies its time on confirmation',
    (tester) async {
      final ledger = _Ledger();
      await _open(
        tester,
        ExpenseCapture(ledger: ledger, scanner: _Scanner(printDate: true)),
      );
      await tester.tap(find.byKey(const ValueKey('scan-receipt')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chọn ảnh từ thư viện'));
      await tester.pumpAndSettle();
      expect(find.text('Cần xác nhận ngày giao dịch'), findsOneWidget);
      final usePrintDate = find.text('Dùng ngày in · 26/11/2026 · 00:05');
      await tester.ensureVisible(usePrintDate);
      await tester.tap(usePrintDate);
      await tester.pumpAndSettle();
      expect(find.text('Ngày giao dịch theo ngày in'), findsOneWidget);
      expect(find.text('26/11/2026 · 00:05'), findsOneWidget);
      expect(ledger.commands, isEmpty);
    },
  );

  testWidgets('shows a due date without using it as the ledger date', (
    tester,
  ) async {
    final scanner = _Scanner(dueDate: DateTime.utc(2026, 12, 5));
    await _open(tester, ExpenseCapture(ledger: _Ledger(), scanner: scanner));
    await tester.tap(find.byKey(const ValueKey('scan-receipt')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chọn ảnh từ thư viện'));
    await tester.pumpAndSettle();
    final due = find.byKey(const ValueKey('receipt-due-date'));
    expect(due, findsOneWidget);
    expect(
      tester.widget<Text>(due).data,
      allOf(contains('05/12/2026'), contains('không dùng làm ngày ghi sổ')),
    );
    expect(find.text('Ngày lập hóa đơn'), findsOneWidget);
    expect(find.textContaining('26/11/2026'), findsWidgets);
  });

  testWidgets(
    'picked receipt prefills and only links after choosing a ledger match',
    (tester) async {
      final ledger = _Ledger()
        ..result = ExpenseMatchResult([
          ExpenseMatch(
            id: 'paid-1',
            title: 'Khoản ngân hàng',
            amount: 85000,
            occurredAt: _instant,
            sourceKinds: const [ExpenseEvidenceKind.bank],
          ),
        ]);
      final scanner = _Scanner();
      await _open(tester, ExpenseCapture(ledger: ledger, scanner: scanner));
      await tester.tap(find.byKey(const ValueKey('scan-receipt')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chọn ảnh từ thư viện'));
      await tester.pumpAndSettle();
      expect(scanner.selected, ReceiptImageSource.gallery);
      final amount = tester.widget<TextFormField>(
        find.byKey(const ValueKey('expense-amount')),
      );
      expect(amount.controller!.text, '85000');
      expect(ledger.commands, isEmpty);
      await _tapSave(tester);
      expect(ledger.commands, isEmpty);
      await tester.tap(find.text('Khoản ngân hàng'));
      await tester.pumpAndSettle();
      expect(ledger.commands.single.targetId, 'paid-1');
      expect(ledger.commands.single.expense.occurredAt, _instant);
      expect(ledger.commands.single.evidence.single.day, '2026-11-26');
      expect(ledger.commands.single.evidence.single.key, _hash);
    },
  );

  testWidgets(
    'persisted bank draft remains available after an ambiguous response',
    (tester) async {
      final ledger = _Ledger()..uncertain = true;
      final drafts = MemoryDrafts();
      await drafts.stage({
        'key': 'bank:qa-staged',
        'state': 'draft',
        'title': 'Bản nháp ngân hàng',
        'amount': 85000,
        'direction': 'expense',
        'occurredAt': _instant.toIso8601String(),
      });
      final capture = ExpenseCapture(ledger: ledger, drafts: drafts);
      final bank = (await capture.pending(
        amount: 85000,
        day: '2026-11-26',
        includeNearby: false,
      )).single;
      await _open(tester, capture, bank: bank);
      await _tapSave(tester);
      await tester.tap(find.text('Ghi một khoản chi'));
      await tester.pumpAndSettle();
      expect(ledger.commands.single.evidence.single.key, 'qa-staged');
      expect(await drafts.list(), hasLength(1));
      await _tapSave(tester);
      expect(ledger.commands.last, same(ledger.commands.first));
      expect(await drafts.list(), isEmpty);
      expect(drafts.rows['bank:qa-staged']?['state'], 'saved');
    },
  );

  testWidgets(
    'bank ack waits for success and retry reuses the frozen command',
    (tester) async {
      final ledger = _Ledger()..uncertain = true;
      final inbox = _Inbox();
      final bank = BankExpense.fromEvent(
        NativeEvent(
          id: 'native-1',
          kind: 'bankNotification',
          receivedAt: _instant,
          data: const {
            'bankId': 'tpb',
            'bankName': 'TPBank',
            'text': '26/11/2026 00:05\nPS: -85.000 VND\nND: Mua hang',
          },
        ),
      );
      expect(bank, isNotNull);
      await _open(
        tester,
        ExpenseCapture(ledger: ledger, inbox: inbox),
        bank: bank,
      );
      await _tapSave(tester);
      await tester.tap(find.text('Ghi một khoản chi'));
      await tester.pumpAndSettle();
      expect(ledger.commands, hasLength(1));
      expect(inbox.acknowledged, isEmpty);
      expect(find.text('Thử lại lần lưu'), findsOneWidget);
      await _tapSave(tester);
      expect(ledger.commands, hasLength(2));
      expect(ledger.commands.last, same(ledger.commands.first));
      expect(inbox.acknowledged, ['native-1']);
    },
  );
}
