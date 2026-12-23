import 'package:finai/core/types/result.dart';
import 'package:finai/features/profile/domain/notification_settings.dart';
import 'package:finai/features/profile/presentation/notification_settings_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeSettings implements NotificationSettings {
  bool notify = false;
  bool allow = true;
  bool access = false;
  final opened = <String>[];
  @override
  Future<Result<bool>> canNotify() async => Success(notify);
  @override
  Future<Result<bool>> requestNotifications() async {
    notify = allow;
    return Success(notify);
  }

  @override
  Future<Result<void>> openNotificationSettings() async {
    opened.add('notify');
    return const Success(null);
  }

  @override
  Future<Result<bool>> isAccessGranted() async => Success(access);
  @override
  Future<Result<void>> openAccessSettings() async {
    opened.add('access');
    return const Success(null);
  }

  @override
  Future<Result<bool>> canScheduleExact() async => const Success(true);
  @override
  Future<Result<void>> openExactAlarmSettings() async {
    opened.add('exact');
    return const Success(null);
  }
}

void main() {
  Future<void> open(WidgetTester tester, FakeSettings settings) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NotificationSettingsSection(settings: settings)),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool isOn(WidgetTester tester, String title) => tester
      .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, title))
      .value;

  testWidgets('bật thông báo xin quyền, tắt thì mở Cài đặt', (tester) async {
    const title = 'Nhận thông báo từ FinAI';
    final settings = FakeSettings();
    await open(tester, settings);
    expect(isOn(tester, title), isFalse);
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(isOn(tester, title), isTrue);
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(settings.opened, ['notify']);
  });

  testWidgets('bị chặn thì có nút mở Cài đặt, quay lại app cập nhật quyền', (
    tester,
  ) async {
    final settings = FakeSettings()..allow = false;
    await open(tester, settings);
    await tester.tap(find.text('Nhận thông báo từ FinAI'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Mở Cài đặt để bật'));
    await tester.tap(find.text('Đọc thông báo ngân hàng'));
    expect(settings.opened, ['notify', 'access']);
    settings
      ..notify = true
      ..access = true;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(isOn(tester, 'Đọc thông báo ngân hàng'), isTrue);
    expect(find.textContaining('Mở Cài đặt để bật'), findsNothing);
  });
}
