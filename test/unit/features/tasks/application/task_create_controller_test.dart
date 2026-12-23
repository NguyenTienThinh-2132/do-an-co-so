import 'package:finai/core/types/app_failure.dart';
import 'package:finai/core/types/result.dart';
import 'package:finai/core/utils/request_id.dart';
import 'package:finai/features/tasks/application/task_create_controller.dart';
import 'package:finai/features/tasks/domain/entities/task.dart';
import 'package:finai/features/tasks/domain/entities/task_draft.dart';
import 'package:finai/features/tasks/domain/entities/task_priority.dart';
import 'package:finai/features/tasks/domain/entities/task_status.dart';
import 'package:finai/features/tasks/domain/repositories/task_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class _Repository implements TaskRepository {
  final keys = <String?>[];
  final results = <Result<Task>>[];

  @override
  Future<Result<Task>> create(TaskDraft draft) async {
    keys.add(draft.requestId);
    return results.removeAt(0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final start = DateTime.utc(2026, 12, 23, 2);
  final end = DateTime.utc(2026, 12, 23, 3);
  TaskDraft draft() => TaskDraft(title: 'Nộp báo cáo', startAt: start, endAt: end);
  Task task() => Task(
    id: 'id-1',
    title: 'Nộp báo cáo',
    startAt: start,
    endAt: end,
    priority: TaskPriority.medium,
    status: TaskStatus.pending,
    createdAt: start,
    updatedAt: start,
  );
  const lost = Failure<Task>(
    AppFailure(code: AppFailureCode.unavailable, message: 'Mất phản hồi'),
  );

  test('thử lại sau lỗi dùng lại khóa, lần nhập mới dùng khóa mới', () async {
    var n = 0;
    final repository = _Repository()
      ..results.addAll([lost, Success(task()), Success(task())]);
    final controller = TaskCreateController(
      repository: repository,
      newRequestId: () => 'key-${++n}',
    );
    addTearDown(controller.dispose);

    expect(await controller.submit(draft()), isNull);
    expect(await controller.submit(draft()), isNotNull);
    expect(await controller.submit(draft()), isNotNull);
    expect(repository.keys, ['key-1', 'key-1', 'key-2']);
  });

  test('mở lại form sinh khóa mới', () {
    var n = 0;
    final controller = TaskCreateController(
      repository: _Repository(),
      newRequestId: () => 'key-${++n}',
    );
    addTearDown(controller.dispose);
    final first = controller.requestId;
    controller.reset();
    expect(controller.requestId, isNot(first));
  });

  test('khóa mặc định là UUID v4', () {
    final pattern = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    for (var i = 0; i < 50; i++) {
      expect(newUuidV4(), matches(pattern));
    }
  });
}
