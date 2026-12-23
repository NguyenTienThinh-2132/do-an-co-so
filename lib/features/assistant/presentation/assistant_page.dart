import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../receipts/application/receipt_review.dart';
import '../../receipts/data/receipt_scanner.dart';
import '../../receipts/presentation/receipt_review_card.dart';
import '../application/assistant_controller.dart';
import '../domain/assistant_models.dart';

/// Giao diện chat mô phỏng với dữ liệu chỉ đọc.
class AssistantPage extends StatefulWidget {
  const AssistantPage({
    super.key,
    required this.controller,
    this.recognizeSpeech,
    this.scanImage,
    this.reviewExpense,
    this.voiceEnabled = false,
    this.simulated = true,
    this.providerName = 'AI',
    this.modeLabel,
    this.switchLabel,
    this.onSwitch,
  });
  final Future<String?> Function()? recognizeSpeech;
  final Future<ScannedReceipt?> Function(ReceiptImageSource)? scanImage;
  final Future<void> Function(BuildContext, ReceiptReview)? reviewExpense;
  final AssistantController controller;
  final bool voiceEnabled;
  final bool simulated;
  final String providerName;

  /// Tên chế độ đang dùng, thay cho nhãn mô phỏng. [onSwitch] đổi sang nguồn khác.
  final String? modeLabel, switchLabel;
  final VoidCallback? onSwitch;
  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage>
    with WidgetsBindingObserver {
  static const _voice = MethodChannel('finai/voice');
  int _epoch = 0;
  String? _phase;
  String _draft = '';
  int _retries = 0;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _endVoice();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled && _phase != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !TickerMode.valuesOf(context).enabled) _endVoice();
      });
    }
  }

  void _endVoice() {
    if (_phase == null) return;
    _epoch++;
    _voice.setMethodCallHandler(null);
    _voice.invokeMethod<void>('stop').catchError((Object _) {});
    final cancel = _phase == 'Đang trả lời';
    _phase = null;
    if (cancel) widget.controller.cancel();
    if (mounted) setState(() {});
  }

  void _voiceError(Object error) {
    _endVoice();
    _showInputMessage(switch (error) {
      PlatformException(code: 'denied') =>
        'Hãy cấp quyền micro trong Cài đặt Android.',
      PlatformException(code: 'tts') =>
        'Không đọc được tiếng Việt. Kiểm tra dịch vụ đọc.',
      PlatformException(code: 'network') =>
        'Mất kết nối nhận dạng. Hãy thử lại.',
      PlatformException(code: 'language') => 'Máy chưa có nhận dạng tiếng Việt. Hãy tải tiếng Việt cho dịch vụ giọng nói của Google.',
      PlatformException(:final message?) =>
        'Micro chưa nghe được (mã $message). Hãy thử lại hoặc nhập bằng bàn phím.',
      _ => 'Không thể nhận dạng tiếng Việt. Bạn có thể nhập bằng bàn phím.',
    });
  }

  /// Nghe một câu rồi gửi luôn. [followUp] là lượt tự nghe tiếp sau câu trả lời,
  /// im lặng thì tự tắt micro.
  Future<void> _listen({bool followUp = false}) async {
    final token = ++_epoch;
    _draft = _input.text;
    setState(() => _phase = 'Đang nghe');
    _voice.setMethodCallHandler((call) async {
      if (token != _epoch || call.method != 'partial') return;
      final heard = call.arguments as String;
      if (heard.isNotEmpty) _input.text = '$_draft $heard'.trim();
    });
    try {
      final heard = await _voice
          .invokeMethod<String>('listen')
          .timeout(const Duration(seconds: 60));
      if (token != _epoch) return;
      _retries = 0;
      final text = heard?.trim() ?? '';
      if (text.isEmpty) {
        final silent = _input.text == _draft;
        _endVoice();
        if (silent && !followUp) {
          _showInputMessage('Chưa nghe thấy gì. Chạm micro để nói lại.');
        }
        return;
      }
      _input.text = '$_draft $text'.trim();
      _epoch++;
      setState(() => _phase = 'Đang trả lời');
      if (!widget.controller.send(_input.text, scenario: _scenario)) {
        _endVoice();
      }
    } catch (error) {
      if (token != _epoch) return;
      // Dịch vụ giọng nói hay bận khi mở lại micro liên tục, thử lại vài lần.
      if (error is PlatformException && error.code == 'retry' && _retries < 3) {
        _retries++;
        await Future<void>.delayed(const Duration(seconds: 1));
        if (token == _epoch) _listen(followUp: followUp);
        return;
      }
      _voiceError(error);
    }
  }

  Future<void> _readAnswer(String answer) async {
    final token = ++_epoch;
    setState(() => _phase = 'Đang đọc');
    _input.clear();
    try {
      await _voice
          .invokeMethod<void>('speak', answer)
          .timeout(const Duration(minutes: 3));
      if (token == _epoch) _listen(followUp: true);
    } catch (error) {
      if (token == _epoch) _voiceError(error);
    }
  }

  final _input = TextEditingController();
  final _scroll = ScrollController();
  AssistantScenario _scenario = AssistantScenario.success;
  bool _dictating = false;
  bool _readingImage = false;
  ReceiptReview? _receipt;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _input.addListener(_onInput);
    widget.controller.addListener(_onChat);
  }

  void _onInput() {
    if (mounted) setState(() {});
  }

  void _onChat() {
    final chat = widget.controller;
    if (_phase == 'Đang trả lời' && !chat.replying) {
      if (chat.failure != null ||
          chat.messages.last.role != ChatRole.assistant) {
        _endVoice();
      } else {
        _readAnswer(chat.messages.last.text);
      }
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _dictate() async {
    final recognize = widget.recognizeSpeech;
    if (_dictating || _readingImage || recognize == null) return;
    setState(() => _dictating = true);
    try {
      final spoken = (await recognize())?.trim();
      if (!mounted || spoken == null || spoken.isEmpty) return;
      _appendInput(spoken, separator: ' ');
    } on PlatformException catch (error) {
      _showInputMessage(switch (error.code) {
        'microphoneDenied' =>
          'Chưa cấp quyền micro. Bạn có thể cấp quyền trong Cài đặt Android.',
        'speechUnavailable' => 'Thiết bị chưa có dịch vụ nhận dạng giọng nói.',
        _ => 'Chưa nhận dạng được giọng nói. Hãy thử lại.',
      });
    } catch (_) {
      _showInputMessage('Chưa nhận dạng được giọng nói. Hãy thử lại.');
    } finally {
      if (mounted) setState(() => _dictating = false);
    }
  }

  Future<void> _readImage() async {
    final scanImage = widget.scanImage;
    if (_readingImage || _dictating || scanImage == null) return;
    final source = await showModalBottomSheet<ReceiptImageSource>(
      context: context,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Chụp ảnh'),
              onTap: () => Navigator.pop(context, ReceiptImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Chọn ảnh từ thư viện'),
              onTap: () => Navigator.pop(context, ReceiptImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (!mounted || source == null) return;
    setState(() => _readingImage = true);
    try {
      final scan = await scanImage(source);
      if (!mounted || scan == null) return;
      final text = scan.rawText.trim();
      if (text.isEmpty) {
        _showInputMessage('Không tìm thấy chữ trong ảnh. Hãy thử ảnh rõ hơn.');
        return;
      }
      final reading = scan.reading;
      if (reading.printedTotal != null ||
          reading.paidAmount != null ||
          reading.hasForeignCurrency ||
          reading.amountConflicts.isNotEmpty ||
          reading.suggestedDate != null && reading.suggestedMerchant != null) {
        setState(() => _receipt = ReceiptReview.fromScan(scan));
        _onChat();
      } else {
        _appendInput(text, separator: '\n');
      }
    } on PlatformException catch (error) {
      _showInputMessage(switch (error.code) {
        'camera_access_denied' || 'photo_access_denied' => 'Chưa cấp quyền camera hoặc ảnh. Bạn có thể cấp quyền trong Cài đặt Android.',
        'no_available_camera' => 'Thiết bị chưa có camera khả dụng.',
        _ => 'Chưa đọc được ảnh. Hãy thử ảnh khác.',
      });
    } catch (_) {
      _showInputMessage('Chưa đọc được ảnh. Hãy thử ảnh khác.');
    } finally {
      if (mounted) setState(() => _readingImage = false);
    }
  }

  void _appendInput(String value, {required String separator}) {
    final existing = _input.text.trimRight();
    final text = existing.isEmpty ? value : '$existing$separator$value';
    _input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _showInputMessage(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _send([String? suggestion]) {
    if (_readingImage) return;
    if (_phase != null) _endVoice();
    if (widget.controller.send(
      suggestion ?? _input.text,
      scenario: _scenario,
    )) {
      _input.clear();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onChat);
    if (_phase != null) {
      _epoch++;
      _voice.setMethodCallHandler(null);
      _voice.invokeMethod<void>('stop').catchError((Object _) {});
    }
    _input.removeListener(_onInput);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final controller = widget.controller;
      return Scaffold(
        backgroundColor: const Color(0xFFF8F7FD),
        appBar: AppBar(
          backgroundColor: const Color(0xFFF8F7FD),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Trợ lý FinAI',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              Text(
                widget.modeLabel ??
                    (widget.simulated
                        ? 'Chế độ mô phỏng'
                        : '${widget.providerName} qua FinAI'),
                style: const TextStyle(fontSize: 12, color: Color(0xFF630ED4)),
              ),
            ],
          ),
          actions: [
            if (widget.onSwitch != null)
              PopupMenuButton<void>(
                tooltip: 'Đổi AI',
                enabled: !controller.replying && !controller.acting,
                itemBuilder: (_) => [
                  PopupMenuItem<void>(
                    onTap: widget.onSwitch,
                    child: Text(widget.switchLabel ?? 'Đổi AI'),
                  ),
                ],
              ),
            if (widget.simulated && widget.modeLabel == null)
              PopupMenuButton<AssistantScenario>(
                tooltip: 'Kịch bản mẫu',
                initialValue: _scenario,
                onSelected: controller.replying
                    ? null
                    : (value) => setState(() => _scenario = value),
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: AssistantScenario.success,
                    child: Text('Bình thường'),
                  ),
                  PopupMenuItem(
                    value: AssistantScenario.slow,
                    child: Text('Chậm'),
                  ),
                  PopupMenuItem(
                    value: AssistantScenario.error,
                    child: Text('Lỗi thử nghiệm'),
                  ),
                ],
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (_phase != null)
                TextButton.icon(
                  onPressed: _endVoice,
                  icon: const Icon(Icons.stop),
                  label: Text('$_phase · Dừng'),
                ),
              Expanded(
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (controller.messages.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 32),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.auto_awesome,
                              size: 44,
                              color: Color(0xFF630ED4),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Bạn muốn hỏi FinAI điều gì?',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 20,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              widget.modeLabel == null
                                  ? 'Hỏi về công việc, tổng chi hoặc số dư.'
                                  : 'Thử nói “nay xài nhiêu”, “trà sữa 45k” hoặc “nhắc mai 8h nộp bài”.',
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    for (final message in controller.messages)
                      Align(
                        alignment: message.role == ChatRole.user
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 480),
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: message.role == ChatRole.user
                                ? const Color(0xFF630ED4)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: SelectableText(
                            message.text,
                            style: TextStyle(
                              color: message.role == ChatRole.user
                                  ? Colors.white
                                  : const Color(0xFF181445),
                            ),
                          ),
                        ),
                      ),
                    if (controller.action case final action?)
                      _ActionCard(controller: controller, action: action),
                    if (_receipt case final receipt?)
                      ReceiptReviewCard(
                        review: receipt,
                        onChanged: (edited) =>
                            setState(() => _receipt = edited),
                        onDismiss: () => setState(() => _receipt = null),
                        onInsertText: (text) =>
                            _appendInput(text, separator: '\n'),
                        onCreateExpense: widget.reviewExpense == null
                            ? null
                            : () => widget.reviewExpense!(context, receipt),
                      ),
                    if (controller.replying)
                      Row(
                        children: [
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(child: Text('Đang trả lời…')),
                          TextButton(
                            onPressed: _phase == null
                                ? controller.cancel
                                : _endVoice,
                            child: const Text('Dừng'),
                          ),
                        ],
                      ),
                    if (controller.failure != null)
                      Card(
                        color: const Color(0xFFFFDAD6),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            children: [
                              Text(
                                widget.simulated && widget.modeLabel == null
                                    ? 'Chưa trả lời được. Bạn có thể thử lại.'
                                    : controller.failure!.message,
                              ),
                              TextButton(
                                onPressed: controller.retry,
                                child: const Text('Thử lại'),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    for (final text in [
                      'Việc trong khoảng này',
                      'Việc ưu tiên cao',
                      'Tiến độ',
                      if (widget.modeLabel != null) ...[
                        'Nay xài bao nhiêu',
                        'Số dư',
                        'Các hũ',
                      ],
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          label: Text(text),
                          onPressed: controller.replying
                              ? null
                              : () => _send(text),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    if (widget.scanImage != null && _phase == null)
                      IconButton(
                        tooltip: _readingImage
                            ? 'Đang đọc ảnh'
                            : 'Đọc chữ từ ảnh',
                        onPressed:
                            controller.replying || _dictating || _readingImage
                            ? null
                            : _readImage,
                        icon: _readingImage
                            ? const SizedBox.square(
                                dimension: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.add_photo_alternate_outlined),
                      ),
                    Expanded(
                      child: TextField(
                        key: const Key('assistant-input'),
                        controller: _input,
                        readOnly: _phase != null,
                        enabled: !controller.replying,
                        minLines: 1,
                        maxLines: 4,
                        onSubmitted: (_) => _send(),
                        decoration: InputDecoration(
                          hintText: 'Nhập câu hỏi…',
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    if (widget.recognizeSpeech != null && _phase == null)
                      IconButton(
                        tooltip: 'Nhập bằng giọng nói',
                        onPressed:
                            controller.replying || _dictating || _readingImage
                            ? null
                            : widget.voiceEnabled
                            ? () {
                                _retries = 0;
                                _listen();
                              }
                            : _dictate,
                        icon: const Icon(Icons.mic_none),
                      ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: const Key('assistant-send'),
                      tooltip: 'Gửi',
                      onPressed:
                          controller.replying ||
                              _phase != null ||
                              _readingImage ||
                              _input.text.trim().isEmpty
                          ? null
                          : () => _send(),
                      icon: const Icon(Icons.arrow_upward),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.controller, required this.action});
  final AssistantController controller;
  final AssistantAction action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (controller.actionError case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: controller.acting ? null : controller.confirmAction,
              child: Text(controller.acting ? 'Đang lưu...' : action.label),
            ),
            TextButton(
              onPressed: controller.acting ? null : controller.dismissAction,
              child: const Text('Thôi'),
            ),
          ],
        ),
      ],
    ),
  );
}
