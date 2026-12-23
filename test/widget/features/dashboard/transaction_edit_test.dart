import 'dart:convert';

import 'package:finai/app/integration/finance_bindings.dart';
import 'package:finai/dev/main_tasks_day_demo.dart';
import 'package:finai/features/finance/data/remote_finance_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../../unit/features/finance/remote_finance_repository_test.dart'
    as finance;
import '../tasks/task_completion_test.dart' as tasks;

void main() {
  testWidgets('sửa rồi xóa giao dịch, lỗi giữ nguyên khóa gửi lại', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final data = jsonDecode(jsonEncode(finance.overview())) as Map;
    data['transactions'] = [
      {
        'id': 't1',
        'title': 'Cơm trưa',
        'amount': '-60000',
        'occurredAt': '2026-11-08T03:00:00.000Z',
        'category': 'food',
        'jarId': null,
        'note': null,
      },
    ];
    final writes = <http.Request>[];
    var status = 400;
    final client = MockClient((request) async {
      const headers = {'content-type': 'application/json; charset=utf-8'};
      if (request.method != 'GET') {
        writes.add(request);
        return http.Response(
          jsonEncode(
            status == 200 ? {'id': 't1'} : {'message': 'Không đủ tiền'},
          ),
          status,
          headers: headers,
        );
      }
      final path = request.url.path;
      final body = path.endsWith('jars')
          ? finance.jars()
          : path.endsWith('expense-sources')
          ? [
              {'jarId': null, 'title': 'Chưa phân bổ', 'availableAmount': '9'},
            ]
          : data;
      return http.Response(jsonEncode(body), 200, headers: headers);
    });
    final repo = RemoteFinanceRepository(
      client: client,
      baseUrl: Uri.parse('http://localhost'),
    );
    final records = tasks.Records();
    await tester.pumpWidget(
      TasksDemoApp(
        repository: records,
        now: () => DateTime(2026, 11, 8),
        finance: FinanceBindings(
          dashboardReader: repo,
          expenseWriter: repo,
          jars: repo,
          editor: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Cơm trưa'));
    await tester.tap(find.text('Cơm trưa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sửa'));
    await tester.pumpAndSettle();
    expect(find.text('Sửa khoản chi'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), '70000');
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.text('Không đủ tiền'), findsOneWidget);
    status = 200;
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(find.text('Sửa khoản chi'), findsNothing);
    expect(writes, hasLength(2));
    expect(writes.last.method, 'PUT');
    expect(writes.last.url.path, endsWith('/finance/transactions/t1'));
    expect(jsonDecode(writes.last.body)['amount'].toString(), '70000');
    expect(
      writes.first.headers['idempotency-key'],
      writes.last.headers['idempotency-key'],
    );

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Cơm trưa'));
    await tester.tap(find.text('Cơm trưa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa'));
    await tester.pumpAndSettle();
    expect(find.text('Xóa giao dịch?'), findsOneWidget);
    await tester.tap(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('Xóa')),
    );
    await tester.pumpAndSettle();
    expect(writes.last.method, 'DELETE');
    expect(find.text('Đã xóa giao dịch.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await records.close();
    await repo.dispose();
    client.close();
  });
}
