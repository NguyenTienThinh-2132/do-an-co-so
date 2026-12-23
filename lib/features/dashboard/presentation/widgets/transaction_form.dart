import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/utils/request_id.dart';
import '../../../jars/domain/jar_repository.dart';
import '../../domain/dashboard_repository.dart';
import 'dashboard_cards.dart';

/// Sửa giao dịch đã lưu, hoặc thêm khoản thu khi [initial] là null.
class TransactionForm extends StatefulWidget {
  const TransactionForm({
    super.key,
    required this.onSave,
    required this.loadSources,
    required this.now,
    this.initial,
  });
  final DashboardTransaction? initial;
  final Future<void> Function(ExpenseDraft draft) onSave;
  final Future<List<ExpenseSource>> Function() loadSources;
  final DateTime now;

  @override
  State<TransactionForm> createState() => _TransactionFormState();
}

class _TransactionFormState extends State<TransactionForm> {
  late final _title = TextEditingController(text: widget.initial?.title);
  late final _amount = TextEditingController(
    text: widget.initial?.amount.abs().toString(),
  );
  late final _note = TextEditingController(text: widget.initial?.note);
  late FinanceCategory _category =
      widget.initial?.category ?? FinanceCategory.other;
  late DateTime _at = widget.initial?.occurredAt ?? widget.now;
  late String? _jarId = widget.initial?.jarId;
  List<ExpenseSource>? _sources;
  bool _saving = false;
  String? _error, _requestId, _signature;

  bool get _income => (widget.initial?.amount ?? 1) > 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final sources = await widget.loadSources();
      if (mounted) setState(() => _sources = sources);
    } catch (_) {
      // Vẫn sửa được các mục khác, nguồn tiền giữ nguyên.
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _at,
      firstDate: DateTime(2000),
      lastDate: DateTime(widget.now.year + 1, 12, 31),
    );
    if (day == null || !mounted) return;
    setState(
      () => _at = DateTime(day.year, day.month, day.day, _at.hour, _at.minute),
    );
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    final amount = int.tryParse(_amount.text);
    if (title.isEmpty || title.length > 80 || amount == null || amount <= 0) {
      setState(() => _error = 'Nhập tên và số tiền lớn hơn 0.');
      return;
    }
    // Nội dung không đổi thì dùng lại khóa cũ, bấm lại không tạo khoản thứ hai.
    final signature = [
      title,
      amount,
      _category,
      _at,
      _jarId,
      _note.text,
    ].join('|');
    if (signature != _signature) {
      _signature = signature;
      _requestId = newRequestId();
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(
        ExpenseDraft(
          title: title,
          amount: amount,
          category: _category,
          occurredAt: _at,
          jarId: _jarId,
          note: _note.text,
          requestId: _requestId,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } on FinanceRuleException catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Chưa lưu được. Bạn thử lại nhé.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sources = _sources;
    final jarKnown =
        sources != null && sources.any((source) => source.jarId == _jarId);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        20,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.initial == null
                ? 'Thêm khoản thu'
                : _income
                ? 'Sửa khoản thu'
                : 'Sửa khoản chi',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            enabled: !_saving,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Tên giao dịch'),
          ),
          TextField(
            controller: _amount,
            enabled: !_saving,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(12),
            ],
            decoration: const InputDecoration(labelText: 'Số tiền (₫)'),
          ),
          if (!_income) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<FinanceCategory>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Danh mục'),
              items: [
                for (final category in FinanceCategory.values)
                  DropdownMenuItem(
                    value: category,
                    child: Text(categoryAppearance(category).$3),
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _category = value!),
            ),
          ],
          if (jarKnown) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: _jarId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: _income ? 'Vào đâu' : 'Nguồn tiền',
              ),
              items: [
                for (final source in sources)
                  DropdownMenuItem(
                    value: source.jarId,
                    child: Text(source.title, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _jarId = value),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _saving ? null : _pickDate,
            icon: const Icon(Icons.calendar_today_outlined, size: 16),
            label: Text('Ngày ${_at.day}/${_at.month}/${_at.year}'),
          ),
          TextField(
            controller: _note,
            enabled: !_saving,
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'Ghi chú'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Đang lưu...' : 'Lưu'),
          ),
        ],
      ),
    );
  }
}
