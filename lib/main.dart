import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'app/integration/finance_bindings.dart';
import 'dev/main_tasks_day_demo.dart';
import 'features/assistant/data/remote_assistant_service.dart';
import 'features/finance/data/fallback_finance_repository.dart';
import 'features/finance/data/remote_finance_repository.dart';
import 'features/receipts/data/receipt_scanner.dart';

void main() => runApp(const FinAiApp());

class FinAiApp extends StatefulWidget {
  const FinAiApp({super.key});
  @override
  State<FinAiApp> createState() => _FinAiAppState();
}

class _FinAiAppState extends State<FinAiApp> with WidgetsBindingObserver {
  late final http.Client _client;
  late final RemoteFinanceRepository _remote;
  late final RemoteAssistantService _assistant;
  late final FallbackFinanceRepository _finance;
  late final AndroidReceiptScanner? _receiptScanner;
  @override
  void initState() {
    super.initState();
    _client = http.Client();
    const url = String.fromEnvironment(
      'TASKS_API_BASE_URL',
      defaultValue: 'http://127.0.0.1:3000',
    );
    final baseUrl = Uri.parse(url);
    _remote = RemoteFinanceRepository(client: _client, baseUrl: baseUrl);
    _assistant = RemoteAssistantService(client: _client, baseUrl: baseUrl);
    _finance = FallbackFinanceRepository(remote: _remote);
    _receiptScanner = AndroidReceiptScanner.supported
        ? AndroidReceiptScanner()
        : null;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _remote.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_remote.dispose());
    _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TasksDemoApp(
    assistant: _assistant,
    scanImage: _receiptScanner?.scan,
    finance: FinanceBindings(
      dashboardReader: _finance,
      authoritativeReader: _remote,
      planning: _remote,
      expenseWriter: _finance,
      jars: _finance,
      receiptScanner: _receiptScanner,
      reconciler: _remote,
      editor: _remote,
    ),
  );
}
