import 'dart:convert';
import 'dart:io';

import 'package:finai/core/utils/money_format.dart';
import 'package:finai/features/assistant/data/fake_assistant_service.dart';
import 'package:finai/features/assistant/domain/assistant_models.dart';
import 'package:finai/features/finance/domain/expense_totals.dart';
import 'package:finai/features/tasks/data/datasources/task_remote_datasource.dart';
import 'package:finai/features/tasks/data/repositories/http_task_repository.dart';
import 'package:finai/features/tasks/domain/entities/task_query.dart';
import 'package:finai/features/tasks/integration/repository_task_reader.dart';
import 'package:finai/features/finance/data/remote_finance_repository.dart';
import 'package:finai/features/finance/domain/cash_flow_report.dart';
import 'package:finai/features/jars/domain/jar_repository.dart';
import 'package:finai/features/native_inbox/application/bank_drafts.dart';
import 'package:finai/features/native_inbox/domain/native_event.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../unit/features/native_inbox/bank_drafts_test.dart' show MemoryDrafts;

const _url = String.fromEnvironment('TV3_QA_API_BASE_URL');

class _DropReply extends http.BaseClient {
  final inner = http.Client();
  final requests = <(String?, String)>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is! http.Request || !request.url.path.endsWith('/expenses')) {
      return inner.send(request);
    }
    requests.add((request.headers['Idempotency-Key'], request.body));
    final drop = requests.length == 1;
    final response = await inner.send(request);
    if (drop && response.statusCode == 201) {
      await response.stream.drain<void>();
      throw http.ClientException('QA discarded committed response');
    }
    return response;
  }

  @override
  void close() => inner.close();
}

void main() {
  test(
    'bank retry after real commit keeps one ledger transaction',
    () async {
      final base = Uri.parse(_url);
      expect(base.host, '127.0.0.1');
      expect(base.path, '/api');
      expect(
        (await http.get(base.replace(path: '/__qa/info'))).statusCode,
        200,
        reason: 'Only use the disposable TV3 QA database',
      );
      final client = _DropReply();
      final repository = RemoteFinanceRepository(client: client, baseUrl: base);
      addTearDown(() async {
        await repository.dispose();
        client.close();
      });

      final now = DateTime.now();
      final before = await repository.watchOverview(now).first;
      final store = MemoryDrafts();
      final drafts = BankDrafts(store, repository);
      final source = 'qa-host-${now.microsecondsSinceEpoch}';
      const sampleFile = 'test/fixtures/native_inbox/tpbank_redacted.json';
      final sample = jsonDecode(File(sampleFile).readAsStringSync()) as Map;
      for (final id in ['pending', 'live']) {
        expect(
          await drafts.stage(
            NativeEvent(
              id: id,
              kind: 'bankNotification',
              receivedAt: now,
              data: {
                'bankId': sample['bankId'],
                'bankName': 'TPBank',
                'text': sample['text'],
                'sourceKey': source,
              },
            ),
          ),
          isTrue,
        );
      }
      final draft = (await store.list()).single;
      final key = draft['key'] as String;
      await store.change({...draft, 'title': source}, 'draft');
      final first = drafts.confirm(key);
      final failed = expectLater(first, throwsA(isA<FinanceRuleException>()));
      await drafts.confirm(key);
      await failed;
      expect((await store.list()).single['state'], 'saving');
      final committed = await repository.watchOverview(now).first;
      expect(committed.expense, before.expense + 75000);

      await BankDrafts(store, repository).confirm(key);
      expect(await store.list(), isEmpty);
      expect(client.requests, hasLength(2));
      expect(client.requests.first, client.requests.last);
      expect(client.requests.first.$1, 'bank:$source');
      final home = await repository.watchOverview(now).first;
      final jars = await repository.watchJars().first;
      final report = CashFlowReport.fromTransactions(
        transactions: home.transactions,
        month: now,
        type: CashFlowType.expense,
      );
      expect(home.transactions.where((t) => t.title == source), hasLength(1));
      expect(home.expense, committed.expense);
      expect(jars.accountBalance, home.balance);
      expect(report.total, home.expense);
      final taskRepository = HttpTaskRepository(
        datasource: TaskRemoteDatasource(client: client, baseUrl: base),
        cacheNamespace: 'tv3-qa',
      );
      addTearDown(taskRepository.dispose);
      final assistant = FakeAssistantService(
        tasks: RepositoryTaskReader(repository: taskRepository),
        finance: repository,
        now: () => now,
        delay: Duration.zero,
      );
      final day = DateTime(now.year, now.month, now.day);
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      final query = TaskQuery(
        start: DateTime(now.year, now.month),
        end: DateTime(now.year, now.month + 1),
      );
      Future<String> ask(String text) async {
        final events = await assistant
            .reply(AssistantRequest(text: text, query: query))
            .toList();
        return events.whereType<AssistantText>().single.text;
      }

      expect(await ask('Số dư'), contains(formatVnd(home.balance)));
      expect(
        await ask('Tổng chi hôm nay'),
        contains(formatVnd(expenseInRange(home.transactions, day, tomorrow))),
      );
      expect(
        await ask('Tổng chi trong khoảng này'),
        contains(formatVnd(home.expense)),
      );
      expect(
        await ask('Việc trong khoảng này'),
        contains('TV3 QA • công việc sắp tới'),
      );
    },
    skip: _url.isEmpty
        ? 'Pass TV3_QA_API_BASE_URL for the isolated QA server'
        : false,
  );
}
