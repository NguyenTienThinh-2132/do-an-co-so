import 'package:finai/features/profile/presentation/notification_access_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('chỉ mở Cài đặt khi người dùng đồng ý', (tester) async {
    final answers = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                answers.add(await showNotificationAccessDialog(context)),
            child: const Text('hỏi'),
          ),
        ),
      ),
    );
    for (final choice in ['Để sau', 'Mở Cài đặt']) {
      await tester.tap(find.text('hỏi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
    }
    expect(answers, [false, true]);
  });
}
