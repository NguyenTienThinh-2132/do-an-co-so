import 'package:flutter/material.dart';

import '../../features/dashboard/domain/dashboard_repository.dart';
import '../../features/dashboard/presentation/providers/dashboard_controller.dart';
import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../../features/dashboard/presentation/widgets/expense_sheet.dart';
import '../../features/finance/presentation/screens/cash_flow_screen.dart';
import '../../features/jars/presentation/screens/jars_screen.dart';
import '../../features/jars/domain/jar_repository.dart';
import '../../features/jars/presentation/providers/jars_controller.dart';
import '../../features/native_inbox/application/bank_drafts.dart';
import '../../features/native_inbox/presentation/pending_bank_list.dart';
import '../../features/profile/domain/notification_settings.dart';
import '../../features/receipts/application/expense_capture.dart';
import '../../features/receipts/application/receipt_review.dart';
import '../theme/app_theme.dart';
import '../../features/finance/domain/finance_planning.dart';
import '../../features/finance/presentation/screens/finance_planning_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.dashboardReader,
    required this.expenseWriter,
    required this.jarRepository,
    required this.tasksBuilder,
    required this.assistantBuilder,
    this.clock,
    this.planning,
    this.expenseCapture,
    this.notificationSettings,
    this.editor,
    this.bankDrafts,
  });
  final DashboardReader dashboardReader;
  final FinancePlanning? planning;
  final ExpenseWriter expenseWriter;
  final JarRepository jarRepository;
  final WidgetBuilder tasksBuilder;
  final WidgetBuilder assistantBuilder;
  final DateTime Function()? clock;
  final ExpenseCapture? expenseCapture;
  final NotificationSettings? notificationSettings;
  final TransactionEditor? editor;
  final BankDrafts? bankDrafts;

  @override
  State<AppShell> createState() => AppShellState();
}

class AppShellState extends State<AppShell> {
  late final DashboardController _dashboard = DashboardController(
    reader: widget.dashboardReader,
    writer: widget.expenseWriter,
    clock: widget.clock,
    expenseCapture: widget.expenseCapture,
  );
  int _index = 0;
  late final JarsController _jars = JarsController(widget.jarRepository);
  @override
  void dispose() {
    _dashboard.dispose();
    _jars.dispose();
    super.dispose();
  }

  void selectTab(int index) => setState(() => _index = index);
  void openCashFlowToday() {
    _dashboard.selectMonth((widget.clock ?? DateTime.now)().toLocal());
    selectTab(4);
  }

  void _openAssistant([String? prompt]) => selectTab(2);

  Future<void> _reviewDraft(BuildContext context, BankDraft draft) async {
    final expense = BankExpense.fromDraft(draft);
    if (expense == null) return;
    await reviewExpense(context, bankExpense: expense);
    await widget.bankDrafts?.reload();
  }

  Widget _pendingList(BuildContext context, BankDrafts drafts, {int? limit}) =>
      PendingBankList(
        drafts: drafts,
        visible: _dashboard.balanceVisible,
        limit: limit,
        onShowAll: openPending,
        onReview: widget.expenseCapture == null
            ? null
            : (draft) => _reviewDraft(context, draft),
      );

  /// Mở danh sách chờ, cũng dùng khi chạm thông báo nhắc.
  void openPending() {
    final drafts = widget.bankDrafts;
    if (drafts == null || !mounted) return;
    selectTab(0);
    drafts.reload();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Chờ xác nhận',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const Text(
                'Đọc từ thông báo ngân hàng, chưa tính vào số dư. Chạm một khoản để sửa.',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              _pendingList(context, drafts),
            ],
          ),
        ),
      ),
    );
  }

  void _openPlanning(BuildContext context, {required bool jars}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FinancePlanningScreen(
          repository: widget.planning!,
          month: _dashboard.month,
          moneyVisible: _dashboard.balanceVisible,
          showJars: jars,
          onMonthChanged: _dashboard.selectMonth,
        ),
      ),
    );
  }

  Future<void> reviewExpense(
    BuildContext context, {
    BankExpense? bankExpense,
    ReceiptReview? receiptReview,
  }) async {
    if (widget.expenseCapture == null) return;
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => ExpenseSheet(
        onSave: _dashboard.addExpense,
        onReconciled: _dashboard.showResolvedExpense,
        date: _dashboard.clock(),
        isDemo: _dashboard.overview?.isDemo ?? false,
        isPersistent: _dashboard.overview?.isPersistent ?? false,
        loadSources: _dashboard.getExpenseSources,
        capture: widget.expenseCapture,
        bankExpense: bankExpense,
        receiptReview: receiptReview,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: IndexedStack(
            index: _index,
            children: [
              DashboardScreen(
                controller: _dashboard,
                onAssistantRequested: _openAssistant,
                notificationSettings: widget.notificationSettings,
                editor: widget.editor,
                pendingBanner: widget.bankDrafts == null
                    ? null
                    : PendingBankBanner(
                        drafts: widget.bankDrafts!,
                        onTap: openPending,
                      ),
                pendingRows: widget.bankDrafts == null
                    ? null
                    : ListenableBuilder(
                        listenable: _dashboard,
                        builder: (context, _) =>
                            _pendingList(context, widget.bankDrafts!, limit: 2),
                      ),
                onPlanning: widget.planning == null
                    ? null
                    : () => _openPlanning(context, jars: false),
              ),
              ListenableBuilder(
                listenable: _dashboard,
                builder: (context, _) => JarsScreen(
                  controller: _jars,
                  moneyVisible: _dashboard.balanceVisible,
                  onPlanning: widget.planning == null
                      ? null
                      : () => _openPlanning(context, jars: true),
                ),
              ),
              TickerMode(
                enabled: _index == 2,
                child: Builder(builder: widget.assistantBuilder),
              ),
              Builder(builder: widget.tasksBuilder),
              CashFlowScreen(
                controller: _dashboard,
                onPlanning: widget.planning == null
                    ? null
                    : () => _openPlanning(context, jars: false),
              ),
            ],
          ),
        ),
      ),
    ),
    bottomNavigationBar: DecoratedBox(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Row(
              children: [
                _navItem(
                  0,
                  'Trang chủ',
                  Icons.home_outlined,
                  Icons.home_rounded,
                ),
                _navItem(
                  1,
                  'Quản lý hũ',
                  Icons.savings_outlined,
                  Icons.savings_rounded,
                ),
                _navItem(
                  2,
                  'Trợ lý AI',
                  Icons.auto_awesome_rounded,
                  Icons.auto_awesome_rounded,
                ),
                _navItem(
                  3,
                  'Công việc',
                  Icons.checklist_outlined,
                  Icons.checklist_rounded,
                ),
                _navItem(
                  4,
                  'Dòng tiền',
                  Icons.calendar_month_outlined,
                  Icons.calendar_month_rounded,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _navItem(int index, String label, IconData icon, IconData activeIcon) {
    final selected = _index == index;
    final isAssistant = index == 2;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          key: ValueKey('tab-$index'),
          onTap: () => setState(() => _index = index),
          child: SizedBox(
            height: 76,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (isAssistant)
                  Container(
                    width: 43,
                    height: 43,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [Color(0xFF9F5AFF), AppColors.primary],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.22),
                          blurRadius: 14,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.auto_awesome_rounded,
                      color: Colors.white,
                      size: 23,
                    ),
                  )
                else
                  SizedBox(
                    height: 43,
                    child: Icon(
                      selected ? activeIcon : icon,
                      size: 25,
                      color: selected ? AppColors.primary : AppColors.muted,
                    ),
                  ),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? AppColors.primary : AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
