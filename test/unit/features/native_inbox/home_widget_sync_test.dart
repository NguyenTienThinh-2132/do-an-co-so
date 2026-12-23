import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:finai/core/types/result.dart';
import 'package:finai/features/dashboard/domain/dashboard_repository.dart';
import 'package:finai/features/native_inbox/integration/android_tv3_bridge.dart';
import 'package:finai/features/native_inbox/integration/home_widget_sync.dart';
import 'package:finai/features/tasks/domain/entities/task.dart';
import 'package:finai/features/tasks/domain/entities/task_query.dart';

import '../tasks/integration/task_reader_test.dart' show StreamRepository, task;

class WidgetFinance implements DashboardReader {
  final changes = StreamController<DashboardOverview>();
  DateTime? requested;

  @override
  Stream<DashboardOverview> watchOverview(DateTime month) {
    requested = month;
    return changes.stream;
  }
}

class _EmptyFinance implements DashboardReader {
  @override
  Stream<DashboardOverview> watchOverview(DateTime month) => Stream.value(
    const DashboardOverview(
      balance: 0,
      income: 0,
      expense: 0,
      budget: 0,
      upcoming: [],
      transactions: [],
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('widget tự đổi mốc ngày và hiện dữ liệu rỗng', (tester) async {
    final snapshots = <Map<Object?, Object?>>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(AndroidTV3Bridge.method, (call) async {
      snapshots.add(call.arguments as Map<Object?, Object?>);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(AndroidTV3Bridge.method, null),
    );
    var now = DateTime(2026, 12, 3, 23, 59, 59);
    final sync = HomeWidgetSync(
      _EmptyFinance(),
      StreamRepository((_) => Stream.value(const Success([]))),
      () => now,
    );
    try {
      sync.refresh();
      await tester.pump();
      expect(
        snapshots.last['dayEnd'],
        DateTime(2026, 12, 4).millisecondsSinceEpoch,
      );
      expect(snapshots.last['expense'], '0 ₫');
      expect(snapshots.last['taskId'], isNull);
      now = DateTime(2026, 12, 4);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(
        snapshots.last['dayStart'],
        DateTime(2026, 12, 4).millisecondsSinceEpoch,
      );
      expect(
        snapshots.last['dayEnd'],
        DateTime(2026, 12, 5).millisecondsSinceEpoch,
      );
      expect(snapshots.last['task'], 'Chưa có việc trong 30 ngày tới');
    } finally {
      sync.dispose();
    }
  });
  test(
    'widget lấy chi theo ngày địa phương, cập nhật và xóa snapshot',
    () async {
      final calls = <MethodCall>[];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(AndroidTV3Bridge.method, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(AndroidTV3Bridge.method, null),
      );

      final now = DateTime.utc(2026, 11, 7, 8).toLocal();
      final start = DateTime(now.year, now.month, now.day);
      final end = DateTime(now.year, now.month, now.day + 1);
      final finance = WidgetFinance();
      final tasks = StreamController<Result<List<Task>>>();
      TaskQuery? requested;
      final sync = HomeWidgetSync(
        finance,
        StreamRepository((query) {
          requested = query;
          return tasks.stream;
        }),
        () => now,
      );
      addTearDown(() async {
        sync.dispose();
        await finance.changes.close();
        await tasks.close();
      });
      sync.refresh();
      expect(finance.requested, start);
      expect(requested!.start, start.toUtc());

      DashboardTransaction expense(
        int amount,
        DateTime date, [
        FinanceCategory category = FinanceCategory.other,
      ]) => DashboardTransaction(
        id: '$amount',
        title: 'Test',
        amount: amount,
        occurredAt: date.toUtc(),
        category: category,
      );
      finance.changes.add(
        DashboardOverview(
          balance: 0,
          income: 0,
          expense: 0,
          budget: 0,
          upcoming: const [],
          transactions: [expense(-35000, start), expense(-10000, end)],
        ),
      );
      tasks.add(Success([task('next', 10, 11)]));
      await Future<void>.delayed(Duration.zero);
      final snapshot = calls.last.arguments as Map;
      expect(snapshot['expense'], '35.000 ₫');
      expect(snapshot['taskId'], 'next');
      expect(snapshot['dayEnd'], end.millisecondsSinceEpoch);
      expect(snapshot['spentToday'], 35000);
      expect(snapshot['ateToday'], isFalse);
      expect(snapshot['tasksLeft'], 1);
      expect(snapshot['tasksDone'], 0);
      expect(snapshot['taskStart'], isA<int>());
      // Khoản ngày mai chưa xảy ra nên không đổi ảnh.
      expect(snapshot['moneyIn'], isFalse);
      expect(snapshot['moneyAt'], start.millisecondsSinceEpoch);

      final salaryAt = now.subtract(const Duration(minutes: 5));
      finance.changes.add(
        DashboardOverview(
          balance: 0,
          income: 0,
          expense: 0,
          budget: 0,
          upcoming: const [],
          transactions: [
            // Ăn khuya trước 6 giờ sáng không tính là đã ăn hôm nay.
            expense(-35000, start, FinanceCategory.food),
            expense(5000000, salaryAt),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      final salary = calls.last.arguments as Map;
      expect(salary['moneyIn'], isTrue);
      expect(salary['moneyAt'], salaryAt.millisecondsSinceEpoch);
      expect(salary['ateToday'], isFalse);

      finance.changes.add(
        DashboardOverview(
          balance: 0,
          income: 0,
          expense: 0,
          budget: 0,
          upcoming: const [],
          transactions: [
            expense(
              -45000,
              start.add(const Duration(hours: 7)),
              FinanceCategory.food,
            ),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect((calls.last.arguments as Map)['ateToday'], isTrue);

      for (final saved in [true, false]) {
        finance.changes.add(
          DashboardOverview(
            balance: 0,
            income: 0,
            expense: 0,
            budget: 0,
            upcoming: const [],
            transactions: [expense(-20000, start)],
            isDemo: true,
            isPersistent: saved,
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect((calls.last.arguments as Map).containsKey('expense'), saved);
      }

      // Tải lỗi không gửi đè số chi, Android giữ số cũ trong ngày.
      finance.changes.addError(StateError('offline'));
      await Future<void>.delayed(Duration.zero);
      final offline = calls.last.arguments as Map;
      expect(offline.containsKey('expense'), isFalse);
      expect(offline['taskId'], 'next');

      tasks.add(const Success([]));
      await Future<void>.delayed(Duration.zero);
      expect((calls.last.arguments as Map)['taskId'], isNull);
      await sync.clear();
      expect(calls.last.method, 'clearHomeWidget');
    },
  );
}
