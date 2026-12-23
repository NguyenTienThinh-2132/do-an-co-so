typedef FinancePayload = Map<String, Object?>;

abstract interface class FinancePlanning {
  Stream<FinancePayload> watchPlanning(DateTime month);
  Future<void> changePlanning(
    String method,
    String path,
    FinancePayload body,
    String requestId,
  );
}

Map<String, String> financeMonthQuery(DateTime month) => {
  'month': '${month.year}-${month.month.toString().padLeft(2, '0')}',
  'start': DateTime(month.year, month.month).toUtc().toIso8601String(),
  'end': DateTime(month.year, month.month + 1).toUtc().toIso8601String(),
};
