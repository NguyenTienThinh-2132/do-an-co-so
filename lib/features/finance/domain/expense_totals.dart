import '../../dashboard/domain/dashboard_repository.dart';

int expenseInRange(
  Iterable<DashboardTransaction> transactions,
  DateTime start,
  DateTime end,
) => transactions
    .where(
      (item) =>
          item.amount < 0 &&
          !item.occurredAt.isBefore(start) &&
          item.occurredAt.isBefore(end),
    )
    .fold(0, (total, item) => total - item.amount);
