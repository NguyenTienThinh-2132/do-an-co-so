import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../core/utils/money_format.dart';
import '../../../../core/utils/request_id.dart';
import '../../domain/dashboard_repository.dart';
import '../../../jars/domain/jar_repository.dart';
import '../../../receipts/application/expense_capture.dart';
import '../../../receipts/application/receipt_review.dart';
import '../../../receipts/data/receipt_scanner.dart';
import '../../../receipts/domain/expense_reconciliation.dart';
import '../../../receipts/domain/receipt_parser.dart';
import '../../../receipts/presentation/expense_review_dialog.dart';
import 'dashboard_cards.dart';

class ExpenseSheet extends StatefulWidget {
  const ExpenseSheet({
    super.key,
    required this.onSave,
    required this.date,
    required this.isDemo,
    required this.loadSources,
    this.isPersistent = false,
    this.capture,
    this.bankExpense,
    this.receiptReview,
    this.onReconciled,
  });
  final Future<void> Function(ExpenseDraft) onSave;
  final DateTime date;
  final bool isDemo;
  final bool isPersistent;
  final Future<List<ExpenseSource>> Function() loadSources;
  final ExpenseCapture? capture;
  final BankExpense? bankExpense;
  final ReceiptReview? receiptReview;
  final ValueChanged<ExpenseReconcileResult>? onReconciled;

  @override
  State<ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends State<ExpenseSheet> {
  static const _unallocated = 'unallocated';
  final _requestId = newRequestId();
  late DateTime _occurredAt;
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  FinanceCategory _category = FinanceCategory.food;
  bool _saving = false;
  bool _scanning = false;
  bool _dayConfirmed = true;
  bool _timeConfirmed = true;
  bool _receiptTimeKnown = false;
  ReceiptDateSource _receiptDateSource = ReceiptDateSource.document;
  bool _titleFromReceipt = false;
  bool _amountEdited = false;
  bool _dayEdited = false;
  bool _timeEdited = false;
  bool get _dateEdited => _dayEdited || _timeEdited;
  String? _scanError;
  ScannedReceipt? _receipt;
  ExpenseReconcileCommand? _retryCommand;
  BankExpense? _retryBank;
  bool get _sourced => _receipt != null || widget.bankExpense != null;
  bool get _locked => _saving || _scanning || _retryCommand != null;
  String? _error;
  String? _sourceError;
  bool _loadingSources = false;
  Map<String, ExpenseSource>? _sources;
  String? _sourceId;
  @override
  void initState() {
    super.initState();
    _occurredAt = widget.date;
    final bank = widget.bankExpense;
    if (bank != null) {
      _setBankDraft(bank);
    } else if (widget.receiptReview case final review?) {
      _receipt = review.scan;
      _title.text = review.merchant;
      _amount.text = review.paid?.toString() ?? '';
      _amountEdited = review.paid != review.scan.reading.paidAmount;
      _prefillReceiptDate(review.date);
    } else if (widget.capture?.scanner case final scanner?) {
      unawaited(_recoverScan(scanner));
    }
    _loadSources();
  }

  void _setBankDraft(BankExpense bank) {
    _title.text = bank.title.characters.take(80).toString();
    _amount.text = bank.amount.toString();
    _category = bank.category;
    _note.text = bank.note ?? '';
    _dayConfirmed = bank.occurredAt != null && !bank.estimatedDate;
    _timeConfirmed = _dayConfirmed;
    _occurredAt = bank.occurredAt ?? widget.date;
  }

  Future<void> _recoverScan(ReceiptScanner scanner) =>
      _readReceipt(scanner.takeRecovered);

  Future<void> _selectReceiptImage() async {
    final scanner = widget.capture?.scanner;
    if (_locked || scanner == null) return;
    final source = await showModalBottomSheet<ReceiptImageSource>(
      context: context,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Chụp hóa đơn'),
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
    if (source != null && mounted) {
      await _readReceipt(() => scanner.scan(source));
    }
  }

  Future<void> _readReceipt(Future<ScannedReceipt?> Function() read) async {
    if (_locked) return;
    setState(() {
      _scanning = true;
      _scanError = null;
    });
    try {
      final scan = await read();
      if (!mounted || scan == null) return;
      setState(() {
        _receipt = scan;
        _receiptTimeKnown = false;
        final reading = scan.reading;
        if (!_amountEdited) {
          _amount.text = reading.suggestedAmount?.value.toString() ?? '';
        }
        if (_titleFromReceipt || _title.text.trim().isEmpty) {
          final seller = reading.suggestedMerchant?.value;
          _title.text = seller ?? '';
          _titleFromReceipt = seller != null;
        }
        _prefillReceiptDate(reading.suggestedDate?.value);
      });
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              _scanError = 'Chưa đọc được ảnh. Hãy thử chụp lại hoặc nhập tay.',
        );
      }
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _prefillReceiptDate(ReceiptDate? date) {
    final previous = vietnamWallClock(_occurredAt);
    final day = _dayEdited ? previous : date?.wallClock ?? previous;
    final time = _timeEdited ? previous : date?.wallClock ?? previous;
    _occurredAt = fromVietnamWallClock(
      DateTime.utc(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
        time.second,
      ),
    );
    _dayConfirmed = _dayEdited || date != null;
    _timeConfirmed = _timeEdited || date?.hasTime == true;
    _receiptTimeKnown = !_dayEdited && !_timeEdited && date?.hasTime == true;
    if (!_dayEdited) {
      _receiptDateSource = date?.source ?? ReceiptDateSource.document;
    }
  }

  void _applyReceiptDate(ReceiptDate date) {
    _dayEdited = false;
    _timeEdited = false;
    _occurredAt = fromVietnamWallClock(date.wallClock);
    _dayConfirmed = true;
    _timeConfirmed = date.hasTime;
    _receiptTimeKnown = date.hasTime;
    _receiptDateSource = date.source;
  }

  Future<void> _pickSourcedDate({required bool time}) async {
    final wall = vietnamWallClock(_occurredAt);
    if (time) {
      final value = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(hour: wall.hour, minute: wall.minute),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        ),
      );
      if (value == null || !mounted) return;
      setState(() {
        _occurredAt = fromVietnamWallClock(
          DateTime.utc(
            wall.year,
            wall.month,
            wall.day,
            value.hour,
            value.minute,
          ),
        );
        _timeConfirmed = true;
        _timeEdited = true;
        _receiptTimeKnown = false;
      });
    } else {
      final value = await showDatePicker(
        context: context,
        initialDate: DateTime(wall.year, wall.month, wall.day),
        firstDate: DateTime(1900),
        lastDate: DateTime(2200, 12, 31),
      );
      if (value == null || !mounted) return;
      setState(() {
        _occurredAt = fromVietnamWallClock(
          DateTime.utc(
            value.year,
            value.month,
            value.day,
            wall.hour,
            wall.minute,
          ),
        );
        _dayConfirmed = true;
        _dayEdited = true;
        _receiptTimeKnown = false;
        _receiptDateSource = ReceiptDateSource.document;
      });
    }
  }

  ExpenseDraft _draft({DateTime? date}) => ExpenseDraft(
    requestId: _requestId,
    title: _sourced && _title.text.trim().isEmpty
        ? 'Hóa đơn'
        : _title.text.trim(),
    amount: int.parse(_amount.text),
    category: _category,
    occurredAt: date ?? _occurredAt,
    jarId: _sources?[_sourceId]?.jarId,
    note: _note.text,
  );

  DateTime? _selectedPaymentTime(BankExpense? bank) =>
      widget.bankExpense == null && bank?.evidence.timeKnown == true
      ? bank?.occurredAt
      : null;

  Future<void> _reconcile() async {
    final capture = widget.capture!;
    if (_receipt?.reading.hasForeignCurrency == true) {
      throw const FinanceRuleException(
        'Ảnh có ký hiệu ngoại tệ. Gỡ hóa đơn để nhập một khoản VND đã kiểm tra.',
      );
    }
    if (!_dayConfirmed || !_timeConfirmed) {
      throw const FinanceRuleException(
        'Chọn ngày và giờ trước khi đối soát khoản chi.',
      );
    }
    var bank = widget.bankExpense;
    var includeNearby = false;
    final day = vietnamDay(_occurredAt);
    final receipt = _receipt;
    final amount = _draft().amount;
    if (bank != null && bank.amount != amount) {
      throw const FinanceRuleException('Số tiền phải khớp thông báo đã chọn.');
    }
    while (mounted) {
      final evidence = [
        if (receipt != null)
          ExpenseEvidence(
            kind: ExpenseEvidenceKind.receipt,
            key: receipt.imageHash,
            day: day,
            timeKnown: _receiptTimeKnown,
            invoiceHint: receipt.invoiceHint,
          ),
        if (bank != null) bank.evidence,
      ];
      final match = await capture.ledger.findExpenseMatches(
        amount: amount,
        day: day,
        evidence: evidence,
        includeNearby: includeNearby,
      );
      if (!mounted) return;
      if (match.linked case final linked?) {
        final accepted = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Nguồn này đã được ghi'),
            content: Text(
              '${linked.title}\n${formatVnd(linked.amount)} · ${vietnamTimeLabel(linked.occurredAt)}',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Quay lại'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                  bank == null ? 'Xem khoản đã ghi' : 'Xác nhận nguồn đã chọn',
                ),
              ),
            ],
          ),
        );
        if (!mounted || accepted != true) return;
        if (bank == null) {
          await _finishReconciliation(
            ExpenseReconcileResult(
              linked.id,
              ExpenseResolution.alreadyRecorded,
              linked.occurredAt,
            ),
            null,
          );
          return;
        }
        await _commitReconciliation(
          ExpenseReconcileCommand(
            expense: _draft(date: _selectedPaymentTime(bank)),
            day: day,
            requestId: newRequestId(),
            evidence: evidence,
            reviewedIds: const [],
            targetId: linked.id,
            includeNearby: includeNearby,
          ),
          bank,
        );
        return;
      }
      final pending = bank == null
          ? await capture.pending(
              amount: amount,
              day: day,
              includeNearby: includeNearby,
            )
          : const <BankExpense>[];
      if (!mounted) return;
      final choice = await showExpenseReview(
        context,
        amount: amount,
        day: day,
        matches: match.matches,
        pending: pending,
        includeNearby: includeNearby,
        selectedBank: bank,
      );
      if (!mounted || choice == null) return;
      if (choice.widen) {
        includeNearby = true;
        continue;
      }
      if (choice.pending case final selected?) {
        bank = selected;
        continue;
      }
      if (choice.target == null) _requireSelectedSource();
      await _commitReconciliation(
        ExpenseReconcileCommand(
          expense: _draft(date: _selectedPaymentTime(bank)),
          day: day,
          requestId: newRequestId(),
          evidence: evidence,
          reviewedIds: match.matches.map((item) => item.id).toList(),
          targetId: choice.target?.id,
          includeNearby: includeNearby,
        ),
        bank,
      );
      return;
    }
  }

  Future<void> _commitReconciliation(
    ExpenseReconcileCommand command,
    BankExpense? bank,
  ) async {
    try {
      final result = await widget.capture!.ledger.reconcileExpense(command);
      _retryCommand = null;
      _retryBank = null;
      await _finishReconciliation(result, bank);
    } on FinanceWriteUncertain {
      _retryCommand = command;
      _retryBank = bank;
      rethrow;
    } catch (_) {
      _retryCommand = null;
      _retryBank = null;
      rethrow;
    }
  }

  Future<void> _finishReconciliation(
    ExpenseReconcileResult result,
    BankExpense? bank,
  ) async {
    final acknowledged = await widget.capture!.acknowledge(bank);
    if (!mounted) return;
    widget.onReconciled?.call(result);
    final message = switch (result.resolution) {
      ExpenseResolution.created => 'Đã lưu khoản chi.',
      ExpenseResolution.linked => 'Đã ghép với khoản chi có sẵn.',
      ExpenseResolution.alreadyRecorded => 'Nguồn đã có trong sổ giao dịch.',
    };
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          acknowledged
              ? message
              : '$message Inbox chưa cập nhật. Có thể mở thông báo và xác nhận lại.',
        ),
      ),
    );
    Navigator.of(context).pop(false);
  }

  Future<void> _loadSources() async {
    if (_loadingSources) return;
    _loadingSources = true;
    if (_sourceError != null) setState(() => _sourceError = null);
    try {
      final sources = await widget.loadSources();
      final indexed = {
        for (final source in sources) source.jarId ?? _unallocated: source,
      };
      if (indexed.isEmpty || indexed.length != sources.length) {
        throw const FinanceRuleException(
          'Danh sách nguồn tiền bị thiếu hoặc trùng. Hãy tải lại.',
        );
      }
      if (mounted) {
        setState(() {
          _sources = indexed;
          if (!indexed.containsKey(_sourceId)) {
            _sourceId = indexed.containsKey(_unallocated) ? _unallocated : null;
          }
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _sources = null;
          _sourceId = null;
          _sourceError = error is FinanceRuleException
              ? error.message
              : 'Chưa tải được nguồn tiền. Hãy thử lại.';
        });
      }
    } finally {
      _loadingSources = false;
    }
  }

  void _requireSelectedSource() {
    if (_sources == null) {
      throw const FinanceRuleException(
        'Tải lại nguồn tiền trước khi ghi khoản chi.',
      );
    }
    if (!_sources!.containsKey(_sourceId)) {
      throw const FinanceRuleException(
        'Chọn nguồn trừ tiền trước khi ghi khoản chi.',
      );
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || _scanning) return;
    if (_retryCommand == null &&
        ((!_sourced && _sources == null) || !_form.currentState!.validate())) {
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (_retryCommand case final command?) {
        await _commitReconciliation(command, _retryBank);
      } else if (_sourced) {
        await _reconcile();
      } else {
        _requireSelectedSource();
        await widget.onSave(_draft());
        if (mounted) Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is FinanceRuleException
              ? error.message
              : 'Chưa lưu được khoản chi. Bạn thử lại nhé.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _receiptControls() {
    final receipt = _receipt;
    final reading = receipt?.reading;
    final suggestedAmount = reading?.suggestedAmount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('scan-receipt'),
          onPressed: _locked ? null : _selectReceiptImage,
          icon: const Icon(Icons.document_scanner_outlined, size: 19),
          label: Text(receipt == null ? 'Quét hóa đơn' : 'Chọn ảnh khác'),
        ),
        if (_scanning) ...[
          const LinearProgressIndicator(),
          const Text('Đang đọc hóa đơn…'),
        ],
        if (_scanError != null)
          Text(_scanError!, style: const TextStyle(color: AppColors.pink)),
        if (receipt != null && reading != null) ...[
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              height: 132,
              child: Image.file(
                File(receipt.image.path),
                fit: BoxFit.contain,
                cacheHeight: 420,
                semanticLabel: 'Ảnh hóa đơn để kiểm tra',
                errorBuilder: (_, _, _) =>
                    const Center(child: Text('Chưa xem được ảnh.')),
              ),
            ),
          ),
          if (reading.provisional)
            const Text(
              'Phiếu tạm tính hoặc chưa thanh toán. Chỉ lưu nếu đã chi.',
            ),
          if (_amountEdited || _dateEdited)
            const Text(
              'Có số tiền hoặc ngày giờ đã sửa tay. Hãy đối chiếu lại với ảnh.',
            ),
          for (final conflict in reading.amountConflicts)
            Text(conflict, style: const TextStyle(color: AppColors.pink)),
          if (reading.hasForeignCurrency)
            const Text('Ảnh có ký hiệu ngoại tệ. Bản quét này hỗ trợ VND.')
          else ...[
            Text(
              suggestedAmount != null
                  ? 'Kiểm tra tổng đã đọc · ${suggestedAmount.reason}'
                  : _amount.text.isEmpty
                  ? 'Cần chọn hoặc nhập tổng thanh toán'
                  : 'Kiểm tra số tiền đã chọn trước khi đối soát',
            ),
            for (final amount
                in suggestedAmount == null
                    ? reading.amounts.take(5)
                    : [suggestedAmount])
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(formatVnd(amount.value)),
                subtitle: Text(
                  amount.line,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: _amount.text == amount.value.toString()
                    ? const Icon(Icons.check)
                    : null,
                onTap: _locked
                    ? null
                    : () => setState(() {
                        _amount.text = amount.value.toString();
                        _amountEdited = false;
                      }),
              ),
          ],
          if (reading.suggestedDueDate case final due?)
            Text(
              key: const ValueKey('receipt-due-date'),
              'Hạn thanh toán trên hóa đơn: '
              '${wallDayLabel(due.value.wallClock)}'
              ' · không dùng làm ngày ghi sổ',
              style: const TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          if (reading.dates.length > 1 || !_dayConfirmed || _dateEdited)
            Wrap(
              spacing: 6,
              children: [
                for (final date in reading.dates.take(4))
                  ActionChip(
                    tooltip: date.line,
                    label: Text(_receiptDateLabel(date.value)),
                    onPressed: _locked
                        ? null
                        : () => setState(() => _applyReceiptDate(date.value)),
                  ),
              ],
            ),
          TextButton(
            onPressed: _locked
                ? null
                : () => setState(() {
                    _receipt = null;
                    _occurredAt = widget.date;
                    _dayConfirmed = true;
                    _timeConfirmed = true;
                    _receiptTimeKnown = false;
                    _dayEdited = false;
                    _timeEdited = false;
                    _receiptDateSource = ReceiptDateSource.document;
                    _error = null;
                    _scanError = null;
                  }),
            child: const Text('Gỡ ảnh và tiếp tục nhập tay'),
          ),
        ],
      ],
    );
  }

  String _receiptDateLabel(ReceiptDate date) {
    final instant = fromVietnamWallClock(date.wallClock);
    final label = date.hasTime
        ? vietnamTimeLabel(instant)
        : wallDayLabel(date.wallClock);
    return switch (date.source) {
      ReceiptDateSource.printed => 'Dùng ngày in · $label',
      ReceiptDateSource.checkout => 'Dùng giờ ra · $label',
      ReceiptDateSource.shortYear => 'Xác nhận ngày · $label',
      ReceiptDateSource.purchase => 'Dùng ngày mua · $label',
      ReceiptDateSource.payment => 'Dùng ngày thanh toán · $label',
      ReceiptDateSource.due => 'Hạn thanh toán · $label',
      ReceiptDateSource.document => label,
    };
  }

  Widget _sourcedDateControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        widget.bankExpense != null
            ? 'Ngày giao dịch ngân hàng'
            : switch (_receiptDateSource) {
                ReceiptDateSource.printed => 'Ngày giao dịch theo ngày in',
                ReceiptDateSource.checkout => 'Ngày giao dịch theo giờ ra',
                ReceiptDateSource.shortYear => 'Ngày giao dịch đã xác nhận',
                ReceiptDateSource.purchase => 'Ngày giao dịch theo ngày mua',
                ReceiptDateSource.payment =>
                  'Ngày giao dịch theo ngày thanh toán',
                // Due dates are never applied as the ledger date.
                ReceiptDateSource.due ||
                ReceiptDateSource.document => 'Ngày lập hóa đơn',
              },
      ),
      Text(
        _dayConfirmed
            ? (_timeConfirmed
                  ? vietnamTimeLabel(_occurredAt)
                  : '${vietnamDay(_occurredAt)} · Cần chọn giờ')
            : _receipt?.reading.dates.isEmpty == true
            ? 'Chưa đọc được ngày. Vui lòng chọn ngày giao dịch.'
            : 'Cần xác nhận ngày giao dịch',
        style: const TextStyle(color: AppColors.muted, fontSize: 12),
      ),
      Wrap(
        spacing: 8,
        children: [
          OutlinedButton.icon(
            key: const ValueKey('expense-source-day'),
            onPressed: _locked ? null : () => _pickSourcedDate(time: false),
            icon: const Icon(Icons.calendar_today_outlined, size: 16),
            label: const Text('Chọn ngày'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('expense-source-time'),
            onPressed: _locked ? null : () => _pickSourcedDate(time: true),
            icon: const Icon(Icons.schedule, size: 16),
            label: Text(_timeConfirmed ? 'Đổi giờ' : 'Chọn giờ'),
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving && _retryCommand == null,
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: SafeArea(
        top: false,
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.bankExpense == null
                          ? 'Thêm khoản chi'
                          : 'Đối soát chi ngân hàng',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (widget.capture != null)
                    IconButton(
                      tooltip: 'Đóng',
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (widget.capture?.scanner != null && widget.bankExpense == null)
                _receiptControls(),
              if (_sourced)
                _sourcedDateControls()
              else
                Text(
                  'Ngày ${_occurredAt.day}/${_occurredAt.month}/${_occurredAt.year}',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              if (widget.isDemo) ...[
                const SizedBox(height: 12),
                Text(
                  widget.isPersistent
                      ? 'Đang dùng dữ liệu mẫu. Khoản chi được lưu trên máy chủ.'
                      : widget.capture != null
                      ? 'Bản xem trước. Cần kết nối máy chủ để đối soát và ghi khoản chi.'
                      : 'Bản xem trước · Khoản chi chỉ được giữ đến khi khởi động lại ứng dụng.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.primary,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              TextFormField(
                key: const ValueKey('expense-title'),
                controller: _title,
                onChanged: (_) => _titleFromReceipt = false,
                enabled: !_locked,
                maxLength: 80,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Bạn đã chi cho việc gì?',
                  hintText: 'Ví dụ: Ăn trưa',
                ),
                validator: (value) =>
                    !_sourced && (value == null || value.trim().isEmpty)
                    ? 'Nhập nội dung khoản chi.'
                    : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const ValueKey('expense-note'),
                controller: _note,
                enabled: !_locked,
                minLines: 2,
                maxLines: 4,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú (không bắt buộc)',
                  hintText: 'Ví dụ: Ăn trưa cùng nhóm sau buổi họp',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                key: const ValueKey('expense-amount'),
                controller: _amount,
                onChanged: (_) {
                  if (!_amountEdited) setState(() => _amountEdited = true);
                },
                enabled: !_locked && widget.bankExpense == null,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(12),
                ],
                decoration: const InputDecoration(
                  labelText: 'Số tiền',
                  hintText: 'Ví dụ: 65000',
                  suffixText: 'VND',
                ),
                validator: (value) {
                  final amount = int.tryParse(value ?? '');
                  if (amount == null || amount <= 0) {
                    return 'Nhập số tiền lớn hơn 0.';
                  }
                  final source = _sources?[_sourceId];
                  if (!_sourced &&
                      source != null &&
                      amount > source.availableAmount) {
                    return 'Số tiền vượt số dư nguồn được chọn.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 20),
              if (_sources != null)
                DropdownButtonFormField<String>(
                  key: const ValueKey('expense-source'),
                  initialValue: _sourceId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Trừ tiền từ'),
                  hint: const Text('Chọn nguồn trừ tiền'),
                  items: [
                    for (final entry in _sources!.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(
                          '${entry.value.title} · ${formatVnd(entry.value.availableAmount)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                  onChanged: _locked
                      ? null
                      : (value) {
                          if (value != null) setState(() => _sourceId = value);
                        },
                )
              else if (_sourceError == null)
                const LinearProgressIndicator()
              else ...[
                Text(
                  _sourceError!,
                  style: const TextStyle(color: AppColors.pink),
                ),
                TextButton(
                  onPressed: _locked ? null : _loadSources,
                  child: const Text('Tải lại nguồn tiền'),
                ),
              ],
              const SizedBox(height: 24),
              const Text(
                'Danh mục',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: FinanceCategory.values.map((category) {
                  final (icon, _, label) = categoryAppearance(category);
                  return ChoiceChip(
                    label: Text(label, style: const TextStyle(fontSize: 12)),
                    avatar: Icon(
                      icon,
                      size: 16,
                      color: _category == category
                          ? AppColors.primary
                          : AppColors.muted,
                    ),
                    selected: _category == category,
                    showCheckmark: false,
                    onSelected: _locked
                        ? null
                        : (_) => setState(() => _category = category),
                  );
                }).toList(),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: AppColors.pink),
                  ),
                ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('save-expense'),
                  onPressed:
                      _saving || _scanning || (!_sourced && _sources == null)
                      ? null
                      : _save,
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check_rounded, size: 19),
                  label: Text(
                    _saving
                        ? 'Đang xử lý…'
                        : _retryCommand != null
                        ? 'Thử lại lần lưu'
                        : _sourced
                        ? 'Đối soát khoản chi'
                        : 'Lưu khoản chi',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
