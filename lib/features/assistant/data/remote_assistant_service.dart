import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../core/types/app_failure.dart';
import '../domain/assistant_models.dart';

class RemoteAssistantService implements AssistantService {
  const RemoteAssistantService({required this.client, required this.baseUrl});

  final http.Client client;
  final Uri baseUrl;

  Uri _uri(String action) => baseUrl.replace(
    pathSegments: [
      ...baseUrl.pathSegments.where((segment) => segment.isNotEmpty),
      'assistant',
      action,
    ],
  );

  Future<String?> provider() async {
    final response = await client
        .get(_uri('status'))
        .timeout(const Duration(seconds: 3));
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) throw const FormatException();
    final status = jsonDecode(utf8.decode(response.bodyBytes));
    if (status case {'enabled': final bool enabled}) {
      if (!enabled) return null;
      return status['provider'] == 'gemini' ? 'Gemini' : 'OpenAI';
    }
    throw const FormatException();
  }

  @override
  Stream<AssistantEvent> reply(AssistantRequest request) {
    final abort = Completer<void>();
    late final StreamController<AssistantEvent> events;
    events = StreamController(
      onListen: () => unawaited(_send(request, events, abort)),
      onCancel: () {
        if (!abort.isCompleted) abort.complete();
      },
    );
    return events.stream;
  }

  Future<void> _send(
    AssistantRequest request,
    StreamController<AssistantEvent> events,
    Completer<void> abort,
  ) async {
    try {
      final message =
          http.AbortableRequest(
              'POST',
              _uri('reply'),
              abortTrigger: abort.future,
            )
            ..headers['Content-Type'] = 'application/json; charset=utf-8'
            ..bodyBytes = utf8.encode(
              jsonEncode({
                'text': request.text,
                'query': {
                  'start': request.query.start.toIso8601String(),
                  'end': request.query.end.toIso8601String(),
                  'status': request.query.status?.name,
                  'priority': request.query.priority?.name,
                  'searchText': request.query.searchText,
                },
                'history': [
                  for (final item in request.history)
                    {'role': item.role.name, 'text': item.text},
                ],
              }),
            );
      final response = await client
          .send(message)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 30));
      if (abort.isCompleted) return;
      if (response.statusCode == 400) {
        events.add(
          const AssistantError(
            AppFailure(
              code: AppFailureCode.validation,
              message: 'Kiểm tra độ dài tin nhắn và khoảng ngày đang chọn.',
            ),
          ),
        );
        return;
      }
      if (response.statusCode != 200) throw const FormatException();
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (body case {'text': final String text} when text.trim().isNotEmpty) {
        events
          ..add(AssistantText(text))
          ..add(const AssistantDone());
      } else {
        throw const FormatException();
      }
    } catch (_) {
      if (!abort.isCompleted) {
        events.add(
          const AssistantError(
            AppFailure(
              code: AppFailureCode.unavailable,
              message: 'Chưa kết nối được Trợ lý AI. Hãy thử lại.',
            ),
          ),
        );
      }
    } finally {
      if (!abort.isCompleted) abort.complete();
      unawaited(events.close());
    }
  }
}
