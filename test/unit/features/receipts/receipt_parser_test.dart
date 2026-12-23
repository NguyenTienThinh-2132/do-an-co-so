import 'package:finai/features/receipts/domain/expense_reconciliation.dart';
import 'package:finai/features/receipts/domain/receipt_parser.dart';
import 'package:flutter_test/flutter_test.dart';

List<ReceiptLine> rows(List<String> text) => [
  for (var i = 0; i < text.length; i++)
    ReceiptLine(text[i], 0, i * 20.0, 100, i * 20.0 + 12),
];

void main() {
  const parser = ReceiptParser();

  test('keeps the printed and rounded payment amounts separate', () {
    final result = parser.parse(
      rows([
        'BÁCH HÓA XANH',
        'Ngày CT: 11/07/2021 18:57',
        'Tổng tiền: 322,130',
        'Thanh toán: 322,000',
        '(Đã làm tròn)',
        'Tiền mặt: 522,000',
        'Tiền thối lại: 200,000',
      ]),
    );
    expect(result.printedTotal, 322130);
    expect(result.paidAmount, 322000);
    expect(
      result.suggestedDate?.value.wallClock,
      DateTime.utc(2021, 7, 11, 18, 57),
    );
    expect(result.suggestedMerchant?.value, 'BÁCH HÓA XANH');
  });

  test(
    'uses the reading frame for a quarter-turn and retains original boxes',
    () {
      final result = parser.parse(const [
        ReceiptLine('Quán Mẫu', 300, 25, 314, 140, angleDegrees: 90, id: '0'),
        ReceiptLine(
          'Tổng thanh toán',
          60,
          20,
          75,
          138,
          angleDegrees: 90,
          id: '1',
        ),
        ReceiptLine('225.000', 60, 169, 75, 222, angleDegrees: 90, id: '2'),
      ]);
      final total = result.suggestedAmount!;
      expect(total.value, 225000);
      expect(total.lineIds, ['1', '2']);
      expect(total.bounds?.toJson(), [60, 20, 75, 222]);
    },
  );

  test('keeps evidence boxes for a date and time on neighboring lines', () {
    final result = parser.parse(const [
      ReceiptLine('Ngày lập: 20/11/2026', 10, 10, 160, 23, id: 'head.0'),
      ReceiptLine('Giờ lập: 14:05:00', 10, 32, 150, 45, id: 'head.1'),
      ReceiptLine('Hạn thanh toán 25/11/2026', 10, 56, 170, 70),
    ]);
    final selected = result.suggestedDate!;
    expect(selected.value.wallClock, DateTime.utc(2026, 11, 20, 14, 5));
    expect(selected.lineIds, ['head.0', 'head.1']);
    expect(selected.bounds?.toJson(), [10, 10, 160, 45]);
    expect(result.dates, hasLength(1));
    expect(
      parser.parse(rows(['Ngày lập', '20/11/2026'])).suggestedDate?.value.day,
      '2026-11-20',
    );
  });

  test('reads purchase or payment date as a suggestion for confirmation', () {
    final result = parser.parse(
      rows([
        'Ngày thanh toán 20/11/2026 11:05',
        'Hạn thanh toán 30/11/2026',
        'Số phiếu: 23/11/2026',
      ]),
    );
    expect(result.suggestedDate, isNull);
    expect(result.dates.single.value.source, ReceiptDateSource.payment);
  });

  test(
    'a verified table can corroborate a printed total without its label',
    () {
      final result = parser.parse(
        rows([
          '87.000 đ',
          'Món SL Đơn giá Thành tiền',
          'Cà phê 2 25.000 50.000',
          'Trà 1 37.000 37.000',
        ]),
      );
      expect(result.suggestedAmount?.value, 87000);
      expect(result.suggestedAmount?.evidence['verifiedItemSum'], 7);
      final missing = parser.parse(
        rows([
          'Món SL Đơn giá Thành tiền',
          'Cà phê 2 25.000 50.000',
          'Trà 1 37.000 37.000',
        ]),
      );
      expect(missing.suggestedAmount, isNull);
    },
  );

  test('a due amount and a different paid amount require confirmation', () {
    final result = parser.parse(
      rows(['PHIẾU TẠM TÍNH', 'Đã thanh toán 85.000', 'Còn phải thu 15.000']),
    );
    expect(result.provisional, isTrue);
    expect(result.suggestedAmount, isNull);
    expect(result.amountConflicts, isNotEmpty);
    expect(
      result.amounts.map((item) => item.role),
      containsAll(['paid', 'due']),
    );
  });

  test('a standalone number far below a label is not associated with it', () {
    final result = parser.parse(const [
      ReceiptLine('Tổng thanh toán', 0, 20, 100, 32),
      ReceiptLine('90.000', 150, 950, 200, 962),
    ]);
    expect(result.suggestedAmount, isNull);
  });

  test('merges separate columns and excludes tendered cash and change', () {
    final result = parser.parse(const [
      ReceiptLine('Tên cửa hàng: Cà phê Mẫu', 0, 0, 200, 12),
      ReceiptLine('Ngày lập 26/11/2026 00:05', 0, 20, 200, 32),
      ReceiptLine('85.000 đ', 130, 41, 190, 53),
      ReceiptLine('Tổng thanh toán', 0, 40, 105, 52),
      ReceiptLine('Khách đưa 100.000 đ', 0, 60, 200, 72),
      ReceiptLine('Tiền thừa 15.000 đ', 0, 80, 200, 92),
    ]);
    expect(result.suggestedAmount?.value, 85000);
    expect(result.suggestedMerchant?.value, 'Cà phê Mẫu');
    final date = result.suggestedDate!.value;
    expect(date.day, '2026-11-26');
    expect(date.hasTime, isTrue);
    expect(
      fromVietnamWallClock(date.wallClock),
      DateTime.utc(2026, 11, 25, 17, 5),
    );
  });

  test('unlabeled total at top is supported by independent payment cues', () {
    final result = parser.parse(
      rows([
        '96.000',
        'Cộng hàng 100.000',
        'Ưu đãi thành viên −4.000',
        'Khách đưa 120.000',
        'Tiền trả lại 24.000',
      ]),
    );
    expect(result.suggestedAmount?.value, 96000);
    expect(result.suggestedAmount?.reason, contains('phép tính'));
    expect(result.suggestedAmount?.reason, contains('khách đưa'));
  });

  test('bare prices, conflicting totals, and included tax need review', () {
    expect(parser.parse(rows(['85.000', '100.000'])).suggestedAmount, isNull);
    expect(
      parser
          .parse(rows(['Tổng thanh toán 85.000', 'Phải trả 100.000']))
          .suggestedAmount,
      isNull,
    );
    expect(
      parser
          .parse(
            rows(['Cộng hàng 100.000', 'Đã bao gồm VAT 10.000', '110.000']),
          )
          .suggestedAmount,
      isNull,
    );
    expect(
      parser
          .parse(
            rows([
              'Tổng thanh toán 85.000',
              'Khách đưa 100.000',
              'Tiền thừa 10.000',
            ]),
          )
          .suggestedAmount,
      isNull,
    );
  });

  test('picks issue date over printed date, preserves missing hour', () {
    final result = parser.parse(
      rows([
        'Ngày in 26/11/2026 19:30',
        'Ngày lập 2026-10-29',
        'Hạn thanh toán 29/11/2026',
        'Ngày lập 31/02/2026',
      ]),
    );
    expect(result.suggestedDate?.value.day, '2026-10-29');
    expect(result.suggestedDate?.value.hasTime, isFalse);
  });

  test(
    'POS summary uses the amount column and offers print date explicitly',
    () {
      final result = parser.parse(
        rows([
          'VINH NGUYEN RES',
          'Ngày in 29/03/2019 Giờ in: 235900',
          '1)Coca 2 25,000 50,000',
          'T.Cộng 9 225,000',
          'TIỀN MẶT 225,000',
        ]),
      );
      expect(result.suggestedAmount?.value, 225000);
      expect(result.suggestedDate, isNull);
      final printed = result.dates.single.value;
      expect(printed.source, ReceiptDateSource.printed);
      expect(printed.hasTime, isTrue);
      expect(printed.wallClock, DateTime.utc(2019, 3, 29, 23, 59));
      expect(parser.parse(rows(['T.Cộng 9'])).suggestedAmount, isNull);
      expect(
        parser.parse(rows(['T.Cộng 9', '225,000'])).suggestedAmount?.value,
        225000,
      );
      expect(
        parser
            .parse(rows(['Ngày in 29/03/2019 235900']))
            .dates
            .single
            .value
            .hasTime,
        isFalse,
      );
      final invalidTime = parser
          .parse(rows(['Ngày in 29/03/2019 Giờ in: 246100']))
          .dates
          .single
          .value;
      expect(invalidTime.hasTime, isFalse);
      expect(invalidTime.day, '2019-03-29');
    },
  );

  test('can read issue and print dates from the same OCR row', () {
    final result = parser.parse(
      rows(['Ngày lập 29/03/2019 Ngày in: 30/03/2019 Giờ in: 00:04']),
    );
    expect(result.dates, hasLength(2));
    expect(result.suggestedDate?.value.day, '2019-03-29');
    expect(result.suggestedDate?.value.source, ReceiptDateSource.document);
    expect(result.dates.last.value.wallClock, DateTime.utc(2019, 3, 30, 0, 4));
  });

  test('reads VND with four digits before a thousands separator', () {
    for (final text in [
      ['PHIẾU TẠM TÍNH', 'TONG CONG 7751.000'],
      ['PHIẾU TẠM TÍNH', 'TONG CONG', '7751 .000'],
    ]) {
      final result = parser.parse(rows(text));
      expect(result.suggestedAmount?.value, 7751000);
      expect(result.dates, isEmpty);
    }
  });

  test('joins a slanted payment row and excludes phone and document IDs', () {
    final result = parser.parse(const [
      ReceiptLine(
        'sỐ 128,  oT: 02123 456 78a',
        120,
        -2,
        288,
        20,
        angleDegrees: -6,
      ),
      ReceiptLine('PHIẾU TẠM TÍNH', 184, 10, 313, 42, angleDegrees: -6),
      ReceiptLine('s6: 250100 1234', 204, 35, 290, 61, angleDegrees: -6),
      ReceiptLine(
        'Ngày: 24/03/2024 (12 00- 1200)',
        102,
        51,
        314,
        97,
        angleDegrees: -6,
      ),
      ReceiptLine('Tống thanh toán', 117, 386, 247, 418, angleDegrees: -6),
      ReceiptLine('1.795.000a', 328, 367, 426, 394, angleDegrees: -6),
      ReceiptLine('Còn phái thu', 120, 416, 208, 440, angleDegrees: -6),
      ReceiptLine('1.795.0004', 352, 396, 431, 416, angleDegrees: -6),
    ]);
    expect(result.suggestedAmount?.value, 1795000);
    expect(result.amounts.map((amount) => amount.value), [1795000]);
    expect(
      result.suggestedDate?.value.wallClock,
      DateTime.utc(2024, 3, 24, 12),
    );
    expect(result.suggestedMerchant, isNull);
  });

  test('offers checkout and short-year dates for confirmation', () {
    final result = parser.parse(
      rows([
        'Lý Thường Kiệt- TP Đà Nẵng',
        'Giờ vào: 11.02.16 20:31 Giờ ra: 11.02.16 22:33',
        'Tổng cộng: 3.976.000',
      ]),
    );
    expect(result.suggestedMerchant, isNull);
    expect(result.suggestedAmount?.value, 3976000);
    expect(result.suggestedDate, isNull);
    expect(result.dates.single.value.source, ReceiptDateSource.checkout);
    expect(
      result.dates.single.value.wallClock,
      DateTime.utc(2016, 2, 11, 22, 33),
    );
    expect(
      parser.parse(rows(['Ngày: 24/03/24'])).dates.single.value.source,
      ReceiptDateSource.shortYear,
    );
    expect(parser.parse(rows(['Mã số 24.03.24'])).dates, isEmpty);
    expect(
      parser
          .parse(rows(['Ngày: 24/03/2024 (12:00 - 14:00)']))
          .suggestedDate
          ?.value
          .hasTime,
      isFalse,
    );
  });

  test('accepts whole VND decimal formatting and avoids foreign or negative totals', () {
    expect(
      parser
          .parse(rows(['Tổng thanh toán: 85000.00 VND']))
          .suggestedAmount
          ?.value,
      85000,
    );
    expect(parser.parse(rows(['Thực thu: 500'])).suggestedAmount?.value, 500);
    expect(
      parser.parse(rows(['Tổng thanh toán: −85.000 VND'])).suggestedAmount,
      isNull,
    );
    final foreign = parser.parse(rows(['Amount due: 200 USD']));
    expect(foreign.hasForeignCurrency, isTrue);
    expect(foreign.suggestedAmount, isNull);
  });

  group('common Vietnamese receipt layouts', () {
    int? amount(List<String> text) =>
        parser.parse(rows(text)).suggestedAmount?.value;

    test('a final payment label outranks a gross total before discount', () {
      expect(
        amount(['Tổng tiền 100.000', 'Giảm giá 10.000', 'Thanh toán 90.000']),
        90000,
      );
      expect(
        amount([
          'Tổng cộng 100.000',
          'Chiết khấu 10.000',
          'Tổng thanh toán 90.000',
        ]),
        90000,
      );
      // Without a readable adjustment, two different totals need review.
      expect(amount(['Tổng tiền 100.000', 'Thanh toán 90.000']), isNull);
      // A matching gross total is not a conflict.
      expect(amount(['Tổng tiền 90.000', 'Thanh toán 90.000']), 90000);
    });

    test('recognizes more final payment labels', () {
      for (final label in [
        'Thanh toán 90.000',
        'Tiền thanh toán: 90.000',
        'Tổng: 90.000',
        'Khách cần trả 90.000',
        'Khách phải trả 90.000',
        'Cần thanh toán 90.000',
        'Tổng số tiền thanh toán: 90.000',
        'Tổng hóa đơn 90.000',
        'TOTAL AMOUNT 90,000',
      ]) {
        expect(amount([label]), 90000, reason: label);
      }
      // Payment method and dates are not totals.
      expect(amount(['Hình thức thanh toán: Tiền mặt', '90.000']), isNull);
      expect(amount(['Phương thức thanh toán 90.000']), isNull);
    });

    test('tolerates one OCR letter error in a label', () {
      expect(amount(['Tổng tlền 90.000']), 90000);
      expect(amount(['T0NG CONG 90.000']), 90000);
      expect(amount(['Thanh toan 90.000']), 90000);
    });

    test('reads OCR-damaged and shorthand amounts', () {
      expect(amount(['Tổng thanh toán 9O.000']), 90000);
      expect(amount(['Tổng thanh toán 1.795.00O']), 1795000);
      expect(amount(['Tổng thanh toán 90k']), 90000);
      expect(amount(['Tổng thanh toán 1,5K']), 1500);
      expect(amount(['Tổng thanh toán:90.000đ']), 90000);
      expect(amount(['Tổng thanh toán: 90.000 VNĐ']), 90000);
      // A clock is not money.
      expect(amount(['Tổng thanh toán', '12:30']), isNull);
    });
  });

  group('dates', () {
    test('reads the e-invoice issue date written in words', () {
      final date = parser
          .parse(rows(['Ngày 24 tháng 03 năm 2024']))
          .suggestedDate
          ?.value;
      expect(date?.day, '2024-03-24');
      expect(date?.hasTime, isFalse);
    });

    test('reads spaced separators and an hour written with h', () {
      final spaced = parser
          .parse(rows(['Ngày: 24 / 03 / 2024 12:30']))
          .suggestedDate
          ?.value;
      expect(spaced?.wallClock, DateTime.utc(2024, 3, 24, 12, 30));
      final hours = parser
          .parse(rows(['Ngày 24/03/2024 12h30']))
          .suggestedDate
          ?.value;
      expect(hours?.wallClock, DateTime.utc(2024, 3, 24, 12, 30));
    });

    test('keeps the due date apart from the ledger date', () {
      final result = parser.parse(
        rows([
          'Ngày lập: 20/11/2026',
          'Hạn thanh toán: 30/11/2026',
          'Tổng thanh toán 250.000',
        ]),
      );
      expect(result.suggestedDate?.value.day, '2026-11-20');
      expect(result.suggestedDueDate?.value.day, '2026-11-30');
      expect(result.suggestedDueDate?.value.source, ReceiptDateSource.due);
      expect(result.dates.map((d) => d.value.day), ['2026-11-20']);
      for (final label in [
        'Hạn thanh toán 30/11/2026',
        'Hạn đóng tiền: 30/11/2026',
        'Thanh toán trước ngày 30/11/2026',
        'Due date: 2026-11-30',
      ]) {
        expect(
          parser.parse(rows([label])).suggestedDueDate?.value.day,
          '2026-11-30',
          reason: label,
        );
      }
      expect(
        parser
            .parse(rows(['Hạn thanh toán 30/11/2026', 'Hạn nộp 01/12/2026']))
            .suggestedDueDate,
        isNull,
      );
    });

    test('day and month order follows the currency of the receipt', () {
      // Vietnamese receipts are always day/month.
      expect(
        parser.parse(rows(['Ngày: 03/04/2024'])).suggestedDate?.value.day,
        '2024-04-03',
      );
      // A foreign receipt with both parts up to 12 needs confirmation.
      final ambiguous = parser.parse(
        rows(['Date: 03/04/2024', 'Total 12 USD']),
      );
      expect(ambiguous.suggestedDate, isNull);
      expect(ambiguous.dates, isNotEmpty);
      // Only month/day is valid here.
      final usOnly = parser.parse(rows(['Date: 03/24/2024', 'Total 12 USD']));
      expect(usOnly.suggestedDate?.value.day, '2024-03-24');
      expect(usOnly.suggestedDate?.value.monthFirst, isTrue);
      // On a VND receipt an impossible day/month is not swapped silently.
      final local = parser.parse(rows(['Ngày: 03/24/2024']));
      expect(local.suggestedDate, isNull);
      expect(local.dates.single.value.day, '2024-03-24');
    });
  });

  test('merchant skips logo noise and short address labels', () {
    final result = parser.parse(
      rows(['***', 'PHÚC LONG', 'ĐC: 12 Nguyễn Huệ', 'Tổng thanh toán 90.000']),
    );
    expect(result.suggestedMerchant?.value, 'PHÚC LONG');
    expect(
      result.merchants.map((m) => m.value),
      isNot(contains('ĐC: 12 Nguyễn Huệ')),
    );
  });

  test('invoice identity requires three unique labeled fields', () {
    final labels = ['MST: 0123456789', 'Ký hiệu: C26TAA', 'Số hóa đơn: 000212'];
    expect(
      parser.parse(rows(labels)).invoiceIdentity,
      '0123456789|c26taa|000212',
    );
    expect(
      parser.parse(rows([...labels, 'Mã số thuế: 0987654321'])).invoiceIdentity,
      isNull,
    );
    expect(parser.parse(rows(labels.take(2).toList())).invoiceIdentity, isNull);
  });

  test('printed and paid amounts follow the merged label rules', () {
    (int?, int?) read(List<String> text) {
      final result = parser.parse(rows(text));
      return (result.printedTotal, result.paidAmount);
    }

    expect(read(['Tổng cộng 90.000']), (90000, null));
    expect(
      read(['Tổng tiền 100.000', 'Giảm giá 10.000', 'Thanh toán 90.000']),
      (100000, 90000),
    );
    expect(
      read(['Tổng tiền 100.000', 'Giảm giá 10.000', 'Tổng thanh toán 90.000']),
      (90000, null),
    );
    // Cash minus change contradicts the printed payment, so ask the user.
    expect(
      read(['Thanh toán: 90.000', 'Tiền mặt: 100.000', 'Tiền thừa: 20.000']),
      (null, null),
    );
  });

  // Rows below are ML Kit output for real receipt photos, spelling included.
  group('real receipt photos', () {
    int? amount(List<String> text) =>
        parser.parse(rows(text)).suggestedAmount?.value;

    test('reads the total behind misread accents and short labels', () {
      expect(
        amount([
          'TÖNG TIẾN PHẢI T.TOÁN  70.400',
          'TÖNG TIỂN Ā GIẢM',
          'TIỂN KHÁCH TRẢ  70.400',
          'TIÊN MẶT  200.000',
          'TIÊN TRẢ LẠI  129.600',
        ]),
        70400,
      );
      expect(
        amount(['TÖNG TIỂN PHẢI TTOÁN  26.400', 'TONG TIÊN ĐÃ GIÂM  -1.600']),
        26400,
      );
      expect(amount(['TÖNG TIẾN PIIẢI T. TOÁN  103.235']), 103235);
      expect(amount(['Tong s0 tien thanh toan:  13,832.00']), 13832);
      expect(amount(['Tong so tien thanh toan:  29,300.0O']), 29300);
      expect(amount(['Tong so tien thanh toan:  144,408.20']), 144408);
      expect(amount(['Tổng cóng (da gôm VAT)  234375']), 234375);
      expect(amount(['T8ng cộng:  295,000']), 295000);
      expect(amount(['Phảl thanh toán:  307.802']), 307802);
      expect(amount(['Tổng 2SP  35.000 đ']), 35000);
      expect(
        amount([
          'Tổng :  7  705.000',
          'Thành Tiên (VND)  705.000',
          'USD (23):',
        ]),
        705000,
      );
    });

    test('reads the after-tax column of an e-invoice total', () {
      expect(
        amount([
          'Thuế suất 8%:  15.704.000  1.256.320  16.960.320',
          'Thuế suất 10%:  320.000  32.000  352.000',
          'Tổng cộng (Total):  16.024.000  1.288.320  17.312.320',
        ]),
        17312320,
      );
      // The columns do not add up, so one of them was misread.
      expect(amount(['Tổng cộng:  16.024.000  1.288.320  17.812.320']), isNull);
    });

    test('goods amount is a total only when nothing adjusts it', () {
      expect(amount(['Cộng tiền bán hàng hóa, dịch vụ:  6.162.800']), 6162800);
      expect(
        amount([
          'Cộng tiền bán hàng hóa, dịch vụ:  1.000.000',
          'Thuế suất GTGT: 10%  Tiền thuế GTGT:',
        ]),
        isNull,
      );
      expect(amount(['Tổng tiền thuế GTGT:  80.000']), isNull);
      expect(
        amount([
          'Thành tiên:  24 000',
          'Tiên chiêt khấu  5 000',
          'Tổng cộng:  19 000',
        ]),
        19000,
      );
    });

    test('a discount after the only total needs confirmation', () {
      expect(amount(['Tổng tiền  100.000', 'Giảm giá  10.000']), isNull);
    });

    test('a stray currency symbol does not make a receipt foreign', () {
      expect(amount(['024.710686\$-27971', 'Tổng cộng  60.000']), 60000);
      expect(amount(['TOTAL \$12', 'Tổng cộng VND  300.000']), isNull);
      expect(amount(['Total 12 USD', 'Tỷ giá  25.000']), isNull);
    });

    test('a total above its label must be repeated by a payment line', () {
      expect(
        amount(['55,000', 'Tồng cộng:', 'Tiển khách trả:  VND  55,000']),
        55000,
      );
      expect(amount(['55,000', 'Tồng cộng:', 'Tiển khách trả:']), isNull);
    });

    test('joins an amount printed slightly off its label', () {
      final result = parser.parse(const [
        ReceiptLine('Chiết khấu bán hàng', 130, 457, 266, 472),
        ReceiptLine('97.000d', 401, 471, 459, 487),
        ReceiptLine('Tổng số thanh toán:', 130, 478, 260, 500),
      ]);
      expect(result.suggestedAmount?.value, 97000);
    });

    test('reads bilingual, damaged, and half-day dates', () {
      ReceiptDate? date(List<String> text) =>
          parser.parse(rows(text)).suggestedDate?.value;
      expect(
        date(['Ngày (Date) 13 tháng (month) 10 năm (year) 2024'])?.day,
        '2024-10-13',
      );
      expect(date(['Ngày 18 tháng 0l năm 2021'])?.day, '2021-01-18');
      expect(date(['Ngày: 16 thg 3, 2022'])?.day, '2022-03-16');
      expect(date(['Thời gian 10:43:17- 11/082020'])?.day, '2020-08-11');
      expect(
        date(['13/08/2020 05:47:13CH'])?.wallClock,
        DateTime.utc(2020, 8, 13, 17, 47, 13),
      );
      expect(
        date(['Thời gian 09:01:20-15/08/2020'])?.wallClock,
        DateTime.utc(2020, 8, 15, 9, 1, 20),
      );
      expect(
        date(['Ngày: 16/08/2020-16:59'])?.wallClock,
        DateTime.utc(2020, 8, 16, 16, 59),
      );
    });

    test('billing periods are not receipt dates', () {
      final result = parser.parse(
        rows([
          'Kỳ hóa đơn: từ 15/04/2019 đến 14/05/2019',
          'Ngày cuối kỳ: 25/12/2020',
          'tại các điểm thu tiền điện từ ngày',
          '08/06/2020. Xin cảm ơn',
        ]),
      );
      expect(result.dates, isEmpty);
    });

    test('reads the deadline and amount of a side box', () {
      final result = parser.parse(const [
        ReceiptLine('Số tiển thanh toán', 1133, 583, 1333, 604),
        ReceiptLine('Số hộ sử dụng điện', 30, 632, 240, 655),
        ReceiptLine('1.611.643 đồng', 1133, 627, 1326, 660),
        ReceiptLine('Han thanh toán', 1134, 729, 1300, 749),
        ReceiptLine('Kỳ hóa đơn: Tháng 5/2019', 31, 765, 700, 789),
        ReceiptLine('21/05/2019', 1134, 761, 1293, 785),
      ]);
      expect(result.suggestedAmount?.value, 1611643);
      expect(result.suggestedDueDate?.value.day, '2019-05-21');
      expect(result.suggestedDate, isNull);
    });
  });
}
