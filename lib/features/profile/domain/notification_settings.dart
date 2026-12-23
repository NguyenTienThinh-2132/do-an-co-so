import '../../../core/types/result.dart';

/// Quyền thông báo của Android dùng trong màn Hồ sơ.
abstract interface class NotificationSettings {
  Future<Result<bool>> canNotify();
  Future<Result<bool>> requestNotifications();
  Future<Result<void>> openNotificationSettings();
  Future<Result<bool>> isAccessGranted();
  Future<Result<void>> openAccessSettings();
  Future<Result<bool>> canScheduleExact();
  Future<Result<void>> openExactAlarmSettings();
}
