import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../dashboard/domain/dashboard_repository.dart';
import '../../dashboard/presentation/widgets/dashboard_cards.dart';
import '../domain/bank_category.dart';

class BankDraftEditor extends StatefulWidget {
  const BankDraftEditor({super.key, required this.draft});
  final Map<String, Object?> draft;

  @override
  State<BankDraftEditor> createState() => _BankDraftEditorState();
}

class _BankDraftEditorState extends State<BankDraftEditor> {
  late final _title = TextEditingController(
    text: widget.draft['title'] as String,
  );
  late final _amount = TextEditingController(text: '${widget.draft['amount']}');
  late final _note = TextEditingController(
    text: widget.draft['note'] as String?,
  );
  late DateTime _time = DateTime.parse(widget.draft['occurredAt'] as String)
      .toLocal();
  late FinanceCategory _category = bankDraftCategory(widget.draft);
  late bool _estimated = widget.draft['estimatedDate'] == true;

  Future<void> _pickTime() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _time,
      firstDate: DateTime(1900),
      lastDate: DateTime(2201),
    );
    if (!mounted || day == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_time),
    );
    if (!mounted || time == null) return;
    setState(() {
      _time = DateTime(day.year, day.month, day.day, time.hour, time.minute);
      _estimated = false;
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final saving = widget.draft['state'] == 'saving';
    final valid =
        _title.text.trim().isNotEmpty && (int.tryParse(_amount.text) ?? 0) > 0;
    return AlertDialog(
      title: Text(
        widget.draft['direction'] == 'expense'
            ? 'Bản nháp chi'
            : 'Bản nháp thu',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _title,
              enabled: !saving,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Tiêu đề'),
              onChanged: (_) => setState(() {}),
            ),
            TextField(
              controller: _amount,
              enabled: !saving,
              maxLength: 15,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Số tiền VND'),
              onChanged: (_) => setState(() {}),
            ),
            if (widget.draft['direction'] == 'expense')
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
                onChanged: saving
                    ? null
                    : (value) => setState(() => _category = value!),
              ),
            TextField(
              controller: _note,
              enabled: !saving,
              maxLength: 500,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Ghi chú'),
            ),
            TextButton(
              onPressed: saving ? null : _pickTime,
              child: Text(
                '${_time.toString().split('.').first}${_estimated ? ' (giờ thông báo)' : ''}',
              ),
            ),
            if (saving)
              const Text(
                'Lần xác nhận trước chưa có kết quả. Hãy thử lại với cùng nội dung.',
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
        if (!saving)
          FilledButton(
            onPressed: valid
                ? () => Navigator.pop(context, {
                    ...widget.draft,
                    'title': _title.text.trim(),
                    'amount': int.parse(_amount.text),
                    'note': _note.text.trim(),
                    if (widget.draft['direction'] == 'expense') ...{
                      'category': _category.name,
                      'categoryAuto': false,
                    },
                    'occurredAt': _time.toUtc().toIso8601String(),
                    'estimatedDate': _estimated,
                  })
                : null,
            child: const Text('Lưu bản nháp'),
          ),
      ],
    );
  }
}
