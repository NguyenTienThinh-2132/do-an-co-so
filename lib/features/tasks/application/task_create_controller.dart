import '../../../core/types/result.dart';
import '../../../core/utils/request_id.dart';
import '../domain/entities/task.dart';
import '../domain/entities/task_draft.dart';
import 'task_form_controller.dart';

/// Một lần mở form dùng một khóa chống trùng. Lưu lỗi rồi thử lại gửi
/// cùng khóa, nên mất phản hồi sau khi máy chủ đã lưu không tạo bản thứ hai.
class TaskCreateController extends TaskFormController {
  TaskCreateController({
    required super.repository,
    String Function()? newRequestId,
  }) : _newRequestId = newRequestId ?? newUuidV4 {
    _requestId = _newRequestId();
  }

  final String Function() _newRequestId;
  late String _requestId;

  /// Khóa đang dùng cho lần nhập hiện tại.
  String get requestId => _requestId;

  @override
  void reset() {
    if (!saving) _requestId = _newRequestId();
    super.reset();
  }

  @override
  Future<Task?> submit(TaskDraft draft) async {
    final created = await super.submit(draft);
    if (created != null) _requestId = _newRequestId();
    return created;
  }

  @override
  Future<Result<Task>> persist(TaskDraft draft) =>
      repository.create(draft.withRequestId(_requestId));
}
