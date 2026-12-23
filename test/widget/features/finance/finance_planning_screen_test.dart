import 'package:finai/features/finance/domain/finance_planning.dart';
import 'package:finai/features/finance/presentation/screens/finance_planning_screen.dart';
import 'package:finai/features/jars/domain/jar_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Planning implements FinancePlanning {
  final keys = <String>[];
  final payloads = <FinancePayload>[];

  @override
  Stream<FinancePayload> watchPlanning(DateTime month) => Stream.value({
    'budget': null,
    'forecast': '1000',
    'revision': 5,
    'planned': [],
    'transfers': [],
    'jars': [
      {
        'id': 'a',
        'title': 'Hũ A',
        'balance': '800',
        'spent': '80',
        'status': 'unset',
        'locked': false,
        'limit': null,
        'usage': null,
      },
      {
        'id': 'b',
        'title': 'Hũ B',
        'balance': '200',
        'spent': '0',
        'status': 'unset',
        'locked': false,
        'limit': null,
        'usage': null,
      },
    ],
  });

  @override
  Future<void> changePlanning(
    String method,
    String path,
    FinancePayload body,
    String requestId,
  ) async {
    expect(method, 'POST');
    expect(path, 'transfers');
    keys.add(requestId);
    payloads.add(body);
    if (keys.length == 1) throw const FinanceRuleException('Mất phản hồi');
  }
}

void main() {
  testWidgets('Hiện đủ hũ khi chưa đặt ngân sách và giữ mã khi thử lại', (
    tester,
  ) async {
    final repo = _Planning();
    await tester.pumpWidget(
      MaterialApp(
        home: FinancePlanningScreen(
          repository: repo,
          month: DateTime(2026, 12),
          moneyVisible: true,
          showJars: true,
          onMonthChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa thiết lập ngân sách'), findsNWidgets(2));
    await tester.tap(find.text('Hũ A'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chuyển hũ'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '100');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hũ B').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tiếp tục'));
    await tester.pumpAndSettle();
    expect(find.textContaining('800 ₫ → 700 ₫'), findsOneWidget);
    expect(find.textContaining('200 ₫ → 300 ₫'), findsOneWidget);
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(find.text('Mất phản hồi'), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(repo.keys, hasLength(2));
    expect(repo.keys.first, repo.keys.last);
    expect(repo.payloads.first, {
      'fromId': 'a',
      'toId': 'b',
      'amount': '100',
      'expectedRevision': 5,
    });
    expect(repo.payloads.first, repo.payloads.last);
    expect(tester.takeException(), isNull);
  });
}
