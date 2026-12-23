import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/money_format.dart';
import '../application/receipt_review.dart';
import '../domain/receipt_parser.dart';

class ReceiptReviewCard extends StatelessWidget {
  const ReceiptReviewCard({
    super.key,
    required this.review,
    required this.onChanged,
    required this.onDismiss,
    required this.onInsertText,
    this.onCreateExpense,
  });

  final ReceiptReview review;
  final ValueChanged<ReceiptReview> onChanged;
  final VoidCallback onDismiss;
  final ValueChanged<String> onInsertText;
  final VoidCallback? onCreateExpense;

  String _money(int? amount) =>
      amount == null ? 'Chưa xác định' : formatVnd(amount);

  @override
  Widget build(BuildContext context) {
    final label = MaterialLocalizations.of(context);
    final date = review.date;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(child: Text('Hóa đơn đã quét')),
                IconButton(
                  tooltip: 'Bỏ thẻ hóa đơn',
                  onPressed: onDismiss,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Text(
              review.merchant.isEmpty
                  ? 'Chưa xác định cửa hàng'
                  : review.merchant,
            ),
            Text(
              date == null
                  ? 'Chưa xác định ngày'
                  : label.formatCompactDate(date.wallClock),
            ),
            Text('Tổng trên hóa đơn: ${_money(review.total)}'),
            Text('Thực trả: ${_money(review.paid)}'),
            if (review.scan.reading.hasForeignCurrency)
              const Text(
                'Ảnh có ký hiệu ngoại tệ. Chỉ hỗ trợ ghi khoản chi VND.',
              ),
            Wrap(
              spacing: 4,
              children: [
                TextButton(
                  onPressed: () async {
                    final edited = await showDialog<ReceiptReview>(
                      context: context,
                      builder: (_) => _EditReceipt(review: review),
                    );
                    if (context.mounted && edited != null) onChanged(edited);
                  },
                  child: const Text('Sửa thông tin'),
                ),
                TextButton(
                  onPressed: () async {
                    final insert = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Chữ OCR gốc'),
                        content: SingleChildScrollView(
                          child: SelectableText(review.scan.rawText),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('Đóng'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('Đưa chữ vào ô chat'),
                          ),
                        ],
                      ),
                    );
                    if (context.mounted && insert == true) {
                      onInsertText(review.scan.rawText.trim());
                    }
                  },
                  child: const Text('Xem chữ OCR gốc'),
                ),
              ],
            ),
            if (onCreateExpense != null)
              FilledButton(
                onPressed: review.scan.reading.hasForeignCurrency
                    ? null
                    : onCreateExpense,
                child: const Text('Tạo bản nháp khoản chi'),
              ),
          ],
        ),
      ),
    );
  }
}

class _EditReceipt extends StatefulWidget {
  const _EditReceipt({required this.review});

  final ReceiptReview review;

  @override
  State<_EditReceipt> createState() => _EditReceiptState();
}

class _EditReceiptState extends State<_EditReceipt> {
  late ReceiptDate? _date = widget.review.date;
  late final _merchant = TextEditingController(text: widget.review.merchant);
  late final _total = TextEditingController(
    text: widget.review.total?.toString(),
  );
  late final _paid = TextEditingController(
    text: widget.review.paid?.toString(),
  );

  @override
  void dispose() {
    _merchant.dispose();
    _total.dispose();
    _paid.dispose();
    super.dispose();
  }

  Widget _amount(TextEditingController controller, String label) => TextField(
    controller: controller,
    decoration: InputDecoration(labelText: label, suffixText: 'VND'),
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(12),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final date = _date;
    return AlertDialog(
      title: const Text('Sửa hóa đơn'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _merchant,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Cửa hàng'),
          ),
          _amount(_total, 'Tổng trên hóa đơn'),
          _amount(_paid, 'Thực trả'),
          TextButton(
            onPressed: () async {
              final chosen = await showDatePicker(
                context: context,
                initialDate: date?.wallClock ?? DateTime.now(),
                firstDate: DateTime(1900),
                lastDate: DateTime(2200),
              );
              if (mounted && chosen != null) {
                setState(() {
                  final day = DateTime.utc(
                    chosen.year,
                    chosen.month,
                    chosen.day,
                  );
                  if (date?.day != day.toIso8601String().substring(0, 10)) {
                    _date = ReceiptDate(day, hasTime: false);
                  }
                });
              }
            },
            child: Text(
              date == null
                  ? 'Chọn ngày hóa đơn'
                  : MaterialLocalizations.of(context)
                        .formatCompactDate(date.wallClock),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            ReceiptReview(
              scan: widget.review.scan,
              merchant: _merchant.text.trim(),
              date: _date,
              total: int.tryParse(_total.text),
              paid: int.tryParse(_paid.text),
            ),
          ),
          child: const Text('Áp dụng'),
        ),
      ],
    );
  }
}
