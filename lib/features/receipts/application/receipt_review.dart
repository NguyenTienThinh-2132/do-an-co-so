import '../data/receipt_scanner.dart';
import '../domain/receipt_parser.dart';

class ReceiptReview {
  const ReceiptReview({
    required this.scan,
    required this.merchant,
    this.date,
    this.total,
    this.paid,
  });

  factory ReceiptReview.fromScan(ScannedReceipt scan) {
    final reading = scan.reading;
    return ReceiptReview(
      scan: scan,
      merchant: reading.suggestedMerchant?.value ?? '',
      date: reading.suggestedDate?.value,
      total: reading.hasForeignCurrency ? null : reading.printedTotal,
      paid: reading.hasForeignCurrency || reading.provisional
          ? null
          : reading.paidAmount,
    );
  }

  final ScannedReceipt scan;
  final String merchant;
  final ReceiptDate? date;
  final int? total, paid;
}
