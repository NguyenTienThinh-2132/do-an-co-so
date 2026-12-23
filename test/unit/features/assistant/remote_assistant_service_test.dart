import 'dart:async';
import 'dart:convert';

import 'package:finai/features/assistant/data/remote_assistant_service.dart';
import 'package:finai/features/assistant/domain/assistant_models.dart';
import 'package:finai/features/tasks/domain/entities/task_query.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

AssistantRequest question() => AssistantRequest(
  text: 'Tổng chi hôm nay?',
  query: TaskQuery(
    start: DateTime.utc(2026, 12, 9),
    end: DateTime.utc(2026, 12, 10),
  ),
);

void main() {
  final base = Uri.parse('http://127.0.0.1:3313/api');

  test('uses the Gemini provider name returned by the backend', () async {
    final service = RemoteAssistantService(
      baseUrl: base,
      client: MockClient(
        (_) async => http.Response('{"enabled":true,"provider":"gemini"}', 200),
      ),
    );
    expect(await service.provider(), 'Gemini');
  });

  test(
    'reads backend mode and emits a remote reply through the chat events',
    () async {
      final service = RemoteAssistantService(
        baseUrl: base,
        client: MockClient((request) async {
          if (request.method == 'GET') {
            expect(request.url.path, '/api/assistant/status');
            return http.Response('{"enabled":true}', 200);
          }
          expect(request.url.path, '/api/assistant/reply');
          expect(request.headers.containsKey('Authorization'), isFalse);
          expect(jsonDecode(request.body)['text'], 'Tổng chi hôm nay?');
          return http.Response.bytes(
            utf8.encode('{"text":"Đã chi 87.500 ₫."}'),
            200,
          );
        }),
      );
      expect(await service.provider(), 'OpenAI');
      final events = await service.reply(question()).toList();
      expect((events.first as AssistantText).text, 'Đã chi 87.500 ₫.');
      expect(events.last, isA<AssistantDone>());
    },
  );

  test('returns a failure on upstream outage', () async {
    final service = RemoteAssistantService(
      baseUrl: base,
      client: MockClient((_) async => http.Response('{}', 503)),
    );
    final events = await service.reply(question()).toList();
    expect(events.single, isA<AssistantError>());
  });

  test('cancelling chat aborts the pending HTTP request', () async {
    final started = Completer<void>();
    final aborted = Completer<void>();
    final service = RemoteAssistantService(
      baseUrl: base,
      client: MockClient.streaming((request, _) async {
        final pending = request as http.AbortableRequest;
        started.complete();
        await pending.abortTrigger;
        aborted.complete();
        throw http.RequestAbortedException(request.url);
      }),
    );
    final subscription = service
        .reply(question())
        .listen((_) => fail('Received after cancel'));
    await started.future;
    await subscription.cancel();
    await aborted.future;
  });
}
