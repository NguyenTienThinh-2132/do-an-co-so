import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/types/result.dart';
import '../../../core/utils/money_format.dart';
import '../../dashboard/domain/dashboard_repository.dart';
import '../../dashboard/presentation/widgets/dashboard_cards.dart';
import '../application/bank_drafts.dart';
import '../application/native_inbox_consumer.dart';
import 'bank_draft_editor.dart';
import '../../receipts/application/expense_capture.dart';
import '../../tasks/domain/ports/task_reminder_port.dart';
import '../../jars/domain/jar_repository.dart';
import '../domain/bank_category.dart';
import '../domain/native_event.dart';
import 'bank_notice_card.dart';
import '../domain/native_inbox_port.dart';

/// Nội dung thông báo mặc định được ẩn.
class NativeInboxPage extends StatefulWidget {
  const NativeInboxPage({
    super.key,
    required this.port,
    required this.permissions,
    this.drafts,
    this.consumer,
    this.reviewExpense,
  });
  final NativeInboxPort? port;
  final TaskReminderPort? permissions;
  final BankDrafts? drafts;
  final NativeInboxConsumer? consumer;
  final Future<void> Function(BuildContext, BankExpense)? reviewExpense;
  @override
  State<NativeInboxPage> createState() => _NativeInboxPageState();
}

class _NativeInboxPageState extends State<NativeInboxPage>
    with WidgetsBindingObserver {
  StreamSubscription<NativeEvent>? _subscription;
  List<NativeEvent> _events = [];
  List<Map<String, Object?>> _drafts = [];
  bool _savingDraft = false;
  bool _loading = false;
  bool _dirty = false;
  bool _access = false;
  bool _notify = false;
  bool _exact = false;
  bool _show = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.consumer?.addListener(_changed);
    if (widget.port != null) {
      _subscription = widget.port!.watchIncoming().listen(
        (_) => _refresh(),
        onError: (Object _) {
          if (mounted) {
            setState(() => _error = 'Chưa nhận được sự kiện trực tiếp.');
          }
        },
      );
      unawaited(_refresh());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  void _changed() => unawaited(_refresh());

  Future<void> _editDraft(Map<String, Object?> draft) async {
    final edited = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => BankDraftEditor(draft: draft),
    );
    if (edited != null && mounted) {
      await _changeDraft(() => widget.drafts!.change(edited));
    }
  }

  Future<void> _changeDraft(Future<void> Function() action) async {
    if (_savingDraft) return;
    setState(() => _savingDraft = true);
    String? error;
    try {
      await action();
    } on FinanceRuleException catch (failure) {
      error = failure.message;
    } on FormatException catch (failure) {
      error = failure.message;
    } catch (_) {
      error = 'Chưa hoàn tất thao tác. Hãy kiểm tra bản nháp và thử lại.';
    } finally {
      if (mounted) {
        await _refresh();
        if (mounted) {
          setState(() {
            _savingDraft = false;
            if (error != null) _error = error;
          });
        }
      }
    }
  }

  String _categoryLine(Map<String, Object?> draft) {
    final category = bankDraftCategory(draft);
    final name = categoryAppearance(category).$3;
    if (draft['categoryAuto'] == false) return 'Danh mục: $name';
    return category == FinanceCategory.other
        ? 'Chưa rõ danh mục. Chạm Xem và sửa để chọn.'
        : 'Tự phân loại: $name';
  }

  Widget _draftCard(Map<String, Object?> draft) {
    final income = draft['direction'] == 'income';
    final saving = draft['state'] == 'saving';
    final canConfirm = widget.drafts?.canRecord(draft) ?? false;
    return Card(
      child: ListTile(
        title: Text(income ? 'Bản nháp thu' : 'Bản nháp chi'),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_show)
              Text('${draft['title']} · ${formatVnd(draft['amount'] as int)}'),
            if (!income) Text(_categoryLine(draft)),
            const Text(
              'Nguồn nhận diện theo tên ứng dụng. Hãy đối chiếu trước khi lưu.',
            ),
            if (!canConfirm) const Text('Chưa kết nối sổ để ghi khoản này.'),
            if (saving) const Text('Đang chờ kết quả xác nhận.'),
            Wrap(
              children: [
                TextButton(
                  onPressed: _savingDraft ? null : () => _editDraft(draft),
                  child: Text(saving ? 'Xem bản nháp' : 'Xem và sửa'),
                ),
                if (!saving)
                  TextButton(
                    onPressed: _savingDraft
                        ? null
                        : () => _changeDraft(
                            () => widget.drafts!.skip(draft['key'] as String),
                          ),
                    child: const Text('Bỏ qua'),
                  ),
                if (canConfirm &&
                    !income &&
                    _show &&
                    !saving &&
                    widget.reviewExpense != null)
                  FilledButton(
                    onPressed: _savingDraft
                        ? null
                        : () => _changeDraft(
                            () => widget.reviewExpense!(
                              context,
                              BankExpense.fromDraft(draft)!,
                            ),
                          ),
                    child: const Text('Đối soát khoản chi'),
                  )
                else if (canConfirm && _show)
                  FilledButton(
                    onPressed: _savingDraft
                        ? null
                        : () => _changeDraft(
                            () =>
                                widget.drafts!.confirm(draft['key'] as String),
                          ),
                    child: Text(saving ? 'Thử lưu lại' : 'Xác nhận lưu'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _refresh() async {
    if (widget.port == null || !mounted) return;
    if (_loading) {
      _dirty = true;
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      do {
        _dirty = false;
        final access = await widget.port!.isAccessGranted();
        final events = await widget.port!.getPending();
        final notify = await widget.permissions?.canNotify();
        final exact = await widget.permissions?.canScheduleExact();
        final drafts = await widget.drafts?.store.list();
        if (!mounted) return;
        setState(() {
          _drafts = drafts ?? [];
          _access = access is Success<bool> && access.value;
          _notify = notify is Success<bool> && notify.value;
          _exact = exact is Success<bool> && exact.value;
          if (events case Success<List<NativeEvent>>(:final value)) {
            _events = value;
          } else {
            _error = 'Không đọc được thông báo. Hãy thử lại.';
          }
        });
      } while (_dirty && mounted);
    } catch (_) {
      if (mounted) setState(() => _error = 'Chưa kết nối được Native.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _ack(List<String> ids) async {
    if (widget.port == null || _loading) return;
    setState(() => _loading = true);
    try {
      final result = await widget.port!.acknowledge(ids);
      if (!mounted) return;
      setState(() => _loading = false);
      if (result is Failure<void>) {
        setState(() => _error = 'Chưa xác nhận được. Sự kiện vẫn được giữ.');
        return;
      }
      await _refresh();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Chưa xác nhận được. Sự kiện vẫn được giữ.';
        });
      }
    }
  }

  Future<void> _review(BankExpense expense) async {
    if (_loading || widget.reviewExpense == null) return;
    await widget.reviewExpense!(context, expense);
    if (mounted) await _refresh();
  }

  bool _canAcknowledgeWithoutReconciliation(NativeEvent event) =>
      widget.drafts != null ||
      widget.reviewExpense == null ||
      BankExpense.fromEvent(event) == null;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.consumer?.removeListener(_changed);
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF6F7FB),
    appBar: AppBar(title: const Text('Thông báo ngân hàng')),
    body: widget.port == null
        ? const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Màn này cần Android. Web chỉ xem giao diện Tasks và chat mô phỏng.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_loading) const LinearProgressIndicator(),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              TextButton.icon(
                onPressed: _loading
                    ? null
                    : () async {
                        await widget.consumer?.recover();
                        await _refresh();
                      },
                icon: const Icon(Icons.refresh),
                label: const Text('Đọc lại thông báo'),
              ),
              SwitchListTile(
                value: _show,
                onChanged: (value) => setState(() => _show = value),
                title: const Text('Hiện nội dung trên thiết bị này'),
                subtitle: const Text('Mặc định ẩn nội dung nhạy cảm.'),
              ),
              for (final draft in _drafts) _draftCard(draft),
              if (widget.consumer?.failure case final failure?)
                Text(failure.message),
              Text(
                'Sự kiện chưa xác nhận: COUNT (tối đa 200 mỗi lượt)'
                    .replaceFirst('COUNT', _events.length.toString()),
              ),
              if (_events.isEmpty && !_loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('Chưa có sự kiện.', textAlign: TextAlign.center),
                ),
              for (final event in _events)
                if (event.kind == 'bankNotification')
                  BankNoticeCard(
                    event: event,
                    showContent: _show,
                    onAcknowledge:
                        _loading || !_canAcknowledgeWithoutReconciliation(event)
                        ? null
                        : () => _ack([event.id]),
                    onReviewExpense:
                        !_loading &&
                            widget.drafts == null &&
                            widget.reviewExpense != null &&
                            BankExpense.fromEvent(event) != null
                        ? () => _review(BankExpense.fromEvent(event)!)
                        : null,
                  )
                else
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            event.kind,
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(event.data['packageName'] as String? ?? 'FinAI'),
                          Text(event.receivedAt.toLocal().toString()),
                          Text(
                            _show
                                ? (event.data['title'] as String? ?? '')
                                : 'Nội dung đã ẩn',
                          ),
                          if (_show) Text(event.data['text'] as String? ?? ''),
                          TextButton(
                            onPressed: _loading ? null : () => _ack([event.id]),
                            child: const Text('Xác nhận đã nhận'),
                          ),
                        ],
                      ),
                    ),
                  ),
              const SizedBox(height: 20),
              Card(
                child: ExpansionTile(
                  leading: const Icon(
                    Icons.admin_panel_settings_outlined,
                    color: Color(0xFF7C3AED),
                  ),
                  title: const Text('Quyền truy cập'),
                  subtitle: Text(
                    _access && _notify && _exact
                        ? 'Đã cấp đủ quyền'
                        : 'Một số quyền chưa được cấp',
                  ),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _access
                          ? 'Đã cấp quyền đọc thông báo'
                          : 'Chưa cấp quyền đọc thông báo',
                    ),
                    Text(
                      _notify
                          ? 'Được phép hiện thông báo'
                          : 'Chưa được hiện thông báo',
                    ),
                    Text(
                      _exact
                          ? 'Được đặt nhắc chính xác'
                          : 'Chưa có quyền nhắc chính xác',
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Nhận thông báo FinAI và app có tên khớp danh mục ngân hàng. Tên app chưa xác minh nguồn chính chủ. Bỏ OTP/quảng cáo theo quy tắc; không tự tạo giao dịch.',
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: () async {
                            await widget.port!.openAccessSettings();
                          },
                          child: const Text('Cấp quyền đọc thông báo'),
                        ),
                        TextButton(
                          onPressed: () async {
                            await widget.permissions?.requestNotifications();
                            await _refresh();
                          },
                          child: const Text('Quyền thông báo'),
                        ),
                        TextButton(
                          onPressed: () async {
                            await widget.permissions?.openExactAlarmSettings();
                          },
                          child: const Text('Quyền nhắc chính xác'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
  );
}
