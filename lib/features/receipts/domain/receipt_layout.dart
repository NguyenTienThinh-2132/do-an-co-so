import 'dart:math' as math;

class ReceiptBounds {
  const ReceiptBounds(this.left, this.top, this.right, this.bottom);

  final double left, top, right, bottom;
  double get height => bottom - top;
  double get width => right - left;
  double get centerY => (top + bottom) / 2;

  ReceiptBounds union(ReceiptBounds other) => ReceiptBounds(
    math.min(left, other.left),
    math.min(top, other.top),
    math.max(right, other.right),
    math.max(bottom, other.bottom),
  );

  List<double> toJson() => [left, top, right, bottom];
}

/// OCR coordinates refer to the recognized image, before correcting its slope.
class ReceiptLine {
  const ReceiptLine(
    this.text,
    this.left,
    this.top,
    this.right,
    this.bottom, {
    this.angleDegrees,
    this.id,
    this.block,
    this.confidence,
  });

  final String text;
  final double left, top, right, bottom;
  final double? angleDegrees;
  final String? id;
  final int? block;
  final double? confidence;
  ReceiptBounds get bounds => ReceiptBounds(left, top, right, bottom);
}

class ReceiptRow {
  ReceiptRow(List<ReceiptLine> lines, this.baseline, this.textHeight)
    : lines = List.unmodifiable(lines);

  final List<ReceiptLine> lines;
  final double baseline;
  final double textHeight;
  String get text => lines.map((line) => line.text.trim()).join('  ');
  ReceiptBounds get bounds =>
      lines.map((line) => line.bounds).reduce((a, b) => a.union(b));
  Iterable<String> get lineIds => lines.map((line) => line.id).nonNulls;

  bool immediatelyAbove(ReceiptRow other) =>
      other.baseline >= baseline &&
      other.baseline - baseline <= math.max(textHeight, other.textHeight) * 2.7;
}

List<ReceiptRow> reconstructReceiptRows(List<ReceiptLine> input) {
  final lines = input.where((line) => line.text.trim().isNotEmpty);
  final quarter = _documentQuarterTurn(lines);
  final normalized = [
    for (final line in lines) (line, _readingBounds(line.bounds, quarter)),
  ];
  final angles = [
    for (final (line, bounds) in normalized)
      if (line.angleDegrees case final angle?)
        if (angle.isFinite && bounds.width >= bounds.height * 2)
          if (_signedAngle(angle - quarter * 90) case final difference
              when difference.abs() <= 30)
            difference,
  ]..sort();
  final slope = angles.length < 3
      ? 0.0
      : math.tan(angles[angles.length ~/ 2] * math.pi / 180);

  final projected = [
    for (final (line, bounds) in normalized)
      (line, bounds, bounds.centerY - slope * (bounds.left + bounds.right) / 2),
  ]..sort((a, b) => a.$3.compareTo(b.$3));

  final rows = <(List<(ReceiptLine, ReceiptBounds)>, double)>[];
  for (final (line, bounds, y) in projected) {
    // A short column can sort between parts of a neighboring row. Try the
    // nearest compatible row, with thresholds proportional to the text size.
    (List<(ReceiptLine, ReceiptBounds)>, double)? best;
    var distance = double.infinity;
    for (final row in rows.reversed.take(3)) {
      final gap = y - row.$2;
      final anchor = row.$1.first.$2;
      final overlaps = row.$1.any(
        (item) => item.$2.left < bounds.right && bounds.left < item.$2.right,
      );
      if (!overlaps &&
          gap < distance &&
          gap <= math.min(bounds.height, anchor.height) * 0.48) {
        best = row;
        distance = gap;
      }
    }
    if (best == null) {
      rows.add(([(line, bounds)], y));
    } else {
      best.$1.add((line, bounds));
    }
  }
  _attachLoneAmounts(rows);
  return List.unmodifiable([
    for (final (members, baseline) in rows)
      ReceiptRow(
        [
          for (final member
              in members..sort((a, b) => a.$2.left.compareTo(b.$2.left)))
            member.$1,
        ],
        baseline,
        members.map((member) => member.$2.height).reduce(math.max),
      ),
  ]);
}

final _loneAmount = RegExp(
  r'^\s*(?:[VU]N[DĐ]\s*)?[-−]?\s*\d{1,3}(?:[., ]\d{3})+(?:[.,]\d{2})?\s*(?:VND|VNĐ|₫|đồng|đ|d)?\s*$',
  caseSensitive: false,
);

/// On a curled receipt an amount can sit slightly off its label. Join a lone
/// amount to the clearly nearest row that has a label and no number yet.
void _attachLoneAmounts(
  List<(List<(ReceiptLine, ReceiptBounds)>, double)> rows,
) {
  for (var i = 0; i < rows.length; i++) {
    final (members, y) = rows[i];
    if (members.length != 1 || !_loneAmount.hasMatch(members.single.$1.text)) {
      continue;
    }
    final amount = members.single.$2;
    double gapTo(int index) => index < 0 || index >= rows.length
        ? double.infinity
        : (rows[index].$2 - y).abs();
    bool accepts(int index) {
      if (index < 0 || index >= rows.length) return false;
      final labels = rows[index].$1;
      return labels.every(
            (item) =>
                item.$2.right <= amount.left &&
                !RegExp(r'\d').hasMatch(item.$1.text),
          ) &&
          gapTo(index) <=
              labels.fold(
                    amount.height,
                    (double value, item) => math.min(value, item.$2.height),
                  ) *
                  0.7;
    }

    final above = accepts(i - 1), below = accepts(i + 1);
    if (!above && !below) continue;
    if (above &&
        below &&
        math.max(gapTo(i - 1), gapTo(i + 1)) <
            math.min(gapTo(i - 1), gapTo(i + 1)) * 1.4) {
      continue;
    }
    final target = above && (!below || gapTo(i - 1) < gapTo(i + 1))
        ? i - 1
        : i + 1;
    rows[target].$1.add(members.single);
    rows.removeAt(i);
    i--;
  }
}

int _documentQuarterTurn(Iterable<ReceiptLine> lines) {
  final votes = [0, 0, 0, 0];
  for (final line in lines) {
    final angle = line.angleDegrees;
    if (angle == null || !angle.isFinite) continue;
    final quarter = (angle / 90).round() % 4;
    final bounds = _readingBounds(line.bounds, quarter);
    if (bounds.width >= bounds.height * 2 &&
        _signedAngle(angle - quarter * 90).abs() <= 30) {
      votes[quarter]++;
    }
  }
  final best = votes.reduce(math.max);
  final total = votes.reduce((a, b) => a + b);
  return best >= 3 && best * 3 >= total * 2 ? votes.indexOf(best) : 0;
}

double _signedAngle(double angle) => (angle + 180) % 360 - 180;

// Convert to a reading frame while retaining original boxes for UI evidence.
ReceiptBounds _readingBounds(ReceiptBounds box, int quarter) =>
    switch (quarter) {
      1 => ReceiptBounds(box.top, -box.right, box.bottom, -box.left),
      2 => ReceiptBounds(-box.right, -box.bottom, -box.left, -box.top),
      3 => ReceiptBounds(-box.bottom, box.left, -box.top, box.right),
      _ => box,
    };
