import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:finai/core/types/result.dart';
import 'package:finai/features/assistant/application/assistant_controller.dart';
import 'package:finai/features/assistant/domain/assistant_models.dart';
import 'package:finai/features/assistant/finai_ai/finai_ai.dart';
import 'package:finai/features/dashboard/domain/dashboard_repository.dart';
import 'package:finai/features/tasks/domain/entities/task.dart';
import 'package:finai/features/tasks/domain/entities/task_draft.dart';
import 'package:finai/features/tasks/domain/entities/task_priority.dart';
import 'package:finai/features/tasks/domain/entities/task_query.dart';
import 'package:finai/features/tasks/domain/entities/task_status.dart';
import 'package:flutter_test/flutter_test.dart';

import '../native_inbox/bank_drafts_test.dart' show FakeEditor, ReceiptWriter;
import 'fake_assistant_service_test.dart' show Reader, row;

// Thứ Năm 24/12/2026, 15:30.
final now = DateTime(2026, 12, 24, 15, 30);

class Ledger implements DashboardReader {
  Ledger({this.persistent = true});
  final bool persistent;

  @override
  Stream<DashboardOverview> watchOverview(DateTime month) async* {
    DashboardTransaction tx(
      String title,
      int amount,
      DateTime at, [
      FinanceCategory category = FinanceCategory.food,
    ]) => DashboardTransaction(
      id: title,
      title: title,
      amount: amount,
      occurredAt: at.toUtc(),
      category: category,
    );
    yield DashboardOverview(
      balance: 1250000,
      income: 0,
      expense: 0,
      budget: 0,
      upcoming: const [],
      isDemo: true,
      isPersistent: persistent,
      transactions: month.month != 12
          ? [tx('Tháng trước', -99000, DateTime(2026, 11, 20))]
          : [
              tx('Cơm trưa', -40000, DateTime(2026, 12, 24, 12)),
              tx('Trà sữa', -45000, DateTime(2026, 12, 24, 14)),
              tx(
                'Xăng',
                -70000,
                DateTime(2026, 12, 23, 8),
                FinanceCategory.transport,
              ),
              tx('Lương', 5000000, DateTime(2026, 12, 2)),
            ],
    );
  }
}

void main() {
  final range = TaskQuery(
    start: DateTime(2026, 12, 21),
    end: DateTime(2026, 12, 28),
  );
  final writer = ReceiptWriter();
  final editor = FakeEditor();
  final created = <TaskDraft>[];
  FinAiAssistant ai({bool persistent = true, Reader? tasks}) => FinAiAssistant(
    tasks: tasks ?? Reader([]),
    finance: Ledger(persistent: persistent),
    writer: writer,
    editor: editor,
    createTask: (draft) async {
      created.add(draft);
      return Success(
        Task(
          id: '1',
          title: draft.title,
          startAt: draft.startAt,
          endAt: draft.endAt,
          priority: TaskPriority.medium,
          status: TaskStatus.pending,
          createdAt: now,
          updatedAt: now,
        ),
      );
    },
    now: () => now,
    random: Random(1),
  );
  Future<List<AssistantEvent>> events(String text, [FinAiAssistant? service]) =>
      (service ?? ai())
          .reply(AssistantRequest(text: text, query: range))
          .toList();
  Future<String> ask(String text, [FinAiAssistant? service]) async =>
      (await events(text, service)).whereType<AssistantText>().single.text;

  test('Dart đoán giống Python trên toàn bộ câu kiểm tra', () {
    final rows = jsonDecode(
      File('tool/assistant_ai/doi_chieu.json').readAsStringSync(),
    ) as List;
    expect(rows, isNotEmpty);
    for (final item in rows) {
      final guess = BoHieuYDinh().doan(item['text'] as String);
      // Hai ý định sát điểm nhau có thể đổi chỗ khi nén trọng số.
      if ((item['p'] as num) > 0.35) {
        expect(guess.ten, item['label'], reason: item['text'] as String);
      }
      expect(guess.xacSuat, closeTo(item['p'] as num, 0.03));
    }
  });

  test('đọc số tiền kiểu nói thường ngày', () {
    for (final (text, amount) in [
      ('trà sữa 45k', 45000),
      ('ăn 50 nghìn', 50000),
      ('trọ 2tr5', 2500000),
      ('lương 7 triệu 5', 7500000),
      ('1,5 triệu', 1500000),
      ('3 triệu rưỡi', 3500000),
      ('1tr250', 1250000),
      ('189.000', 189000),
      ('1.500.000đ', 1500000),
      ('1.200k', 1200000),
      ('2 trăm nghìn', 200000),
      ('5 chục', 50000),
      ('2 củ', 2000000),
    ]) {
      expect(TachThongTin(text, now).soTien(), [amount], reason: text);
    }
    expect(TachThongTin('cơm 40k nước 10k', now).soTien(), hasLength(2));
    expect(TachThongTin('mua 2 cái', now).soTien(), isEmpty);
  });

  test('đọc ngày và giờ', () {
    DateTime? day(String text) => TachThongTin(text, now).ngay()?.start;
    expect(day('hôm qua'), DateTime(2026, 12, 23));
    expect(day('nay xài gì'), DateTime(2026, 12, 24));
    expect(day('khoản này là gì'), isNull);
    expect(day('tuần này'), DateTime(2026, 12, 21));
    expect(day('tuần trước'), DateTime(2026, 12, 14));
    expect(day('tháng trước'), DateTime(2026, 11));
    expect(day('3 ngày qua'), DateTime(2026, 12, 22));
    expect(day('mai đi học'), DateTime(2026, 12, 25));
    expect(day('chủ nhật'), DateTime(2026, 12, 27));
    expect(day('thứ hai'), DateTime(2026, 12, 28));
    expect(day('ngày 5/12'), DateTime(2026, 12, 5));
    expect(day('một ly cà phê'), isNull);
    for (final (text, time) in [
      ('8h', (8, 0)),
      ('9h30', (9, 30)),
      ('7 giờ tối', (19, 0)),
      ('3h chiều', (15, 0)),
      ('20:15', (20, 15)),
      ('tối nay 8 giờ', (20, 0)),
      ('6 giờ rưỡi sáng', (6, 30)),
    ]) {
      expect(TachThongTin(text, now).gio(), time, reason: text);
    }
  });

  test('trả lời bằng số thật trong sổ', () async {
    expect(await ask('số dư'), contains('1.250.000 ₫'));
    final today = await ask('nay xài bao nhiêu');
    expect(today, contains('85.000 ₫'));
    expect(today, contains('Ăn uống: 85.000 ₫ (100%)'));
    expect(await ask('hôm qua tiêu hết bao nhiêu'), contains('70.000 ₫'));
    expect(await ask('tháng này thu được bao nhiêu'), contains('5.000.000 ₫'));
    expect(await ask('tháng trước chi bao nhiêu'), contains('99.000 ₫'));
    expect(
      (await events('số dư', ai(persistent: false))).single,
      isA<AssistantError>(),
    );
  });

  test('ghi khoản chi phải chờ xác nhận, bấm lại sau lỗi giữ khóa', () async {
    final chat = AssistantController(service: ai(), query: range);
    chat.send('hôm qua ăn phở 50k');
    while (chat.replying) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(writer.receipts, isEmpty);
    expect(chat.messages.last.text, contains('50.000 ₫'));
    writer.reject = true;
    await chat.confirmAction();
    expect(chat.actionError, 'bad request');
    expect(chat.action, isNotNull);
    writer.reject = false;
    await chat.confirmAction();
    final saved = writer.receipts.values.single;
    expect(saved.title, 'Ăn phở');
    expect(saved.amount, 50000);
    expect(saved.category, FinanceCategory.food);
    expect(saved.occurredAt.day, 23);
    expect(chat.action, isNull);
    expect(chat.messages.last.text, startsWith('Đã ghi'));
    chat.dispose();
  });

  test('khoản thu và khoản chi không bị lẫn chiều', () async {
    final offer = (await events('mẹ cho 200k')).whereType<AssistantAction>();
    expect(offer.single.label, 'Ghi khoản thu');
    await offer.single.run();
    expect(editor.incomes.single.amount, 200000);
    expect(
      (await events('trà sữa 45k')).whereType<AssistantAction>().single.label,
      'Ghi khoản chi',
    );
    for (final (text, label) in [
      ('ba gửi 2 triệu', 'Ghi khoản thu'),
      ('bạn trả nợ 150k', 'Ghi khoản thu'),
      ('cho em 50k', 'Ghi khoản chi'),
      ('biếu mẹ 1 triệu', 'Ghi khoản chi'),
    ]) {
      expect(
        (await events(text)).whereType<AssistantAction>().single.label,
        label,
        reason: text,
      );
    }
    expect(await ask('thêm khoản chi'), contains('bao nhiêu tiền'));
    expect(
      (await events('cơm 40k nước 10k')).whereType<AssistantAction>(),
      isEmpty,
    );
  });

  test('tạo việc đúng ngày giờ và tên', () async {
    final offer = (await events('nhắc tao mai 8h nộp báo cáo'))
        .whereType<AssistantAction>()
        .single;
    expect(created, isEmpty);
    await offer.run();
    expect(created.single.title, 'Nộp báo cáo');
    expect(created.single.startAt.toLocal(), DateTime(2026, 12, 25, 8));
  });

  test('xem việc và tiến độ theo ngày trong câu', () async {
    final reader = Reader([
      row('1', 'Nộp bài', status: TaskStatus.completed),
      row('2', 'Họp nhóm', priority: TaskPriority.high),
    ]);
    expect(
      await ask('mai có việc gì', ai(tasks: reader)),
      contains('Họp nhóm'),
    );
    expect(reader.received!.start.toLocal(), DateTime(2026, 12, 25));
    expect(await ask('tiến độ', ai(tasks: reader)), contains('1/2 việc (50%)'));
    expect(reader.received, same(range));
    expect(
      await ask('việc ưu tiên cao', ai(tasks: reader)),
      isNot(contains('Nộp bài')),
    );
  });

  test('ngoài phạm vi thì nói rõ, không bịa', () async {
    for (final text in ['mai có mưa không', 'nên mua bitcoin không', '???']) {
      final all = await events(text);
      expect(all.whereType<AssistantAction>(), isEmpty, reason: text);
      expect(
        all.whereType<AssistantText>().single.text,
        contains('Thử nói'),
        reason: text,
      );
    }
  });

  test('chưa có hũ thì báo chưa kết nối', () async {
    expect(await ask('các hũ còn bao nhiêu'), contains('Chưa kết nối'));
  });
}
