import 'package:flutter/material.dart';

import '../../../core/types/result.dart';
import '../domain/notification_settings.dart';

/// Các công tắc quyền thông báo. App chỉ xin được quyền, không tự tắt được,
/// nên khi tắt sẽ mở đúng trang Cài đặt Android.
class NotificationSettingsSection extends StatefulWidget {
  const NotificationSettingsSection({super.key, required this.settings});
  final NotificationSettings settings;

  @override
  State<NotificationSettingsSection> createState() =>
      _NotificationSettingsSectionState();
}

class _NotificationSettingsSectionState
    extends State<NotificationSettingsSection>
    with WidgetsBindingObserver {
  bool _notify = false;
  bool _access = false;
  bool _exact = false;
  bool _loading = true;
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    final states = await Future.wait([
      widget.settings.canNotify(),
      widget.settings.isAccessGranted(),
      widget.settings.canScheduleExact(),
    ]);
    if (!mounted) return;
    bool on(Result<bool> state) => state is Success<bool> && state.value;
    setState(() {
      _notify = on(states[0]);
      _access = on(states[1]);
      _exact = on(states[2]);
      _loading = false;
      if (_notify) _blocked = false;
    });
  }

  Future<void> _toggleNotify(bool on) async {
    if (!on) {
      await widget.settings.openNotificationSettings();
      return;
    }
    final result = await widget.settings.requestNotifications();
    if (!mounted) return;
    setState(() => _blocked = result is! Success<bool> || !result.value);
    await _refresh();
  }

  Widget _tile(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> onChanged,
  ) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: Text(subtitle),
    value: value,
    onChanged: _loading ? null : onChanged,
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        'Cài đặt thông báo',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      _tile(
        'Nhận thông báo từ FinAI',
        'Nhắc việc và các tin của app',
        _notify,
        _toggleNotify,
      ),
      if (_blocked)
        TextButton(
          onPressed: widget.settings.openNotificationSettings,
          child: const Text('Android đang chặn. Mở Cài đặt để bật'),
        ),
      _tile(
        'Đọc thông báo ngân hàng',
        'Để gợi ý khoản thu chi và đổi ảnh widget',
        _access,
        (_) => widget.settings.openAccessSettings(),
      ),
      TextButton.icon(
        onPressed: () => Navigator.pushNamed(context, '/native-inbox'),
        icon: const Icon(Icons.inbox_outlined),
        label: const Text('Xem thông báo đã ghi nhận'),
      ),
      _tile(
        'Nhắc việc đúng giờ',
        'Cho phép đặt báo thức chính xác',
        _exact,
        (_) => widget.settings.openExactAlarmSettings(),
      ),
    ],
  );
}
