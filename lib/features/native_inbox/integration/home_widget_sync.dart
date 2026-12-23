import 'dart:async';

import '../../../core/types/result.dart';
import '../../../core/utils/money_format.dart';
import '../../dashboard/domain/dashboard_repository.dart';
import '../../finance/domain/expense_totals.dart';
import '../../tasks/domain/entities/task.dart';
import '../../tasks/domain/entities/task_query.dart';
import '../../tasks/domain/entities/task_status.dart';
import '../../tasks/domain/repositories/task_repository.dart';
import 'android_tv3_bridge.dart';

class HomeWidgetSync {
  HomeWidgetSync(this.finance, this.tasks, this.now);

  final DashboardReader finance;
  final TaskRepository tasks;
  final DateTime Function() now;
  StreamSubscription<DashboardOverview>? _finance;
  StreamSubscription<Result<List<Task>>>? _tasks;
  Timer? _midnight;
  int _generation = 0;

  void refresh() {
    dispose();
    final generation = _generation;
    final time = now().toLocal();
    final start = DateTime(time.year, time.month, time.day);
    final end = DateTime(time.year, time.month, time.day + 1);
    // null: chưa có phản hồi. Rỗng: tải lỗi, Android giữ số cũ trong ngày.
    Map<String, Object?>? money;
    Map<String, Object?>? work;
    void publish() {
      if (generation != _generation || money == null || work == null) return;
      unawaited(
        _send({
          'dayStart': start.millisecondsSinceEpoch,
          'dayEnd': end.millisecondsSinceEpoch,
          ...money!,
          ...work!,
        }),
      );
    }

    _finance = finance
        .watchOverview(start)
        .listen(
          (overview) {
            // Dữ liệu giả khi mất backend không lên widget. Dữ liệu mẫu đã
            // lưu trên máy chủ vẫn hiện.
            money = overview.isDemo && !overview.isPersistent
                ? const {}
                : _money(overview, start, end);
            publish();
          },
          onError: (Object _) {
            money = const {};
            publish();
          },
        );
    _tasks = tasks
        .watch(
          TaskQuery(
            start: start,
            end: DateTime(time.year, time.month, time.day + 30),
          ),
        )
        .listen(
          (result) {
            work = switch (result) {
              Success<List<Task>>(:final value) => _work(value, end),
              _ => const {},
            };
            publish();
          },
          onError: (Object _) {
            work = const {};
            publish();
          },
        );
    _midnight = Timer(end.difference(time), refresh);
  }

  Map<String, Object?> _money(
    DashboardOverview overview,
    DateTime start,
    DateTime end,
  ) {
    final spent = expenseInRange(overview.transactions, start, end);
    final morning = DateTime(start.year, start.month, start.day, 6);
    final food = expenseInRange(
      overview.transactions.where(
        (item) => item.category == FinanceCategory.food,
      ),
      morning,
      end,
    );
    DashboardTransaction? latest;
    for (final item in overview.transactions) {
      if (item.amount == 0 || item.occurredAt.isAfter(now())) continue;
      if (latest == null || item.occurredAt.isAfter(latest.occurredAt)) {
        latest = item;
      }
    }
    return {
      'expense': formatVnd(spent),
      'spentToday': spent,
      'ateToday': food > 0,
      'moneyIn': latest == null ? null : latest.amount > 0,
      'moneyAt': latest?.occurredAt.millisecondsSinceEpoch,
    };
  }

  Map<String, Object?> _work(List<Task> tasks, DateTime end) {
    final today = tasks.where((item) => item.startAt.isBefore(end));
    final done = today
        .where((item) => item.status == TaskStatus.completed)
        .length;
    final upcoming = tasks
        .where(
          (item) =>
              item.status != TaskStatus.completed && item.endAt.isAfter(now()),
        )
        .firstOrNull;
    return {
      'task': upcoming?.title ?? 'Chưa có việc trong 30 ngày tới',
      'taskId': upcoming?.id,
      'taskStart': upcoming?.startAt.millisecondsSinceEpoch,
      'taskUntil': upcoming?.endAt.millisecondsSinceEpoch,
      'tasksLeft': today.length - done,
      'tasksDone': done,
    };
  }

  Future<void> _send(Map<String, Object?> snapshot) async {
    try {
      await AndroidTV3Bridge.method.invokeMethod<void>(
        'publishHomeWidget',
        snapshot,
      );
    } catch (_) {
      // The launcher keeps its last snapshot until the next successful update.
    }
  }

  /// Call before replacing the signed-in repositories or leaving the account.
  Future<void> clear() async {
    dispose();
    await AndroidTV3Bridge.method.invokeMethod<void>('clearHomeWidget');
  }

  void dispose() {
    _generation++;
    _midnight?.cancel();
    unawaited(_finance?.cancel());
    unawaited(_tasks?.cancel());
  }
}
