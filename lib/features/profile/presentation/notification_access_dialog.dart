import 'package:flutter/material.dart';

/// Android bắt người dùng tự bật quyền này trong Cài đặt, app chỉ mở đúng trang.
Future<bool> showNotificationAccessDialog(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tự ghi nhận thông báo ngân hàng?'),
        content: const Text(
          'FinAI đọc biến động số dư, tự phân loại rồi lưu thành bản nháp chờ bạn xác nhận. '
          'Thông báo OTP và app khác đều bị bỏ qua.\n\n'
          'Ở màn tiếp theo, hãy bật công tắc cho FinAI.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Để sau'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Mở Cài đặt'),
          ),
        ],
      ),
    ) ??
    false;
