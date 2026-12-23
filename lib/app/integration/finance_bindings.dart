import '../../features/dashboard/domain/dashboard_repository.dart';
import '../../features/jars/domain/jar_repository.dart';
import '../../features/receipts/data/receipt_scanner.dart';
import '../../features/receipts/domain/expense_reconciliation.dart';

import '../../features/finance/domain/finance_planning.dart';

class FinanceBindings {
  const FinanceBindings({
    required this.dashboardReader,
    required this.expenseWriter,
    required this.jars,
    this.authoritativeReader,
    this.planning,
    this.receiptScanner,
    this.reconciler,
    this.editor,
  });
  final DashboardReader dashboardReader;
  final DashboardReader? authoritativeReader;
  DashboardReader get dataReader => authoritativeReader ?? dashboardReader;
  final FinancePlanning? planning;
  final ExpenseWriter expenseWriter;
  final JarRepository jars;
  final ReceiptScanner? receiptScanner;
  final ExpenseReconciler? reconciler;
  final TransactionEditor? editor;
}
