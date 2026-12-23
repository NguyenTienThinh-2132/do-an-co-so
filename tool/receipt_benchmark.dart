import 'dart:convert';
import 'dart:io';

import 'package:finai/features/receipts/domain/receipt_parser.dart';

const _fields = ['amount', 'day', 'time', 'merchant'];
const _splits = {'development', 'validation', 'holdout'};

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('Usage: dart run tool/receipt_benchmark.dart manifest.json');
    exitCode = 64;
    return;
  }
  final manifest = File(args.single).absolute;
  final cases =
      (jsonDecode(manifest.readAsStringSync()) as Map)['cases'] as List;
  final ids = <String>{};
  final documents = <String, String>{};
  final groups = <String, String>{};
  final stats = <String, Map<String, _Metrics>>{};
  final times = <String, List<int>>{};
  final deviceOcr = <String, List<int>>{};
  final ocrPasses = <String, List<int>>{};
  final results = <Map<String, Object?>>[];

  for (final item in cases.cast<Map>()) {
    final id = item['id'] as String;
    final split = item['split'] as String;
    if (!ids.add(id) || !_splits.contains(split)) {
      throw FormatException('Invalid or repeated case $id');
    }
    for (final (key, index) in [('documentId', documents), ('group', groups)]) {
      final value = item[key] as String;
      if (value.isEmpty || index.putIfAbsent(value, () => split) != split) {
        throw FormatException('$key is empty or crosses splits in $id');
      }
    }

    final input = item['lines'] != null
        ? item
        : jsonDecode(
            File.fromUri(manifest.parent.uri.resolve(item['ocr'] as String))
                .readAsStringSync(),
          ) as Map;
    if ((input['timeUs'] as Map?)?['ocr'] case final int ocrTime) {
      deviceOcr.putIfAbsent(split, () => []).add(ocrTime);
    }
    if (input['ocrPassCount'] case final int passes) {
      ocrPasses.putIfAbsent(split, () => []).add(passes);
    }
    final rows = (input['lines'] as List).cast<Map>().map((row) {
      final box = (row['box'] as List).cast<num>();
      return ReceiptLine(
        row['text'] as String,
        box[0].toDouble(),
        box[1].toDouble(),
        box[2].toDouble(),
        box[3].toDouble(),
        angleDegrees: (row['angle'] as num?)?.toDouble(),
      );
    }).toList();
    final clock = Stopwatch()..start();
    final reading = const ReceiptParser().parse(rows);
    clock.stop();
    times.putIfAbsent(split, () => []).add(clock.elapsedMicroseconds);
    final date = reading.suggestedDate?.value;
    final found = {
      'amount': reading.suggestedAmount?.value,
      'day': date?.day,
      'time': date?.hasTime == true
          ? date!.wallClock.toIso8601String().substring(11, 16)
          : null,
      'merchant': reading.suggestedMerchant?.value,
    };
    final alternatives = {
      'amount': reading.amounts.map((item) => item.value),
      'day': reading.dates.map((item) => item.value.day),
      'time': reading.dates
          .where((item) => item.value.hasTime)
          .map(
            (item) => item.value.wallClock.toIso8601String().substring(11, 16),
          ),
      'merchant': reading.merchants.map((item) => item.value),
    };
    final expected = item['expected'] as Map;
    final metrics = stats.putIfAbsent(
      split,
      () => {for (final field in _fields) field: _Metrics()},
    );
    final outcome = <String, String>{};
    for (final field in _fields) {
      final target = expected[field] as Map?;
      if (target == null) continue;
      final actual = found[field];
      outcome[field] = metrics[field]!.record(
        field,
        target,
        actual,
        alternatives[field]!,
      );
    }
    results.add({'id': id, 'split': split, 'outcome': outcome});
  }

  stdout.writeln(
    const JsonEncoder.withIndent('  ').convert({
      'splits': {
        for (final split in stats.keys)
          split: {
            'cases': times[split]!.length,
            'parserUs': _latency(times[split]!),
            if (deviceOcr[split] case final durations?)
              'deviceOcrUs': _latency(durations),
            if (ocrPasses[split] case final passes?)
              'localFallbackRate': _ratio(
                passes.where((passes) => passes > 1).length,
                passes.length,
              ),
            'fields': {
              for (final entry in stats[split]!.entries)
                entry.key: entry.value.toJson(),
            },
          },
      },
      'cases': results,
    }),
  );
}

Map<String, int> _latency(List<int> samples) {
  samples.sort();
  return {
    'p50': samples[(samples.length * .50).ceil() - 1],
    if (samples.length >= 20) 'p95': samples[(samples.length * .95).ceil() - 1],
  };
}

class _Metrics {
  int present = 0, correct = 0, wrong = 0, absent = 0, unreadable = 0;
  int absentFilled = 0, unreadableFilled = 0, unfilledWithOptions = 0;

  String record(
    String field,
    Map expected,
    Object? actual,
    Iterable<Object?> alternatives,
  ) {
    switch (expected['state']) {
      case 'present':
        present++;
        final truth = expected['value'];
        if (truth == null) throw FormatException('No value for $field');
        if (actual == null) {
          if (alternatives.isEmpty) return 'noCandidate';
          unfilledWithOptions++;
          return alternatives.any((value) => _same(field, truth, value))
              ? 'correctCandidateNeedsConfirmation'
              : 'otherCandidatesNeedConfirmation';
        }
        if (_same(field, truth, actual)) {
          correct++;
          return 'correctAutoFill';
        }
        wrong++;
        return 'falseAutoFill';
      case 'absent':
        absent++;
        if (actual == null) return 'correctlyMissing';
        absentFilled++;
        return 'missingFieldFalseFill';
      case 'unreadable':
        unreadable++;
        if (actual == null) return 'abstained';
        unreadableFilled++;
        return 'unreadableFieldFilled';
      default:
        throw FormatException('Unrecognized state for $field');
    }
  }

  Map<String, Object?> toJson() => {
    'present': present,
    'correctAutoFills': correct,
    'falseAutoFillsOnPresentFields': wrong,
    'absent': absent,
    'missingFieldFalseFills': absentFilled,
    'unreadable': unreadable,
    'unreadableFieldFills': unreadableFilled,
    'needsConfirmationOnPresentFields': unfilledWithOptions,
    'autoFillCoverageOnPresentFields': _ratio(correct + wrong, present),
    'accuracyAmongAutoFills': _ratio(
      correct,
      correct + wrong + absentFilled + unreadableFilled,
    ),
    'correctAutoFillRateOnPresentFields': _ratio(correct, present),
  };
}

double? _ratio(int count, int total) => total == 0 ? null : count / total;

bool _same(String field, Object? expected, Object? actual) {
  if (field != 'merchant') return expected == actual;
  String normalize(Object? value) =>
      value.toString().toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
  return normalize(expected) == normalize(actual);
}
