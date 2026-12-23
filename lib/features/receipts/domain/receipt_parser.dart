import 'dart:math' as math;

import 'receipt_layout.dart';

export 'receipt_layout.dart' show ReceiptBounds, ReceiptLine, ReceiptRow;

class ReceiptCandidate<T> {
  const ReceiptCandidate(
    this.value,
    this.line,
    this.score,
    this.reason, {
    this.role,
    this.bounds,
    this.lineIds = const [],
    this.evidence = const {},
  });
  final T value;
  final String line;
  final int score;
  final String reason;
  final String? role;
  final ReceiptBounds? bounds;
  final List<String> lineIds;
  final Map<String, int> evidence;
}

enum ReceiptDateSource {
  document,
  printed,
  checkout,
  shortYear,
  purchase,
  payment,

  /// A payment deadline. Kept apart from the ledger date.
  due,
}

/// Clock fields are written in Vietnam time. UTC here carries wall clock fields;
/// use the explicit offset only when the user confirms a ledger timestamp.
class ReceiptDate {
  const ReceiptDate(
    this.wallClock, {
    required this.hasTime,
    this.source = ReceiptDateSource.document,
    this.monthFirst = false,
    this.orderAmbiguous = false,
  });
  final DateTime wallClock;
  final bool hasTime;
  final ReceiptDateSource source;

  /// Read as month/day because day/month is not a valid date.
  final bool monthFirst;

  /// Both leading parts are at most 12, so day/month and month/day differ.
  final bool orderAmbiguous;
  String get day => wallClock.toIso8601String().substring(0, 10);
}

class ReceiptReading {
  const ReceiptReading({
    required this.amounts,
    required this.dates,
    required this.merchants,
    required this.hasForeignCurrency,
    this.dueDates = const [],
    this.invoiceIdentity,
    this.layout = const [],
    this.amountConflicts = const [],
    this.provisional = false,
    this.printedTotal,
    this.paidAmount,
  });
  final List<ReceiptCandidate<int>> amounts;
  final List<ReceiptCandidate<ReceiptDate>> dates;

  /// Payment deadlines such as `Hạn thanh toán`, never used as ledger dates.
  final List<ReceiptCandidate<ReceiptDate>> dueDates;
  final List<ReceiptCandidate<String>> merchants;
  final bool hasForeignCurrency;
  final List<ReceiptRow> layout;
  final List<String> amountConflicts;
  final bool provisional;

  /// Shown separately in Chat: a receipt can round the amount actually paid.
  final int? printedTotal;
  final int? paidAmount;

  /// Only emitted if all three explicitly labeled fields are unambiguous.
  final String? invoiceIdentity;

  ReceiptCandidate<int>? get suggestedAmount =>
      hasForeignCurrency || amountConflicts.isNotEmpty
      ? null
      : _suggest(amounts, 8);
  ReceiptCandidate<ReceiptDate>? get suggestedDate {
    final selected = _suggest(
      dates
          .where((date) => date.value.source == ReceiptDateSource.document)
          .toList(),
      4,
    );
    return selected == null || !_orderSettled(selected.value) ? null : selected;
  }

  ReceiptCandidate<ReceiptDate>? get suggestedDueDate {
    final selected = _suggest(dueDates, 4);
    return selected == null || !_orderSettled(selected.value) ? null : selected;
  }

  /// Vietnamese receipts write day/month. Month/day is only accepted on a
  /// foreign-currency receipt, and an ambiguous order there needs the user.
  bool _orderSettled(ReceiptDate date) =>
      hasForeignCurrency ? !date.orderAmbiguous : !date.monthFirst;
  ReceiptCandidate<String>? get suggestedMerchant => _suggest(merchants, 4);

  Map<String, Object?> toDebugJson() {
    Map<String, Object?> candidate<T>(
      ReceiptCandidate<T> item,
      Object? value,
      bool selected,
    ) => {
      'value': value,
      'role': item.role,
      'line': item.line,
      'lineIds': item.lineIds,
      'box': item.bounds?.toJson(),
      'score': item.score,
      'evidence': item.evidence,
      'reason': item.reason,
      'selected': selected,
      'decision': selected
          ? 'selected'
          : (amountConflicts.isNotEmpty && item.value is int)
          ? 'conflicting'
          : 'availableForReview',
    };
    String status(bool selected, bool empty) =>
        selected ? 'accepted' : (empty ? 'missing' : 'needs_confirmation');
    return {
      'rows': [
        for (final row in layout)
          {
            'text': row.text,
            'normalized': _normalize(row.text),
            'role': _posTotal.hasMatch(_normalize(row.text))
                ? _Role.total.name
                : _role(_normalize(row.text)).name,
            'box': row.bounds.toJson(),
            'lineIds': row.lineIds.toList(),
          },
      ],
      'statuses': {
        'amount': amountConflicts.isNotEmpty
            ? 'conflicting'
            : status(suggestedAmount != null, amounts.isEmpty),
        'day': status(suggestedDate != null, dates.isEmpty),
        'time': status(
          suggestedDate?.value.hasTime == true,
          !dates.any((item) => item.value.hasTime),
        ),
        'merchant': status(suggestedMerchant != null, merchants.isEmpty),
      },
      'conflicts': amountConflicts,
      'provisional': provisional,
      'foreignCurrency': hasForeignCurrency,
      'amountCandidates': [
        for (final item in amounts)
          candidate(item, item.value, item == suggestedAmount),
      ],
      'dateCandidates': [
        for (final item in dates)
          candidate(item, {
            'day': item.value.day,
            'time': item.value.hasTime
                ? item.value.wallClock.toIso8601String().substring(11, 19)
                : null,
          }, item == suggestedDate),
      ],
      'merchantCandidates': [
        for (final item in merchants)
          candidate(item, item.value, item == suggestedMerchant),
      ],
      'dueDateCandidates': [
        for (final item in dueDates)
          candidate(item, item.value.day, item == suggestedDueDate),
      ],
    };
  }

  static ReceiptCandidate<T>? _suggest<T>(
    List<ReceiptCandidate<T>> candidates,
    int minimum,
  ) {
    if (candidates.isEmpty || candidates.first.score < minimum) return null;
    if (candidates.length > 1 &&
        candidates.first.score - candidates[1].score < 3) {
      return null;
    }
    return candidates.first;
  }
}

class ReceiptParser {
  const ReceiptParser();

  ReceiptReading parse(List<ReceiptLine> input) {
    final layout = reconstructReceiptRows(input);
    final rows = layout.map((row) => row.text).toList();
    final amountRows = <(int, _Role, String, ReceiptRow, ReceiptRow?)>[];
    final dates = <ReceiptCandidate<ReceiptDate>>[];
    final dueDates = <ReceiptCandidate<ReceiptDate>>[];
    final merchants = <ReceiptCandidate<String>>[];
    var foreign = false;
    var foreignTotal = false;
    var vndTotal = false;
    final tableTotals = <int>{};
    // Position among rows with words, so logo marks do not push the seller
    // name down the list.
    var textIndex = 0;
    for (var i = 0; i < rows.length; i++) {
      final line = rows[i];
      final normalized = _normalize(line);
      foreign |= _foreign.hasMatch(line);
      final row = layout[i];
      final next = i + 1 < layout.length && row.immediatelyAbove(layout[i + 1])
          ? layout[i + 1]
          : null;
      final datesHere = [
        ..._datesForRow(row, next, i == 0 ? null : layout[i - 1]),
        ..._datesBelow(layout, i),
      ];
      for (final date in datesHere) {
        (date.value.source == ReceiptDateSource.due ? dueDates : dates).add(
          date,
        );
      }
      final abbreviation = _posTotal.hasMatch(normalized);
      final role = abbreviation ? _Role.total : _role(normalized);
      var values = _amountTokens(
        abbreviation
            ? line.replaceFirst(_posTotalQuantity, '')
            : role.isTotal
            ? line.replaceFirstMapped(_countColumn, (m) => m[1]!)
            : line,
        allowSmall: role != _Role.unknown && !abbreviation,
        allowNegative: role == _Role.discount,
        labeledTotal: role.isTotal,
      );
      if (role.isTotal) {
        foreignTotal |= _foreign.hasMatch(line);
        vndTotal |= values.isNotEmpty && _vnd.hasMatch(line);
        final whole = _tableTotal(values);
        if (whole != null) {
          if (values.length > 1) tableTotals.add(whole);
          values = [whole];
        }
      }
      if (role.isTotal && values.isEmpty) {
        final below = _amountBelow(layout, i) ?? _paidAmountAbove(layout, i);
        if (below != null) {
          amountRows.add((
            below.$1,
            role,
            '$line · ${below.$2.text}',
            row,
            below.$2,
          ));
          continue;
        }
      }
      // When a heading stands alone, allow the adjacent number-only row.
      if (role != _Role.unknown &&
          role != _Role.item &&
          values.isEmpty &&
          next != null &&
          _pureAmount.hasMatch(_moneyText(next.text))) {
        final below = _amountTokens(
          next.text,
          allowSmall: !abbreviation,
          labeledTotal: role.isTotal,
        );
        if (below.length == 1) {
          amountRows.add((
            below.single,
            role,
            '$line · ${next.text}',
            row,
            next,
          ));
        }
      }
      if (role.isTotal && values.length > 1) {
        // Multiple values sharing a total heading need user review.
        for (final value in values) {
          amountRows.add((value, _Role.unknown, line, row, null));
        }
      } else if (role != _Role.item) {
        for (final value in values) {
          amountRows.add((value, role, line, row, null));
        }
      }
      final seller = _merchant(
        line,
        normalized,
        textIndex,
        datesHere.isNotEmpty,
      );
      if (RegExp(r'[a-z]{3}').hasMatch(normalized.replaceAll(' ', '')) &&
          !_genericHeading.hasMatch(normalized)) {
        textIndex++;
      }
      // The buyer is also a company; only the first sign names the seller.
      if (seller != null &&
          !(seller.score == 6 && merchants.any((item) => item.score == 6))) {
        merchants.add(
          ReceiptCandidate(
            seller.value,
            seller.line,
            seller.score,
            seller.reason,
            role: 'merchant',
            bounds: row.bounds,
            lineIds: row.lineIds.toList(),
          ),
        );
      }
    }

    // The value of a deadline box can also sit on a row of unrelated text.
    dates.removeWhere(
      (date) =>
          date.score < 9 &&
          dueDates.any((due) => due.value.day == date.value.day),
    );

    // A foreign conversion line does not change a total printed in dong.
    if (vndTotal && !foreignTotal) foreign = false;

    // "Tổng: 590" beside a real total counts units, not money.
    final largest = amountRows
        .where((entry) => entry.$2.isTotal)
        .fold(0, (int value, entry) => math.max(value, entry.$1));
    if (largest >= 1000) {
      amountRows.removeWhere((entry) => entry.$2.isTotal && entry.$1 < 1000);
    }

    // Chat shows the printed total and the paid amount side by side. Read them
    // from the original labels, before generic totals are reclassified below.
    final printedGross = {
      for (final entry in amountRows)
        if (entry.$2 == _Role.grossTotal) entry.$1,
    };

    // A generic total ("Tổng tiền", "Tổng cộng") may be printed before a
    // discount. When a final payment label shows another value, read the
    // generic one as the gross amount and let arithmetic decide.
    final finalValues = {
      for (final entry in amountRows)
        if (entry.$2 == _Role.total || entry.$2 == _Role.due) entry.$1,
    };
    var grossDiffers = false;
    final lastGross = amountRows.lastIndexWhere(
      (entry) => entry.$2 == _Role.grossTotal,
    );
    // A discount below the only total means the payable line was not read.
    final discountAfterGross =
        finalValues.isEmpty &&
        lastGross >= 0 &&
        amountRows.skip(lastGross).any((entry) => entry.$2 == _Role.discount);
    final strongTotals = {
      ...finalValues,
      for (final entry in amountRows)
        if (entry.$2 == _Role.grossTotal || entry.$2 == _Role.paid) entry.$1,
    };
    // A tax, fee or discount line counts even when its value was not read.
    final adjusted = rows.any((row) {
      final text = _normalize(row);
      return RegExp(r'[\d:]').hasMatch(text) &&
          const {_Role.tax, _Role.fee, _Role.discount}.contains(_role(text));
    });
    for (var i = 0; i < amountRows.length; i++) {
      final (value, role, line, row, linked) = amountRows[i];
      if (role != _Role.goodsTotal) continue;
      final total = strongTotals.isEmpty
          ? !adjusted
          : strongTotals.contains(value);
      amountRows[i] = (
        value,
        total ? _Role.total : _Role.subtotal,
        line,
        row,
        linked,
      );
    }
    for (var i = 0; i < amountRows.length; i++) {
      final (value, role, line, row, linked) = amountRows[i];
      if (role != _Role.grossTotal) continue;
      final differs = finalValues.isNotEmpty && !finalValues.contains(value);
      grossDiffers |= differs;
      amountRows[i] = (
        value,
        differs ? _Role.subtotal : _Role.total,
        line,
        row,
        linked,
      );
    }

    int? one(_Role role) {
      final values = amountRows
          .where((entry) => entry.$2 == role)
          .map((entry) => entry.$1)
          .toSet();
      return values.length == 1 ? values.single : null;
    }

    final subtotal = one(_Role.subtotal);
    final discount = one(_Role.discount);
    final tax = one(_Role.tax);
    final fee = one(_Role.fee);
    final cash = one(_Role.cash);
    final change = one(_Role.change);
    final hadTaxOrFee = amountRows.any(
      (value) =>
          value.$2 == _Role.tax ||
          value.$2 == _Role.fee ||
          value.$2 == _Role.included,
    );
    final ambiguousAdjustment =
        <(_Role, int?)>[
          (_Role.discount, discount),
          (_Role.tax, tax),
          (_Role.fee, fee),
        ].any(
          (pair) =>
              pair.$2 == null && amountRows.any((entry) => entry.$2 == pair.$1),
        );
    final included = rows.any((line) => _included.hasMatch(_normalize(line)));
    final itemSum =
        !amountRows.any((entry) => entry.$2 == _Role.discount) &&
            !hadTaxOrFee &&
            !included
        ? _verifiedItemSum(rows)
        : null;
    final cashTotal = cash != null && change != null && cash > change
        ? cash - change
        : null;
    bool paidHeading(String line) =>
        _paidHeading.hasMatch(_repairLabelWords(_normalize(line)));
    int? only(Iterable<int> values) {
      final unique = values.toSet();
      return unique.length == 1 ? unique.single : null;
    }

    final printedTotals = [
      for (final entry in amountRows)
        if (entry.$2 == _Role.total && !paidHeading(entry.$3)) entry.$1,
    ];
    final printedTotal = printedTotals.isNotEmpty
        ? only(printedTotals)
        : one(_Role.due) ?? only(printedGross);
    final paid = only([
      for (final entry in amountRows)
        if (entry.$2 == _Role.paid ||
            (entry.$2 == _Role.total && paidHeading(entry.$3)))
          entry.$1,
    ]);
    final handedOver =
        cash ??
        only([
          for (final entry in amountRows)
            if (_cashHeading.hasMatch(_normalize(entry.$3))) entry.$1,
        ]);
    final cashPaid = handedOver != null && change != null && handedOver > change
        ? handedOver - change
        : null;
    final paidAmount = paid != null && cashPaid != null && paid != cashPaid
        ? null
        : paid ?? cashPaid;
    final calculated =
        subtotal != null &&
            !ambiguousAdjustment &&
            !included &&
            (discount != null || hadTaxOrFee)
        ? subtotal - (discount ?? 0) + (tax ?? 0) + (fee ?? 0)
        : null;
    final explicitTotals = amountRows
        .where((entry) => entry.$2.isTotal)
        .map((entry) => entry.$1)
        .toSet();
    final amounts = <ReceiptCandidate<int>>[];
    final conflicts = [
      if (explicitTotals.length > 1) 'Các dòng tổng ghi số tiền khác nhau.',
      if (cashTotal != null && calculated != null && cashTotal != calculated)
        'Hai phép kiểm tra số học cho kết quả khác nhau.',
      if (explicitTotals.isNotEmpty &&
          ((cashTotal != null && !explicitTotals.contains(cashTotal)) ||
              (calculated != null && !explicitTotals.contains(calculated))))
        'Tổng ghi trên phiếu lệch với phép đối chiếu số học.',
      if (discountAfterGross && calculated == null && cashTotal == null) 'Có khoản giảm giá sau dòng tổng nhưng chưa đọc được số phải thanh toán.',
      if (grossDiffers && calculated == null) 'Tổng tiền và số phải thanh toán khác nhau, chưa đọc được khoản điều chỉnh.',
    ];
    for (final (value, role, line, row, linkedRow) in amountRows) {
      if (!role.isTotal && role != _Role.unknown) continue;
      final reasons = <String>[];
      final evidence = <String, int>{'printedValue': 1};
      if (role.isTotal) {
        evidence['totalLabel'] = 8;
        reasons.add('Nhãn tổng thanh toán');
      }
      if (value == cashTotal) {
        evidence['cashMinusChange'] = 7;
        reasons.add('Khớp khách đưa trừ tiền thừa');
      }
      if (tableTotals.contains(value) && role.isTotal) {
        evidence['tableColumns'] = 3;
        reasons.add('Khớp cột trước thuế cộng thuế');
      }
      // Several values beside a total label: list them first for review.
      if (role == _Role.unknown && _role(_normalize(line)).isTotal) {
        evidence['totalRow'] = 4;
      }
      if (role == _Role.unknown && _paymentLine.hasMatch(_normalize(line))) {
        evidence['paymentLine'] = 2;
      }
      if (value == calculated) {
        evidence['subtotalAdjustments'] = 5;
        reasons.add('Khớp phép tính từ các dòng tổng kết');
      }
      if (value == itemSum) {
        evidence['verifiedItemSum'] = 7;
        reasons.add('Khớp tổng các dòng hàng đã kiểm tra');
      }
      if (cashTotal != null && value != cashTotal) {
        evidence['cashConflict'] = -5;
      }
      if (calculated != null && value != calculated) {
        evidence['subtotalConflict'] = -4;
      }
      var score = evidence.values.reduce((a, b) => a + b);
      if (explicitTotals.isNotEmpty && !explicitTotals.contains(value)) {
        final capped = math.min(score, 7);
        if (capped != score) evidence['explicitTotalCap'] = capped - score;
        score = capped;
      }
      amounts.add(
        ReceiptCandidate(
          value,
          line,
          score,
          reasons.isEmpty
              ? 'Số tiền đọc được trên hóa đơn'
              : reasons.join(' · '),
          role: role.name,
          bounds: linkedRow == null
              ? row.bounds
              : row.bounds.union(linkedRow.bounds),
          lineIds: [...row.lineIds, ...?linkedRow?.lineIds],
          evidence: Map.unmodifiable(evidence),
        ),
      );
    }
    return ReceiptReading(
      amounts: _rank(amounts, (v) => v),
      dates: _rank(dates, (v) => (v.wallClock, v.hasTime)),
      dueDates: _rank(dueDates, (v) => v.wallClock),
      merchants: _rank(merchants, (v) => _normalize(v)),
      hasForeignCurrency: foreign,
      invoiceIdentity: _invoiceIdentity(rows),
      layout: layout,
      amountConflicts: List.unmodifiable(conflicts),
      provisional: rows.any((row) => _provisional.hasMatch(_normalize(row))),
      printedTotal: printedTotal,
      paidAmount: paidAmount,
    );
  }
}

final _paidHeading = RegExp(r'^\W*(?:so )?(?:tien )?thanh toan\b');
final _cashHeading = RegExp(r'^\W*tien mat\s*:');

/// An item count between a total label and its amount, in its own column.
final _countColumn = RegExp(
  r'^([^\d]*)\d{1,3}(?:\s{2,}|\s*(?:sp|món|mặt hàng|sản phẩm)\s+)(?=\d{1,3}(?:[., ]\d{3})+)',
  caseSensitive: false,
);
final _vnd = RegExp(
  r'[VU]N[DĐÐ]|₫|\d\s*(?:đồng|đ)(?=\W|$)',
  caseSensitive: false,
);
final _paymentLine = RegExp(
  r'^\W*(?:tien )?(?:khach tra|tien mat|the ngan hang|chuyen khoan|the visa)\b',
);

/// The payable value of a table total row: before tax, tax, after tax.
int? _tableTotal(List<int> values) {
  if (values.isEmpty) return null;
  if (values.toSet().length == 1) return values.first;
  if (values.length == 3) {
    final [net, tax, whole] = values;
    // Rounded decimals may differ by one dong.
    if (tax < net && (net + tax - whole).abs() <= 1) return whole;
  }
  return null;
}

/// Lines starting under [heading] in the same column, for side boxes whose
/// value row is shared with unrelated text on the left.
Iterable<(ReceiptLine, ReceiptRow)> _columnBelow(
  List<ReceiptRow> layout,
  int index,
  ReceiptLine heading,
) sync* {
  final height = heading.bottom - heading.top;
  for (final row in layout.skip(index + 1).take(3)) {
    for (final line in row.lines) {
      if ((line.left - heading.left).abs() <= height * 2 &&
          line.top >= heading.bottom - height * 0.3 &&
          line.top - heading.bottom <= height * 2) {
        yield (line, row);
      }
    }
  }
}

(int, ReceiptRow)? _amountBelow(List<ReceiptRow> layout, int index) {
  for (final heading in layout[index].lines) {
    if (!_role(_normalize(heading.text)).isTotal) continue;
    for (final (line, row) in _columnBelow(layout, index, heading)) {
      // Require a currency word: table headings also stand above numbers.
      if (!_vnd.hasMatch(line.text) || !_pureAmount.hasMatch(line.text)) {
        continue;
      }
      final values = _amountTokens(line.text, labeledTotal: true);
      if (values.length == 1) return (values.single, row);
    }
  }
  return null;
}

/// On a curled receipt the total can sit a little above its heading. Use it
/// only when a payment line below repeats the same value.
(int, ReceiptRow)? _paidAmountAbove(List<ReceiptRow> layout, int index) {
  if (index == 0) return null;
  final above = layout[index - 1];
  if (!above.immediatelyAbove(layout[index]) ||
      !_pureAmount.hasMatch(above.text) ||
      (index + 1 < layout.length &&
          _pureAmount.hasMatch(layout[index + 1].text))) {
    return null;
  }
  final values = _amountTokens(above.text);
  if (values.length != 1) return null;
  final paid = layout
      .skip(index + 1)
      .take(4)
      .any(
        (row) =>
            _paymentLine.hasMatch(_normalize(row.text)) &&
            _amountTokens(row.text).contains(values.single),
      );
  return paid ? (values.single, above) : null;
}

List<ReceiptCandidate<ReceiptDate>> _datesBelow(
  List<ReceiptRow> layout,
  int index,
) => [
  for (final heading in layout[index].lines)
    if (_dueLabel.hasMatch(_repairLabelWords(_normalize(heading.text))) &&
        _dateHeading.hasMatch(_repairLabelWords(_normalize(heading.text))))
      for (final (line, _) in _columnBelow(layout, index, heading))
        if (_datePattern.firstMatch(_dateText(_normalize(line.text)))?.start ==
            0)
          for (final date in _dates(
            '${heading.text} · ${line.text}',
            '${_repairLabelWords(_normalize(heading.text))} '
                '${_dateText(_normalize(line.text))}',
          ))
            ReceiptCandidate(
              date.value,
              date.line,
              date.score,
              date.reason,
              role: date.value.source.name,
              bounds: heading.bounds.union(line.bounds),
              lineIds: [?heading.id, ?line.id],
              evidence: {'dateContext': date.score},
            ),
];

String? _invoiceIdentity(List<String> rows) {
  String? unique(RegExp pattern) {
    final values = {
      for (final row in rows)
        for (final match in pattern.allMatches(_normalize(row)))
          match.group(1)!,
    };
    return values.length == 1 ? values.single : null;
  }

  final taxId = unique(
    RegExp(r'\b(?:mst|ma so thue)\s*[:.]\s*(\d{10}(?:-\d{3})?)(?![\d-])'),
  );
  final series = unique(
    RegExp(
      r'\b(?:ky hieu)(?: hoa don)?\s*[:.]\s*([a-z0-9][a-z0-9/-]{2,15})(?![a-z0-9/-])',
    ),
  );
  final invoice = unique(
    RegExp(r'\b(?:so hoa don|invoice no)\s*[:.]\s*(\d{1,14})(?!\d)'),
  );
  if (taxId == null || series == null || invoice == null) return null;
  return '$taxId|$series|$invoice';
}

List<ReceiptCandidate<T>> _rank<T>(
  List<ReceiptCandidate<T>> input,
  Object Function(T) key,
) {
  final byValue = <Object, ReceiptCandidate<T>>{};
  for (final item in input) {
    final id = key(item.value);
    if ((byValue[id]?.score ?? -100) < item.score) byValue[id] = item;
  }
  return List.unmodifiable(
    byValue.values.toList()..sort((a, b) => b.score.compareTo(a.score)),
  );
}

String _normalize(String value) {
  const letters = {
    // The Latin model also returns look-alikes from other alphabets, such as
    // `TÖNG` for `TỔNG`.
    'a': 'àáạảãâầấậẩẫăằắặẳẵäåāǎą',
    'e': 'èéẹẻẽêềếệểễëēėěę',
    'i': 'ìíịỉĩïîīįı',
    'o': 'òóọỏõôồốộổỗơờớợởỡöőōŏøð',
    'u': 'ùúụủũưừứựửữüűůūŭų',
    'y': 'ỳýỵỷỹÿ',
    'd': 'đďɖ',
    'n': 'ńňñņ',
    's': 'śšşș',
    't': 'ťţț',
    'l': 'łľļĺ',
    'g': 'ğģġ',
  };
  var result = value.toLowerCase();
  for (final entry in letters.entries) {
    result = result.replaceAll(RegExp('[${entry.value}]'), entry.key);
  }
  return result
      .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

enum _Role {
  total,
  due,
  paid,
  subtotal,
  discount,
  tax,
  fee,
  cash,
  change,
  included,
  item,

  /// "Tổng tiền", "Tổng cộng": a total that may come before a discount.
  grossTotal,

  /// "Thành tiền", "Cộng tiền bán hàng hóa": the total only when nothing
  /// else on the receipt adjusts it.
  goodsTotal,
  unknown;

  bool get isTotal =>
      this == total ||
      this == due ||
      this == paid ||
      this == grossTotal ||
      this == goodsTotal;
}

final _genericHeading = RegExp(r'^(hoa don|phieu|bien lai)\b');

/// Words used by amount and date labels. OCR often swaps one look-alike
/// character, as in `tlền` or `T0NG`; such a word is repaired only when the
/// swap yields a label word.
const _labelWords = {
  'tong',
  'tien',
  'thanh',
  'toan',
  'cong',
  'phai',
  'tra',
  'khach',
  'can',
  'thu',
  'thuc',
  'giam',
  'gia',
  'chiet',
  'khau',
  'thue',
  'hoa',
  'don',
  'hang',
  'ngay',
  'lap',
  'han',
  'dua',
  'thua',
  'total',
  'amount',
  'due',
};
const _lookAlikes = [
  ('l', 'i'),
  ('i', 'l'),
  ('1', 'i'),
  ('1', 'l'),
  ('0', 'o'),
  ('5', 's'),
  ('rn', 'm'),
  ('cl', 'd'),
  ('e', 'c'),
  ('c', 'e'),
  ('m', 'n'),
];

String _repairLabelWords(String normalized) =>
    normalized.replaceAllMapped(RegExp(r'[a-z0-9]+'), (match) {
      final word = match.group(0)!;
      if (_labelWords.contains(word) ||
          RegExp(r'[a-z]').allMatches(word).length < 2) {
        return word;
      }
      for (final (from, to) in _lookAlikes) {
        for (
          var at = word.indexOf(from);
          at >= 0;
          at = word.indexOf(from, at + 1)
        ) {
          final repaired = word.replaceRange(at, at + from.length, to);
          if (_labelWords.contains(repaired)) return repaired;
        }
      }
      return word;
    });

final _included = RegExp(r'da (gom|bao gom) (thue|vat)|tax included');
final _provisional = RegExp(
  r'\b(phieu tam tinh|hoa don tam tinh|pro forma|chua thanh toan|unpaid)\b',
);
// A symbol must stand next to a separate number: OCR also returns `$` for a
// stray `S`, `5` or `8` inside phone numbers and item names.
final _foreign = RegExp(
  r'\b(?:USD|EUR|JPY|CNY|KRW|THB|GBP)\b'
  r'|(?<![\p{L}\d.,/-])[€£¥$]\s?\d|\d\s?[€£¥$](?=\s|$)',
  unicode: true,
  caseSensitive: false,
);
final _pureAmount = RegExp(
  r'^\s*(?:[VU]N[DĐ]\s*)?[\d., ]+(?:\s*(?:VND|VNĐ|₫|đồng|đ))?\s*$',
  caseSensitive: false,
);
final _phoneOrId = RegExp(
  r'\b(?:mst|ma so thue|dien thoai|hotline|tel|sdt|so hoa don|so phieu|ky hieu|invoice no|qr|ma giao dich|ma don|ma so|serial)\b'
  r'|\b(?:dt|ot)\s*[:.]\s*(?=\+?\d)'
  r'|^(?:so|s[06]|so\s*hd)\s*[:.]?\s*(?=\d)',
);
final _address = RegExp(
  r'^\s*(?:dia chi|d/c|dc)\s*[:.]|\b(?:tp\.?|thanh pho)\s+'
  r'|\b(?:p|q)\s*\.\s*\d',
);
final _itemNumber = RegExp(r'^\d+(?:[.,]\d+)?\s*x\s*[a-z]|^\d+[.)]\s*[a-z]');
final _posTotal = RegExp(r'^t(?:\s*\.\s*|\s+)cong\b');
// A POS total may include the item count before the final money column.
// Strip that column before parsing so "9 225,000" isn't read as 9,225,000.
final _posTotalQuantity = RegExp(r'^[^\d]*\d{1,3}\s+(?=\d{1,3}[.,]\d{3}\b)');
_Role _role(String normalized) {
  final line = _repairLabelWords(normalized)
      .replaceAll(RegExp(r'\bs0\b'), 'so')
      .replaceAll(RegExp(r'\bt[08]ng\b'), 'tong')
      .replaceAll(RegExp(r'\b[tl][\s.]{0,2}toan\b'), 'thanh toan')
      .replaceAll(RegExp(r'\btong tie\w\b'), 'tong tien');
  if (_wordsOrAccount.hasMatch(line)) return _Role.item;
  // "Tổng cộng (đã gồm VAT)" is a total; "Giá đã gồm thuế" is a remark.
  if ((_included.hasMatch(line) ||
          RegExp(r'(?<!chua )\bbao go\w (?:thue|vat|gtgt)\b').hasMatch(line)) &&
      !RegExp(r'^\W*tong (?:cong|so|tien|gia tri|thanh toan)\b')
          .hasMatch(line)) {
    return _Role.included;
  }
  if (RegExp(
    r'\b(tien thua|tien tra lai|thoi lai|tien thoi|tien tra khach|change)\b',
  ).hasMatch(line)) {
    return _Role.change;
  }
  if (RegExp(r'\btong (?:cong )?(?:so )?(?:tien )?(?:thue|vat)\b|\btotal vat\b')
      .hasMatch(line)) {
    return _Role.tax;
  }
  // "Tổng tiền đã giảm" is the discount. "Tổng tiền (đã giảm)" is a total.
  if (RegExp(
    r'\btong (?:cong )?(?:so )?(?:tien )?(?:(?:da|a) )?'
    r'(?:giam|chiet khau|khuyen mai|uu dai)\b',
  ).hasMatch(line)) {
    return _Role.discount;
  }
  if (RegExp(
    r'\b(khach dua|tien khach dua|cash tendered|cash received|tien nhan)\b',
  ).hasMatch(line)) {
    return _Role.cash;
  }
  if (RegExp(
    r'^\W*(?:cong|tong) tien (?:ban )?hang\b(?!.*\b(?:truoc|chua)\b)'
    r'|^\W*thanh tien\s*(?:\((?:vnd|vn|dong|d)\))?\s*[:.]?\s*(?=\d)',
  ).hasMatch(line)) {
    return _Role.goodsTotal;
  }
  if (RegExp(
    r'\b(tam tinh|subtotal|sub total|tong tien hang|cong tien hang|cong hang|truoc thue'
    r'|chua (?:co |gom |bao gom )?(?:thue|vat|gtgt))\b'
    r'|^tien hang\b',
  ).hasMatch(line)) {
    return _Role.subtotal;
  }
  if (RegExp(
    r'\b(con phai thu|con phai tra|amount due|balance due|total due)\b',
  ).hasMatch(line)) {
    return _Role.due;
  }
  if (RegExp(
    r'\b(?:tong da thanh toan|so tien da thanh toan|amount paid|paid amount)\b'
    r'|^da thanh toan\b',
  ).hasMatch(line)) {
    return _Role.paid;
  }
  // Final amount the customer pays.
  if (RegExp(
    r'\b(tong (?:cong |so |gia tri )?(?:tien )?(?:(?!da |chua )\w{2,6} )?thanh toan'
    r'|khach (?:can|phai) tra|phai (?:tra|thanh toan)|can thanh toan|thuc thu|can thu'
    r'|tong (?:cong |so )?(?:tien )?sau (?:giam gia|uu dai|chiet khau|thue)'
    r'|cong sau giam gia|amount due|amount payable|grand total|total due'
    r'|total payment|net total)\b'
    // A bare payment heading, not a payment method such as "qua thẻ".
    r'|^(?:so )?(?:tien )?thanh toan\b(?!\s*(?:qua|bang|the\b|truoc|ngay|han|tien mat|chuyen khoan|online|vi\b|momo|vnpay|zalopay))',
  ).hasMatch(line)) {
    return _Role.total;
  }
  // A total that some receipts print before discounts.
  if (RegExp(
    r'\b(tong cong(?! ty\b)|tong tien|tong hoa don|tong gia tri|total amount)\b'
    r'|^tong\s*[:.]?\s*(?=\d)|^total\b',
    // "Tổng 2SP" keeps its item count inside the label.
  ).hasMatch(line)) {
    return _Role.grossTotal;
  }
  if (RegExp(
    r'\b(giam gia|chiet khau|uu dai|khuyen mai|voucher|coupon|discount)\b',
  ).hasMatch(line)) {
    return _Role.discount;
  }
  if (RegExp(r'\b(thue|vat|tax)\b').hasMatch(line)) return _Role.tax;
  if (RegExp(r'\b(phu phi|phi dich vu|service charge)\b').hasMatch(line)) {
    return _Role.fee;
  }
  if (_phoneOrId.hasMatch(line) ||
      _address.hasMatch(line) ||
      _itemNumber.hasMatch(line) ||
      RegExp(
        r'\b(don gia|so luong|dat coc|hoan tien|da thanh toan|ngay|date|han thanh toan)\b',
      ).hasMatch(line)) {
    return _Role.item;
  }
  return _Role.unknown;
}

/// Amounts in words, tax codes and bank accounts carry no money value.
final _wordsOrAccount = RegExp(
  r'\b(viet bang ch\w*|bang chu|in words|ma so thu\w|mst|tax code'
  r'|ma (?:cua )?co quan thue|ma cqt|so tai khoan|account no|bank account)\b'
  // The e-invoice note on the 20% VAT cut, already part of the total.
  r'|\bda giam\b.*\b(?:tuong|muc ty le|nghi quyet)\b',
);

final _quantityHeading = RegExp(r'\b(sl|so luong|qty)\b');
final _unitPriceHeading = RegExp(r'\b(dg|don gia|unit price)\b');
final _lineTotalHeading = RegExp(r'\b(t[ .]*tien|thanh tien|line total)\b');

int? _verifiedItemSum(List<String> rows) {
  final header = rows.indexWhere((line) {
    final text = _normalize(line);
    return _quantityHeading.hasMatch(text) &&
        _unitPriceHeading.hasMatch(text) &&
        _lineTotalHeading.hasMatch(text);
  });
  if (header < 0) return null;
  var sum = 0;
  var count = 0;
  for (final line in rows.skip(header + 1)) {
    final normalized = _normalize(line);
    if (_pureAmount.hasMatch(line) || _role(normalized).isTotal) break;
    if (!RegExp(r'[a-z]').hasMatch(normalized)) return null;
    final values = _amountTokens(line, allowSmall: true);
    if (values.length < 3) return null;
    final [quantity, unitPrice, total] = values.sublist(values.length - 3);
    if (quantity > 1000 || quantity * unitPrice != total) return null;
    sum += total;
    count++;
  }
  return count >= 2 ? sum : null;
}

// A colon only blocks a number when it follows a digit, as in a clock, so
// `Tổng:90.000` still reads while `12:30` does not.
final _moneyPattern = RegExp(
  r'(?<![\d.,/-])(?<!\d:)[-−]?\s*\d{1,3}(?:(?:[.,]|[ \u00a0])\d{3})+(?:[.,]00)?(?![\d.,:/%-])|(?<![\d.,/-])(?<!\d:)[-−]?\s*\d+(?:[.,]00)?(?![\d.,:/%-])',
);
final _labeledMoneyPattern = RegExp(
  r'(?<![\d.,/-])(?<!\d:)[-−]?\s*\d+(?:\s*[.,]\s*\d{3})+(?:[.,]00)?(?![\d.,:/%-])|'
  '${_moneyPattern.pattern}',
);

/// Repairs money as OCR and people write it before reading values.
/// `9O.000` → `90.000` (letter O inside a grouped number) and
/// `90k` / `1,5K` → `90.000` / `1.500`.
///
/// Grouped amounts with real decimals, `144,408.20`, round to whole dong.
String _moneyText(String line) => line
    // A digit read inside a word, `T8ng cộng`, is not money.
    .replaceAll(RegExp(r'(?<=[A-Za-zÀ-ỹ])\d(?=[A-Za-zÀ-ỹ])'), '')
    .replaceAllMapped(
      RegExp(
        r'(?<![\d.,])(?:(\d{1,3}(?:,\d{3})+)\.(\d{2})|(\d{1,3}(?:\.\d{3})+),(\d{2}))(?![\d.,])',
      ),
      (match) {
        final whole = match.group(1) ?? match.group(3)!;
        final decimals = int.parse(match.group(2) ?? match.group(4)!);
        if (decimals == 0) return match.group(0)!;
        final value = int.parse(whole.replaceAll(RegExp(r'\D'), ''));
        return _groupThousands(value + (decimals >= 50 ? 1 : 0));
      },
    )
    .replaceAllMapped(
      RegExp(r'([.,]\d{3}[.,])(?:0[OoD]|[OoD]0)(?![A-Za-z\d])'),
      (match) => '${match[1]}00',
    )
    .replaceAllMapped(
      RegExp(r'(?<![A-Za-z\d])[\dOo]{1,4}(?:[.,][\dOo]{3})+(?![A-Za-z\d])'),
      (match) {
        final token = match.group(0)!;
        return RegExp(r'\d').hasMatch(token)
            ? token.replaceAll(RegExp('[Oo]'), '0')
            : token;
      },
    )
    .replaceAllMapped(
      RegExp(r'(?<![\d.,])(\d{1,4})(?:[.,](\d{1,2}))?\s*[kK](?![A-Za-zÀ-ỹđĐ])'),
      (match) {
        final whole = int.parse(match.group(1)!);
        final fraction = match.group(2) ?? '';
        final value =
            whole * 1000 +
            (fraction.isEmpty ? 0 : int.parse(fraction.padRight(3, '0')));
        return _groupThousands(value);
      },
    );

String _groupThousands(int value) {
  final digits = value.toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

List<int> _amountTokens(
  String input, {
  bool allowSmall = false,
  bool allowNegative = false,
  bool labeledTotal = false,
}) {
  final line = _moneyText(input);
  final values = <int>[];
  final pattern = labeledTotal ? _labeledMoneyPattern : _moneyPattern;
  for (final match in pattern.allMatches(line)) {
    var digits = match.group(0)!;
    if (!allowNegative && RegExp(r'^\s*[-−]').hasMatch(digits)) continue;
    if (RegExp(r'[.,]00$').hasMatch(digits)) {
      digits = digits.substring(0, digits.length - 3);
    }
    // Barcodes, phone numbers and receipt numbers are printed ungrouped.
    if (!labeledTotal &&
        RegExp(r'^\s*[-−]?\s*(?:0\d+|\d{8,})$').hasMatch(digits)) {
      continue;
    }
    final value = int.tryParse(digits.replaceAll(RegExp(r'\D'), ''));
    // Small unmarked values commonly represent quantity or item counts.
    final unit = RegExp(
      r'^\s*(VND|VNĐ|₫|đồng|đ)(?=\s|[.,;:]|$)',
      caseSensitive: false,
    ).hasMatch(line.substring(match.end));
    if (value != null &&
        value > 0 &&
        value <= 999999999999 &&
        (allowSmall || value >= 1000 || unit)) {
      values.add(value);
    }
  }
  return values;
}

final _datePattern = RegExp(
  r'\b(?<!\d:)(?:(\d{1,2})[./-](\d{1,2})[./-](\d{4}|\d{2})|(\d{4})-(\d{1,2})-(\d{1,2}))(?!\d)'
  r'(?:\s*[t,·-]?\s*(?:(?:gio(?: in| lap| xuat)?|time)\s*[:.]?\s*)?(\d{1,2})[:h](\d{2})(?::(\d{2}))?(?![\d:])'
  // OCR may drop the separators. Read a compact clock only after a time label.
  r'|\s*(?:gio(?: in| lap| xuat)?|time)\s*[:.]?\s*(\d{2})(\d{2})(\d{2})?(?!\d))?',
);
final _dateLabel = RegExp(
  r'\b(ngay lap|ngay hoa don|invoice date|ngay xuat|ngay in|print(?:ed)?(?: on| date)?|'
  r'han thanh toan|han dong(?: tien)?|han nop(?: tien)?|thanh toan truoc(?: ngay)?|'
  r'payment due|due date|ngay het han|gio vao|gio ra|ngay mua|purchase date|'
  r'ngay thanh toan|payment date|ngay|date)\b',
);
final _dueLabel = RegExp(
  r'^(?:han (?:thanh toan|dong|nop)|thanh toan truoc|payment due|due date|ngay het han)',
);

/// Rewrites date spellings the pattern does not read directly:
/// `Ngày 24 tháng 03 năm 2024` (e-invoice issue date) and `24 / 03 / 2024`.
String _dateText(String normalized) => normalized
    // Letters read inside a date: `tháng 0l`, `09.10.2C20`.
    .replaceAllMapped(
      RegExp(r'\b(ngay|thang) ([0-3])([lio])\b'),
      (m) => '${m[1]} ${m[2]}${m[3] == 'o' ? '0' : '1'}',
    )
    .replaceAllMapped(
      RegExp(r'\b(\d{1,2}[./-]\d{1,2}[./-]2)[co](\d{2})\b'),
      (m) => '${m[1]}0${m[2]}',
    )
    .replaceAllMapped(
      RegExp(r'\b(ngay\W{1,3})(\d{2})(\d{2})[./](20\d{2})\b'),
      (m) => '${m[1]}${m[2]}/${m[3]}/${m[4]}',
    )
    .replaceAllMapped(
      // Bilingual e-invoices add "(Date)", "(month)", "(year)".
      RegExp(
        r'\bngay\s*(?:\([^)]*\)\s*)?(\d{1,2})\s*thang\s*(?:\([^)]*\)\s*)?(\d{1,2})'
        r'\s*nam\s*(?:\([^)]*\)\s*)?(\d{4})\b',
      ),
      (m) => '${m.start == 0 ? 'ngay lap' : 'ngay'} ${m[1]}/${m[2]}/${m[3]}',
    )
    .replaceAllMapped(
      RegExp(r'\b(\d{1,2})\s*(?:thg|thang)\.?\s*(\d{1,2})\s*,\s*(\d{4})\b'),
      (m) => '${m[1]}/${m[2]}/${m[3]}',
    )
    // A lost second separator: `11/082020`, `31/10r2022`.
    .replaceAllMapped(
      RegExp(r'\b(\d{2})/(\d{2})[^\d\s/.-]?(20\d{2})\b'),
      (m) => '${m[1]}/${m[2]}/${m[3]}',
    )
    // A clock right after the date: `10: 15`, `15.37`, and `19 13` when the
    // row has a date label.
    .replaceAllMapped(
      RegExp(r'(\d{4} \d{1,2}):\s(\d{2})(?!\d)'),
      (m) => '${m[1]}:${m[2]}',
    )
    .replaceAllMapped(
      RegExp(r'(\d{1,2}[./-]\d{1,2}[./-]\d{4} \d{2})\.(\d{2})(?![\d.,])'),
      (m) => '${m[1]}:${m[2]}',
    )
    .replaceAllMapped(
      RegExp(
        r'(\bngay(?: ban| lap)?\W{0,3}\d{1,2}[./-]\d{1,2}[./-]\d{4} \d{2}) (\d{2})(?![\d.,])',
      ),
      (m) => '${m[1]}:${m[2]}',
    )
    // One lost separator after a date label: `Ngày: 30 04/2020`.
    .replaceAllMapped(
      RegExp(r'\b(ngay\W{0,3})(\d{2})(?:[ /](\d{2})[/]|[/](\d{2}) )(\d{4})\b'),
      (m) => '${m[1]}${m[2]}/${m[3] ?? m[4]}/${m[5]}',
    )
    .replaceAllMapped(
      RegExp(
        r'(?<![\d.,])(\d{1,2})\s*([./-])\s*(\d{1,2})\s*\2\s*(\d{4}|\d{2})(?![\d.,])',
      ),
      (m) => '${m[1]}${m[2]}${m[3]}${m[2]}${m[4]}',
    );
final _timeRange = RegExp(
  r'^\s*\(\s*(\d{1,2})\s*:?\s*(\d{2})\s*[-–]\s*(\d{1,2})\s*:?\s*(\d{2})\s*\)',
);

/// A clock printed right before the date: `10:43:17 - 15/08/2020`.
final _clockBefore = RegExp(
  r'(?<!\d)(?<!\d:)(\d{1,2}):(\d{2})(?:[:.](\d{2}))?\s*(ch|pm|sa|am)?\s*[-–,]?\s*(?:ngay\s*[:.]?\s*)?$',
);

final _dateHeading = RegExp(
  r'^(?:ngay lap|ngay hoa don|invoice date|ngay xuat|ngay in|ngay mua|ngay thanh toan|'
  r'han thanh toan|due date|ngay|date)\s*[:.]?$',
);
final _clockHeading = RegExp(
  r'^(?:(?:gio(?: in| lap| xuat)?|time)\s*[:.]?\s*)?'
  r'\d{1,2}[:h]\d{2}(?::\d{2})?$'
  r'|^(?:gio(?: in| lap| xuat)?|time)\s*[:.]?\s*\d{4}(?:\d{2})?$',
);

List<ReceiptCandidate<ReceiptDate>> _datesForRow(
  ReceiptRow row,
  ReceiptRow? next,
  ReceiptRow? previous,
) {
  final line = row.text;
  final normalized = _dateText(_normalize(line));
  // "…từ ngày" wrapped onto this row: a period, not the receipt date.
  if (previous != null &&
      RegExp(r'\b(?:tu|den) ngay\w?$').hasMatch(_normalize(previous.text)) &&
      _datePattern.firstMatch(normalized)?.start == 0) {
    return const [];
  }
  final direct = _dates(line, normalized);
  var results = direct;
  ReceiptRow? linked;
  if (next != null) {
    final value = _dateText(_normalize(next.text));
    final splitDate =
        direct.isEmpty &&
        _dateHeading.hasMatch(normalized) &&
        _datePattern.firstMatch(value)?.start == 0;
    final splitTime =
        direct.length == 1 &&
        !direct.single.value.hasTime &&
        _clockHeading.hasMatch(value) &&
        (value.startsWith('gio in') ==
                (direct.single.value.source == ReceiptDateSource.printed) ||
            !value.startsWith('gio'));
    if (splitDate || splitTime) {
      final joined = _dates('$line · ${next.text}', '$normalized $value');
      if (joined.isNotEmpty &&
          (!splitTime || (joined.length == 1 && joined.single.value.hasTime))) {
        results = joined;
        linked = next;
      }
    }
  }
  return [
    for (final result in results)
      ReceiptCandidate(
        result.value,
        result.line,
        result.score,
        result.reason,
        role: result.value.source.name,
        bounds: linked == null ? row.bounds : row.bounds.union(linked.bounds),
        lineIds: [...row.lineIds, ...?linked?.lineIds],
        evidence: {'dateContext': result.score},
      ),
  ];
}

List<ReceiptCandidate<ReceiptDate>> _dates(String line, String normalized) {
  final dates = <ReceiptCandidate<ReceiptDate>>[];
  var previousEnd = 0;
  for (final match in _datePattern.allMatches(normalized)) {
    final prefix = normalized.substring(previousEnd, match.start);
    final labels = _dateLabel.allMatches(prefix).toList();
    var label = labels.lastOrNull?.group(0);
    // "Hạn thanh toán ngày 30/11": the generic word belongs to the label
    // before it.
    if ((label == 'ngay' || label == 'date') &&
        labels.length > 1 &&
        RegExp(r'^[\s:.]*$').hasMatch(
          prefix.substring(labels[labels.length - 2].end, labels.last.start),
        )) {
      label = labels[labels.length - 2].group(0);
    }
    previousEnd = match.end;
    if (label == null && _phoneOrId.hasMatch(normalized)) continue;
    if (label == 'gio vao') continue;
    // Billing periods: "từ 15/04/2019 đến 14/05/2019".
    if (RegExp(
      r'\b(?:tu|den)(?: ngay)?\s*$|\bngay (?:dau|cuoi|bat dau|ket thuc)\b[^\d]*$',
    ).hasMatch(prefix)) {
      continue;
    }
    final shortYear = match.group(3)?.length == 2;
    if (shortYear && label == null && match.group(7) == null) continue;
    final source = switch (label) {
      final value? when _dueLabel.hasMatch(value) => ReceiptDateSource.due,
      'gio ra' => ReceiptDateSource.checkout,
      'ngay in' => ReceiptDateSource.printed,
      final value? when value.startsWith('print') => ReceiptDateSource.printed,
      'ngay mua' || 'purchase date' => ReceiptDateSource.purchase,
      'ngay thanh toan' || 'payment date' => ReceiptDateSource.payment,
      _ when shortYear => ReceiptDateSource.shortYear,
      _ => ReceiptDateSource.document,
    };
    final date = _parseDate(
      match,
      source: source,
      shortYear: shortYear,
      range: _timeRange.firstMatch(normalized.substring(match.end)),
      before: _clockBefore.firstMatch(prefix),
      halfDay: RegExp(r'^\s*(ch|pm|sa|am)\b')
          .firstMatch(normalized.substring(match.end))
          ?.group(1),
    );
    if (date == null) continue;
    final explicit = label != null && label != 'ngay' && label != 'date';
    final score = switch (source) {
      ReceiptDateSource.document => explicit ? 9 : (date.hasTime ? 6 : 4),
      ReceiptDateSource.due => 9,
      ReceiptDateSource.checkout ||
      ReceiptDateSource.purchase ||
      ReceiptDateSource.payment => 3,
      _ => 2,
    };
    dates.add(
      ReceiptCandidate(date, line, score, switch (source) {
        ReceiptDateSource.printed => 'Ngày in',
        ReceiptDateSource.checkout => 'Giờ ra',
        ReceiptDateSource.shortYear => 'Năm in hai chữ số',
        ReceiptDateSource.purchase => 'Ngày mua',
        ReceiptDateSource.payment => 'Ngày thanh toán',
        ReceiptDateSource.due => 'Hạn thanh toán',
        ReceiptDateSource.document =>
          explicit ? 'Ngày lập hóa đơn' : 'Ngày đọc được trên hóa đơn',
      }),
    );
  }
  return dates;
}

ReceiptDate? _parseDate(
  RegExpMatch match, {
  required ReceiptDateSource source,
  required bool shortYear,
  required RegExpMatch? range,
  required RegExpMatch? before,
  required String? halfDay,
}) {
  int part(int index) => int.parse(match.group(index) ?? '0');
  final iso = match.group(4) != null;
  final y = part(iso ? 4 : 3) + (shortYear ? 2000 : 0);
  var m = part(iso ? 5 : 2), d = part(iso ? 6 : 1);
  bool valid(int month, int dayOfMonth) {
    final value = DateTime.utc(y, month, dayOfMonth);
    return y >= 1900 &&
        y <= 2100 &&
        value.month == month &&
        value.day == dayOfMonth;
  }

  // Day/month first. Month/day only when day/month cannot be a date.
  var monthFirst = false;
  if (!valid(m, d)) {
    if (iso || !valid(d, m)) return null;
    (m, d) = (d, m);
    monthFirst = true;
  }
  final day = DateTime.utc(y, m, d);
  final clock = match.group(7) != null ? 7 : 10;
  var h = part(clock), minute = part(clock + 1);
  var s = part(clock + 2);
  var foundClock = match.group(clock) != null;
  if (!foundClock && range != null) {
    h = int.parse(range.group(1)!);
    minute = int.parse(range.group(2)!);
    foundClock =
        h == int.parse(range.group(3)!) && minute == int.parse(range.group(4)!);
  }
  if (!foundClock && before != null) {
    h = int.parse(before.group(1)!);
    minute = int.parse(before.group(2)!);
    s = int.parse(before.group(3) ?? '0');
    halfDay = before.group(4);
    foundClock = true;
  }
  // "05:47 CH" is 17:47 and "12:10 SA" is 00:10.
  if (foundClock && h <= 12 && halfDay != null) {
    final afternoon = halfDay == 'ch' || halfDay == 'pm';
    h = h % 12 + (afternoon ? 12 : 0);
  }
  final hasTime = foundClock && h < 24 && minute < 60 && s < 60;
  return ReceiptDate(
    hasTime ? day.add(Duration(hours: h, minutes: minute, seconds: s)) : day,
    hasTime: hasTime,
    source: source,
    monthFirst: monthFirst,
    orderAmbiguous: !iso && !monthFirst && d <= 12 && m <= 12 && d != m,
  );
}

ReceiptCandidate<String>? _merchant(
  String line,
  String normalized,
  int index,
  bool hasDate,
) {
  if (hasDate ||
      // Decorative borders read as one repeated letter.
      RegExp(r'([a-z])\1{4}').hasMatch(normalized) ||
      RegExp(
        r'^\W*(?:vat invoice|sales invoice|ban the hien|thong bao|ma hd|ma cqt|so hd|mau hoa don|electronic invoice'
        r'|so\s*\((?:invoice )?n)',
      ).hasMatch(normalized) ||
      _phoneOrId.hasMatch(normalized) ||
      _address.hasMatch(normalized) ||
      RegExp(
        r'^(?:www\.|https?://|cam on\b|thank you\b|xin chao\b|chao mung\b|welcome\b)',
      ).hasMatch(normalized) ||
      RegExp(
        r'^(hoa don|phieu|bien lai|dia chi|nguoi mua|khach hang|ngay|date|ban|bai so|khu vuc|thu ngan|ten nhan vien)\b',
      ).hasMatch(normalized)) {
    return null;
  }
  final seller = RegExp(
    r'^\W*(?:don vi ban(?: hang)?|ten cua hang|(?:ten )?nguoi ban(?: hang)?|noi ban hang|seller)'
    r'\s*(?:\([^)]*\)\s*)?:\s*',
  ).firstMatch(normalized);
  final sign = RegExp(
    r'^\W*(cua hang|quan|sieu thi|nha hang|nha sach|cong ty|doanh nghiep|ho kinh doanh|cafe|ca phe)\b',
  ).hasMatch(normalized);
  // An e-invoice prints its company name below the title block.
  if (seller == null && index > (sign ? 8 : 4)) return null;
  final name = (seller == null ? line : line.substring(line.indexOf(':') + 1))
      .trim();
  if (name.length < 3 ||
      name.length > 80 ||
      !RegExp(r'[a-z]').hasMatch(_normalize(name)) ||
      _amountTokens(name).isNotEmpty) {
    return null;
  }
  return ReceiptCandidate(
    name,
    line,
    seller != null ? 9 : (sign ? 6 : (index == 0 ? 4 : 1)),
    seller != null ? 'Thông tin người bán' : 'Phần đầu hóa đơn',
  );
}
