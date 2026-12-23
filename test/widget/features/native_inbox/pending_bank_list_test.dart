import 'package:finai/features/jars/domain/jar_repository.dart';
import 'package:finai/features/native_inbox/application/bank_drafts.dart';
import 'package:finai/features/native_inbox/presentation/pending_bank_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../unit/features/native_inbox/bank_drafts_test.dart' as fixtures;

Map<String, Object?> row(String id, {bool income = false}) => {
  'key': 'bank:$id',
  'state': 'draft',
  'title': income ? 'Lương $id' : 'Trà sữa $id',
  'amount': 45000,
  'direction': income ? 'income' : 'expense',
  'category': 'food',
  'occurredAt': '2026-12-23T03:00:00.000Z',
};

Future<(BankDrafts, fixtures.ReceiptWriter, fixtures.FakeEditor)> pump(
  WidgetTester tester,
  List<Map<String, Object?>> rows, {
  int? limit,
}) async {
  tester.view.physicalSize = const Size(360, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final store = fixtures.MemoryDrafts();
  for (final item in rows) {
    store.rows[item['key'] as String] = item;
  }
  final writer = fixtures.ReceiptWriter();
  final editor = fixtures.FakeEditor();
  final drafts = BankDrafts(store, writer, editor: editor);
  await drafts.reload();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(
            children: [
              PendingBankBanner(drafts: drafts, onTap: () {}),
              PendingBankList(drafts: drafts, visible: true, limit: limit),
            ],
          ),
        ),
      ),
    ),
  );
  return (drafts, writer, editor);
}

void main() {
  testWidgets('ghi từng khoản thu và chi, hết khoản thì ẩn dải nhắc', (
    tester,
  ) async {
    final (_, writer, editor) = await pump(tester, [
      row('1'),
      row('2', income: true),
    ]);
    expect(find.text('2 khoản ngân hàng chờ xác nhận'), findsOneWidget);
    expect(find.textContaining('Chờ xác nhận'), findsNWidgets(2));
    await tester.tap(find.text('Ghi').first);
    await tester.pumpAndSettle();
    expect(writer.receipts.keys, ['bank:1']);
    await tester.tap(find.text('Ghi'));
    await tester.pumpAndSettle();
    expect(editor.incomes.single.requestId, 'bank:2');
    expect(find.textContaining('khoản ngân hàng chờ'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ghi tất cả báo khoản nào còn lại', (tester) async {
    final (drafts, writer, editor) = await pump(tester, [
      row('1'),
      row('2', income: true),
      row('3'),
    ]);
    editor.failure = const FinanceRuleException(
      'Máy chủ chưa có chức năng này.',
      statusCode: 404,
    );
    await tester.tap(find.text('Ghi tất cả 3 khoản'));
    await tester.pumpAndSettle();
    expect(writer.receipts, hasLength(2));
    expect(drafts.pending.single['key'], 'bank:2');
    expect(
      find.textContaining('Đã ghi 2 khoản, còn 1 khoản cần xem lại'),
      findsOneWidget,
    );
  });

  testWidgets('bỏ qua không ghi sổ; Trang chủ chỉ hiện vài khoản', (
    tester,
  ) async {
    final (drafts, writer, _) = await pump(tester, [
      row('1'),
      row('2'),
      row('3'),
    ], limit: 2);
    expect(find.text('Ghi'), findsNWidgets(2));
    expect(find.text('Xem 3 khoản chờ xác nhận'), findsOneWidget);
    await tester.tap(find.text('Bỏ qua').first);
    await tester.pumpAndSettle();
    expect(drafts.pending, hasLength(2));
    expect(writer.calls, 0);
  });

  testWidgets('chạm khoản thu để sửa trước khi ghi', (tester) async {
    final (drafts, _, _) = await pump(tester, [row('2', income: true)]);
    await tester.tap(find.text('Lương 2'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Thưởng Tết');
    await tester.pump();
    await tester.tap(find.text('Lưu bản nháp'));
    await tester.pumpAndSettle();
    expect(drafts.pending.single['title'], 'Thưởng Tết');
  });

  testWidgets('hiện nội dung giao dịch và báo lỗi dưới khoản thu', (
    tester,
  ) async {
    final (drafts, _, editor) = await pump(tester, [
      {
        ...row('2', income: true),
        'title': 'NGUYEN VAN A chuyen tien',
        'note': 'NGUYEN VAN A chuyen tien\nan trua',
        'bank': 'TPBank',
      },
      {...row('1'), 'title': 'Giao dịch TPBank', 'note': 'tra sua'},
    ]);
    expect(find.text('NGUYEN VAN A chuyen tien an trua'), findsOneWidget);
    expect(find.text('Giao dịch TPBank'), findsNWidgets(2));
    expect(find.text('tra sua'), findsOneWidget);
    editor.failure = const FinanceRuleException(
      'Máy chủ chưa có chức năng này.',
      statusCode: 404,
    );
    await tester.tap(find.text('Ghi').first);
    await tester.pumpAndSettle();
    final error = find.text('Máy chủ chưa có chức năng này.');
    expect(error, findsOneWidget);
    expect(
      tester.getTopLeft(error).dy,
      lessThan(tester.getTopLeft(find.text('tra sua')).dy),
    );
    expect(drafts.pending, hasLength(2));
    editor.failure = null;
    await tester.tap(find.text('Ghi').first);
    await tester.pumpAndSettle();
    expect(editor.incomes.single.note, contains('an trua'));
    expect(drafts.pending, hasLength(1));
    expect(error, findsNothing);
  });
}
