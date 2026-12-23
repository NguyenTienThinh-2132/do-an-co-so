import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../features/receipts/data/receipt_scanner.dart';

void main() {
  runApp(
    MaterialApp(
      home: kDebugMode && AndroidReceiptScanner.supported
          ? const _ReceiptDebugPage()
          : const Scaffold(
              body: Center(child: Text('Chỉ dùng khi debug Android.')),
            ),
    ),
  );
}

class _ReceiptDebugPage extends StatefulWidget {
  const _ReceiptDebugPage();

  @override
  State<_ReceiptDebugPage> createState() => _ReceiptDebugPageState();
}

class _ReceiptDebugPageState extends State<_ReceiptDebugPage> {
  final _scanner = AndroidReceiptScanner(recoverPicker: false);
  String? _report;
  bool _busy = false;

  Future<void> _inspect(ReceiptImageSource source) async {
    setState(() => _busy = true);
    try {
      final result = await _scanner.inspect(source);
      if (mounted && result != null) {
        setState(
          () => _report = const JsonEncoder.withIndent('  ').convert(result),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không đọc được ảnh. Hãy chọn ảnh khác.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Chẩn đoán OCR hóa đơn')),
    body: SafeArea(
      child: Column(
        children: [
          Wrap(
            children: [
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _inspect(ReceiptImageSource.gallery),
                child: const Text('Chọn ảnh'),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _inspect(ReceiptImageSource.camera),
                child: const Text('Chụp ảnh'),
              ),
              TextButton(
                onPressed: _busy || _report == null
                    ? null
                    : () => Clipboard.setData(ClipboardData(text: _report!)),
                child: const Text('Sao chép JSON'),
              ),
              TextButton(
                onPressed: _busy || _report == null
                    ? null
                    : () => setState(() => _report = null),
                child: const Text('Xóa kết quả'),
              ),
            ],
          ),
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: SelectableText(
                _report ?? 'Chọn ảnh để xem kết quả OCR cục bộ.',
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
