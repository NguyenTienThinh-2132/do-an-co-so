import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:finai/core/types/result.dart';
import 'package:finai/features/assistant/application/assistant_controller.dart';
import 'package:finai/features/assistant/data/fake_assistant_service.dart';
import 'package:finai/features/assistant/domain/assistant_models.dart';
import 'package:finai/features/assistant/presentation/assistant_page.dart';
import 'package:finai/features/receipts/data/receipt_scanner.dart';
import 'package:finai/features/receipts/domain/receipt_parser.dart';
import 'package:finai/features/tasks/domain/entities/task_query.dart';
import 'package:finai/features/tasks/domain/ports/task_reader.dart';
import 'package:finai/features/tasks/domain/ports/task_dto.dart';
import 'package:image_picker/image_picker.dart';

ScannedReceipt scanText(String text, {int? total, int? paid}) => ScannedReceipt(
  image: XFile('fixture.png'),
  imageHash: 'a' * 64,
  rawText: text,
  reading: ReceiptReading(
    amounts: const [],
    dates: const [],
    merchants: const [
      ReceiptCandidate('Bách Hóa Xanh', 'Bách Hóa Xanh', 8, ''),
    ],
    hasForeignCurrency: false,
    printedTotal: total,
    paidAmount: paid,
  ),
);

class EmptyReader implements TaskReader {
  int calls = 0;
  @override
  Future<Result<List<TaskDto>>> getTasks(TaskQuery query) async {
    calls++;
    return const Success([]);
  }
}

void main() {
  Future<(AssistantController, List<String>)> openVoice(
    WidgetTester tester,
    String Function(int turn) hear,
  ) async {
    const channel = MethodChannel('finai/voice');
    final calls = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'listen'
          ? hear(calls.where((name) => name == 'listen').length)
          : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final chat = AssistantController(
      service: FakeAssistantService(tasks: EmptyReader()),
      query: TaskQuery(
        start: DateTime(2026, 12, 23),
        end: DateTime(2026, 12, 24),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AssistantPage(
          controller: chat,
          voiceEnabled: true,
          recognizeSpeech: () async => null,
        ),
      ),
    );
    expect(find.textContaining('Hey FinAI'), findsNothing);
    await tester.tap(find.byTooltip('Nhập bằng giọng nói'));
    await tester.pump();
    return (chat, calls);
  }

  testWidgets('chạm micro, nói là gửi luôn, im lặng sau câu trả lời thì tắt', (
    tester,
  ) async {
    final (chat, calls) = await openVoice(
      tester,
      (turn) => turn == 1 ? 'công việc hôm nay' : '',
    );
    expect(chat.messages.first.text, 'công việc hôm nay');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(calls, ['listen', 'speak', 'listen', 'stop']);
    expect(chat.messages.length, 2);
    expect(find.textContaining('· Dừng'), findsNothing);
    expect(find.textContaining('Chưa nghe thấy gì'), findsNothing);
    expect(find.byTooltip('Nhập bằng giọng nói'), findsOneWidget);
  });

  testWidgets('chạm micro mà không nói thì báo và không gửi', (tester) async {
    final (chat, calls) = await openVoice(tester, (_) => '');
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('Chưa nghe thấy gì'), findsOneWidget);
    expect(calls, ['listen', 'stop']);
    expect(chat.messages, isEmpty);
  });

  testWidgets('micro bận thì tự thử lại rồi gửi', (tester) async {
    final (chat, calls) = await openVoice(
      tester,
      (turn) => switch (turn) {
        1 => throw PlatformException(code: 'retry', message: '8'),
        2 => 'tiến độ',
        _ => '',
      },
    );
    expect(chat.messages, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(chat.messages.first.text, 'tiến độ');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(calls.where((name) => name == 'listen').length, 3);
  });

  AssistantController controller(EmptyReader reader) => AssistantController(
    service: FakeAssistantService(tasks: reader),
    query: TaskQuery(
      start: DateTime(2026, 11, 13),
      end: DateTime(2026, 11, 14),
    ),
  );
  testWidgets('ảnh thư viện thêm chữ vào bản nháp và chỉ gửi khi bấm Gửi', (
    tester,
  ) async {
    final c = controller(EmptyReader());
    final sources = <ReceiptImageSource>[];
    await tester.pumpWidget(
      MaterialApp(
        home: AssistantPage(
          controller: c,
          scanImage: (source) async {
            sources.add(source);
            return scanText('Cà phê\n85.000 VND');
          },
        ),
      ),
    );
    final input = find.byKey(const Key('assistant-input'));
    await tester.enterText(input, 'Đọc giúp tôi:');
    await tester.tap(find.byTooltip('Đọc chữ từ ảnh'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chọn ảnh từ thư viện'));
    await tester.pumpAndSettle();
    expect(sources, [ReceiptImageSource.gallery]);
    expect(
      tester.widget<TextField>(input).controller!.text,
      'Đọc giúp tôi:\nCà phê\n85.000 VND',
    );
    expect(c.messages, isEmpty);
    await tester.enterText(input, 'Cà phê 85.000 VND');
    await tester.pump();
    await tester.tap(find.byTooltip('Gửi'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.messages.first.text, 'Cà phê 85.000 VND');
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('hủy, ảnh rỗng và lỗi camera giữ nguyên bản nháp', (
    tester,
  ) async {
    final c = controller(EmptyReader());
    String? result;
    var denied = false;
    await tester.pumpWidget(
      MaterialApp(
        home: AssistantPage(
          controller: c,
          scanImage: (source) async {
            expect(source, ReceiptImageSource.camera);
            if (denied) throw PlatformException(code: 'camera_access_denied');
            return result == null ? null : scanText(result);
          },
        ),
      ),
    );
    final input = find.byKey(const Key('assistant-input'));
    await tester.enterText(input, 'Giữ nội dung');
    Future<void> camera() async {
      await tester.tap(find.byTooltip('Đọc chữ từ ảnh'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chụp ảnh'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, 'Giữ nội dung');
    }

    await camera();
    result = ' ';
    await camera();
    expect(find.textContaining('Không tìm thấy chữ'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    denied = true;
    await camera();
    expect(find.textContaining('Chưa cấp quyền camera'), findsOneWidget);
    expect(c.messages, isEmpty);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('thẻ hóa đơn giữ hai số tiền và chuyển khoản thực trả đã sửa', (
    tester,
  ) async {
    final c = controller(EmptyReader());
    int? draftAmount;
    String? receiptKey;
    final scan = scanText(
      'Tổng tiền 322,130\nThanh toán 322,000',
      total: 322130,
      paid: 322000,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AssistantPage(
          controller: c,
          scanImage: (_) async => scan,
          reviewExpense: (_, review) async {
            draftAmount = review.paid;
            receiptKey = review.scan.imageHash;
          },
        ),
      ),
    );
    await tester.tap(find.byTooltip('Đọc chữ từ ảnh'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chọn ảnh từ thư viện'));
    await tester.pumpAndSettle();
    expect(find.textContaining('322.130'), findsOneWidget);
    expect(find.textContaining('322.000'), findsOneWidget);
    await tester.tap(find.text('Xem chữ OCR gốc'));
    await tester.pumpAndSettle();
    expect(find.text(scan.rawText), findsOneWidget);
    await tester.tap(find.text('Đóng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sửa thông tin'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Thực trả'),
      '320000',
    );
    await tester.tap(find.text('Áp dụng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tạo bản nháp khoản chi'));
    await tester.pumpAndSettle();
    expect(draftAmount, 320000);
    expect(receiptKey, scan.imageHash);
    expect(c.messages, isEmpty);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('giọng nói chỉ điền vào ô nhập, có thể sửa rồi gửi', (
    tester,
  ) async {
    final c = controller(EmptyReader());
    await tester.pumpWidget(
      MaterialApp(
        home: AssistantPage(
          controller: c,
          recognizeSpeech: () async => 'Tổng chi hôm nay',
        ),
      ),
    );
    final input = find.byKey(const Key('assistant-input'));
    await tester.tap(find.byTooltip('Nhập bằng giọng nói'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(input).controller!.text,
      'Tổng chi hôm nay',
    );
    expect(c.messages, isEmpty);
    await tester.enterText(input, 'Việc trong khoảng này');
    await tester.pump();
    await tester.tap(find.byTooltip('Gửi'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 400));
    expect(c.messages.first.text, 'Việc trong khoảng này');
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('hủy và lỗi giọng nói giữ văn bản đã nhập', (tester) async {
    final c = controller(EmptyReader());
    String? errorCode;
    await tester.pumpWidget(
      MaterialApp(
        home: AssistantPage(
          controller: c,
          recognizeSpeech: () async {
            final code = errorCode;
            if (code != null) throw PlatformException(code: code);
            return null;
          },
        ),
      ),
    );
    final input = find.byKey(const Key('assistant-input'));
    final mic = find.byTooltip('Nhập bằng giọng nói');
    await tester.enterText(input, 'Đang soạn');
    await tester.tap(mic);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, 'Đang soạn');

    errorCode = 'microphoneDenied';
    await tester.tap(mic);
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa cấp quyền micro'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    errorCode = 'speechFailed';
    await tester.tap(mic);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Chưa nhận dạng được giọng nói'),
      findsOneWidget,
    );
    expect(tester.widget<TextField>(input).controller!.text, 'Đang soạn');
    expect(c.messages, isEmpty);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('tin nhắn trắng không gửi, luôn có nhãn mô phỏng', (
    tester,
  ) async {
    final reader = EmptyReader();
    final c = controller(reader);
    await tester.pumpWidget(MaterialApp(home: AssistantPage(controller: c)));
    await tester.enterText(find.byKey(const Key('assistant-input')), '   ');
    await tester.pump();
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('assistant-send')))
          .onPressed,
      isNull,
    );
    expect(find.text('Chế độ mô phỏng'), findsOneWidget);
    expect(c.messages, isEmpty);
    expect(reader.calls, 0);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets('kịch bản chậm có Dừng; hủy không hiện câu trả lời sau đó', (
    tester,
  ) async {
    final reader = EmptyReader();
    final c = controller(reader);
    await tester.pumpWidget(MaterialApp(home: AssistantPage(controller: c)));
    await tester.tap(find.byTooltip('Kịch bản mẫu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chậm'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'Việc trong khoảng này'));
    await tester.pump();
    expect(find.text('Đang trả lời…'), findsOneWidget);
    expect(find.text('Dừng'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('assistant-input')))
          .enabled,
      isFalse,
    );
    await tester.tap(find.text('Dừng'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expect(c.replying, isFalse);
    expect(reader.calls, 0);
    expect(c.messages.where((m) => m.role == ChatRole.assistant), isEmpty);
    expect(find.text('Đang trả lời…'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets(
    'kịch bản lỗi hiện Thử lại; thành công không thêm trùng câu hỏi',
    (tester) async {
      final reader = EmptyReader();
      final c = controller(reader);
      await tester.pumpWidget(MaterialApp(home: AssistantPage(controller: c)));
      await tester.tap(find.byTooltip('Kịch bản mẫu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lỗi thử nghiệm'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, 'Tiến độ'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(c.failure, isNotNull);
      expect(find.text('Thử lại'), findsOneWidget);
      expect(reader.calls, 0);
      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(c.failure, isNull);
      expect(c.replying, isFalse);
      expect(reader.calls, 1);
      expect(c.messages.where((m) => m.role == ChatRole.user), hasLength(1));
      expect(
        c.messages.where((m) => m.role == ChatRole.assistant).single.text,
        contains('0/0 công việc'),
      );
      expect(find.text('Thử lại'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
  );
}
