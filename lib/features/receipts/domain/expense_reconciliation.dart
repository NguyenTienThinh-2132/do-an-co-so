import '../../dashboard/domain/dashboard_repository.dart';
import '../../jars/domain/jar_repository.dart';

class ExpenseMatchesChanged extends FinanceRuleException {
  const ExpenseMatchesChanged(super.message);
}

/// The server may already have committed the original payload.
class FinanceWriteUncertain extends FinanceRuleException {
  const FinanceWriteUncertain(super.message);
}

enum ExpenseEvidenceKind { receipt, bank }

class ExpenseEvidence {
  const ExpenseEvidence({
    required this.kind,
    required this.key,
    required this.day,
    this.timeKnown = false,
    this.invoiceHint,
  });
  final ExpenseEvidenceKind kind;
  final String key;

  /// Calendar day in Vietnam, or null if the source supplied no confirmed day.
  final String? day;
  final bool timeKnown;
  final String? invoiceHint;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'key': key,
    'day': day,
    'timeKnown': timeKnown,
    if (invoiceHint != null) 'invoiceHint': invoiceHint,
  };
}

class ExpenseMatch {
  const ExpenseMatch({
    required this.id,
    required this.title,
    required this.amount,
    required this.occurredAt,
    required this.sourceKinds,
  });
  final String id, title;
  final int amount;
  final DateTime occurredAt;
  final List<ExpenseEvidenceKind> sourceKinds;
}

class ExpenseMatchResult {
  const ExpenseMatchResult(this.matches, {this.linked});
  final List<ExpenseMatch> matches;
  final ExpenseMatch? linked;
}

class ExpenseReconcileCommand {
  ExpenseReconcileCommand({
    required this.expense,
    required this.day,
    required this.requestId,
    required List<ExpenseEvidence> evidence,
    required List<String> reviewedIds,
    this.targetId,
    this.includeNearby = false,
  }) : evidence = List.unmodifiable(evidence),
       reviewedIds = List.unmodifiable(reviewedIds);

  final ExpenseDraft expense;
  final String day, requestId;
  final List<ExpenseEvidence> evidence;
  final List<String> reviewedIds;
  final String? targetId;
  final bool includeNearby;
}

enum ExpenseResolution { created, linked, alreadyRecorded }

class ExpenseReconcileResult {
  const ExpenseReconcileResult(this.id, this.resolution, this.occurredAt);
  final String id;
  final ExpenseResolution resolution;
  final DateTime occurredAt;
}

/// Reconciliation must read the real ledger, even when demo cards are visible.
abstract interface class ExpenseReconciler {
  Future<ExpenseMatchResult> findExpenseMatches({
    required int amount,
    required String day,
    required List<ExpenseEvidence> evidence,
    required bool includeNearby,
  });
  Future<ExpenseReconcileResult> reconcileExpense(
    ExpenseReconcileCommand command,
  );
}

const _vietnamOffset = Duration(hours: 7);
DateTime vietnamWallClock(DateTime time) => time.toUtc().add(_vietnamOffset);
DateTime fromVietnamWallClock(DateTime wallClock) => DateTime.utc(
  wallClock.year,
  wallClock.month,
  wallClock.day,
  wallClock.hour,
  wallClock.minute,
  wallClock.second,
).subtract(_vietnamOffset);
String vietnamDay(DateTime time) =>
    vietnamWallClock(time).toIso8601String().substring(0, 10);
