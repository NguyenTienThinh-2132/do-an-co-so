import 'package:finai/features/assistant/application/assistant_controller.dart';
import 'package:finai/features/assistant/finai_ai/finai_ai.dart';
import 'package:finai/features/assistant/presentation/assistant_page.dart';
import 'package:finai/features/tasks/domain/entities/task_query.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../unit/features/assistant/fake_assistant_service_test.dart'
    show Reader;
import '../../../unit/features/native_inbox/bank_drafts_test.dart'
    show ReceiptWriter;

void main() {
  testWidgets('nói khoản chi, thôi hoặc ghi; đổi được AI', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final writer = ReceiptWriter();
    final chat = AssistantController(
      service: FinAiAssistant(tasks: Reader([]), writer: writer),
      query: TaskQuery(
        start: DateTime(2026, 12, 24),
        end: DateTime(2026, 12, 25),
      ),
    );
    var switched = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AssistantPage(
          controller: chat,
          simulated: false,
          modeLabel: 'AI của FinAI, chạy trên máy',
          switchLabel: 'Dùng Gemini',
          onSwitch: () => switched++,
        ),
      ),
    );
    expect(find.text('AI của FinAI, chạy trên máy'), findsOneWidget);

    Future<void> say(String text) async {
      await tester.enterText(find.byKey(const Key('assistant-input')), text);
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant-send')));
      await tester.pumpAndSettle();
    }

    await say('trà sữa 45k');
    await tester.tap(find.text('Thôi'));
    await tester.pumpAndSettle();
    expect(find.text('Ghi khoản chi'), findsNothing);
    expect(writer.calls, 0);

    await say('trà sữa 45k');
    await tester.tap(find.text('Ghi khoản chi'));
    await tester.pumpAndSettle();
    expect(writer.receipts.values.single.amount, 45000);
    expect(find.textContaining('Đã ghi: Trà sữa'), findsOneWidget);
    expect(find.text('Ghi khoản chi'), findsNothing);

    await tester.tap(find.byTooltip('Đổi AI'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dùng Gemini'));
    await tester.pumpAndSettle();
    expect(switched, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    chat.dispose();
  });
}
