import 'package:flutter/material.dart';

import '../../../../core/utils/money_format.dart';
import '../../../../core/utils/request_id.dart';
import '../../../../core/widgets/finance_month_picker.dart';
import '../../../jars/domain/jar_repository.dart';
import '../../domain/finance_planning.dart';

List<FinancePayload> _rows(FinancePayload data, String field) =>
    (data[field] as List).cast<FinancePayload>();

int _amount(Object? value) => int.parse(value as String);

String _day(DateTime value) {
  final local = value.toLocal();
  return '${local.day}/${local.month}/${local.year}';
}

class FinancePlanningScreen extends StatefulWidget {
  const FinancePlanningScreen({
    super.key,
    required this.repository,
    required this.month,
    required this.moneyVisible,
    required this.showJars,
    required this.onMonthChanged,
  });

  final FinancePlanning repository;
  final DateTime month;
  final bool moneyVisible;
  final bool showJars;
  final ValueChanged<DateTime> onMonthChanged;

  @override
  State<FinancePlanningScreen> createState() => _FinancePlanningScreenState();
}

class _FinancePlanningScreenState extends State<FinancePlanningScreen> {
  late DateTime _month = widget.month;
  late Stream<FinancePayload> _stream = widget.repository.watchPlanning(_month);

  String _display(Object? value) =>
      widget.moneyVisible ? formatVnd(_amount(value)) : '••••';

  Future<void> _changeMonth() async {
    final month = await showFinanceMonthPicker(context, _month);
    if (!mounted || month == null || month == _month) return;
    setState(() {
      _month = month;
      _stream = widget.repository.watchPlanning(month);
    });
    widget.onMonthChanged(month);
  }

  Future<void> _mutate(
    String title,
    String method,
    String path,
    FinancePayload body, {
    Widget? summary,
  }) async {
    final key = newRequestId();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ConfirmPlanning(
        title: title,
        summary: summary,
        submit: () => widget.repository.changePlanning(method, path, body, key),
      ),
    );
  }

  Future<void> _budget(Object? budget) async {
    final result = await _planningForm(
      context,
      'Ngân sách tháng',
      amount: budget as String?,
    );
    if (!mounted || result == null) return;
    await _mutate('Lưu ngân sách', 'PUT', 'budget', {
      'month': financeMonthQuery(_month)['month'],
      'amount': result.amount,
    });
  }

  Future<void> _editPlan(
    List<FinancePayload> jars, [
    FinancePayload? entry,
  ]) async {
    final today = DateTime.now();
    final initialDay = today.year == _month.year && today.month == _month.month
        ? today
        : _month;
    final result = await _planningForm(
      context,
      entry == null ? 'Thêm khoản dự kiến' : 'Sửa khoản dự kiến',
      amount: entry == null ? null : _amount(entry['amount']).abs().toString(),
      name: entry?['title'] as String? ?? '',
      direction: entry == null || _amount(entry['amount']) < 0
          ? 'expense'
          : 'income',
      date: entry == null
          ? initialDay
          : DateTime.parse(entry['dueAt'] as String).toLocal(),
      jars: jars,
      jarId: entry?['jarId'] as String?,
    );
    if (!mounted || result == null) return;
    await _mutate(
      'Lưu khoản dự kiến',
      entry == null ? 'POST' : 'PUT',
      entry == null ? 'planned' : 'planned/${entry['id']}',
      {
        'title': result.name,
        'amount': result.amount,
        'direction': result.direction,
        'jarId': result.jarId,
        'dueAt': result.date!.toUtc().toIso8601String(),
        'category': entry?['category'] ?? 'other',
      },
    );
  }

  Future<void> _goal(FinancePayload jar) async {
    final goal = jar['goal'] as FinancePayload?;
    final result = await _planningForm(
      context,
      'Mục tiêu của ${jar['title']}',
      amount: goal?['target'] as String?,
      date: goal == null
          ? DateTime.now().add(const Duration(days: 30))
          : DateTime.parse(goal['deadline'] as String)
                .toLocal()
                .subtract(const Duration(milliseconds: 1)),
    );
    if (!mounted || result == null) return;
    final day = result.date!;
    final deadline = DateTime(day.year, day.month, day.day + 1);
    await _mutate('Lưu mục tiêu', 'PUT', 'jars/${jar['id']}/settings', {
      'target': result.amount,
      'deadline': deadline.toUtc().toIso8601String(),
    });
  }

  Future<void> _transfer(FinancePayload data, FinancePayload from) async {
    final result = await _planningForm(
      context,
      'Chuyển từ ${from['title']}',
      jars: _rows(data, 'jars').where((j) => j['id'] != from['id']).toList(),
    );
    if (!mounted || result == null || result.jarId == null) return;
    final to = _rows(data, 'jars').firstWhere((j) => j['id'] == result.jarId);
    final amount = int.parse(result.amount);
    final source = _amount(from['balance']);
    final destination = _amount(to['balance']);
    await _mutate(
      'Xác nhận chuyển hũ',
      'POST',
      'transfers',
      {
        'fromId': from['id'],
        'toId': to['id'],
        'amount': result.amount,
        'expectedRevision': data['revision'],
      },
      summary: Text(
        '${from['title']}\n${_display(from['balance'])} → ${_display((source - amount).toString())}\n\n'
        '${to['title']}\n${_display(to['balance'])} → ${_display((destination + amount).toString())}',
      ),
    );
  }

  Widget _plans(FinancePayload data) {
    final entries = _rows(data, 'planned');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          title: const Text('Số dư dự báo cuối tháng'),
          subtitle: Text(_display(data['forecast'])),
        ),
        ListTile(
          title: const Text('Khoản dự kiến'),
          trailing: IconButton(
            tooltip: 'Thêm khoản dự kiến',
            onPressed: () => _editPlan(_rows(data, 'jars')),
            icon: const Icon(Icons.add),
          ),
        ),
        if (entries.isEmpty)
          const ListTile(subtitle: Text('Chưa có khoản dự kiến trong tháng.')),
        for (final entry in entries)
          ListTile(
            title: Text(entry['title'] as String),
            subtitle: Text(
              '${_display(entry['amount'])} · ${_day(DateTime.parse(entry['dueAt'] as String))}',
            ),
            trailing: PopupMenuButton<String>(
              onSelected: (action) {
                final path = 'planned/${entry['id']}';
                switch (action) {
                  case 'edit':
                    _editPlan(_rows(data, 'jars'), entry);
                  case 'cancel':
                    _mutate('Hủy khoản dự kiến', 'DELETE', path, {});
                  case 'confirm':
                    _mutate(
                      'Ghi nhận phát sinh hôm nay',
                      'POST',
                      '$path/confirm',
                      {'occurredAt': DateTime.now().toUtc().toIso8601String()},
                      summary: Text(
                        '${entry['title']} · ${_display(entry['amount'])}',
                      ),
                    );
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Sửa')),
                PopupMenuItem(
                  value: 'confirm',
                  child: Text('Xác nhận phát sinh'),
                ),
                PopupMenuItem(
                  value: 'cancel',
                  child: Text('Hủy khoản dự kiến'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _jar(FinancePayload data, FinancePayload jar) {
    final goal = jar['goal'] as FinancePayload?;
    final status = switch (jar['status']) {
      'unset' => 'Chưa thiết lập ngân sách',
      'warning' => 'Sắp chạm hạn mức',
      'reached' => 'Đã chạm hạn mức',
      'exceeded' => 'Vượt hạn mức',
      _ => 'Trong hạn mức',
    };
    final goalStatus = switch (goal?['status']) {
      'achieved' => 'Đã đạt mục tiêu',
      'overdue' => 'Quá hạn',
      'insufficient' => 'Chưa đủ dữ liệu tích lũy',
      'risk' => 'Nguy cơ chậm tiến độ',
      _ => 'Đúng tiến độ',
    };
    final limit = jar['limit'];
    final usage = jar['usage'];
    final locked = jar['locked'] == true;
    return Card(
      child: ExpansionTile(
        title: Text(jar['title'] as String),
        subtitle: Text(
          '$status · Đã chi ${_display(jar['spent'])}'
          '${limit == null ? '' : ' / ${_display(limit)}'}'
          '${usage == null || !widget.moneyVisible ? '' : ' · $usage%'}',
        ),
        children: [
          ListTile(
            title: const Text('Số dư hũ'),
            trailing: Text(_display(jar['balance'])),
          ),
          if (goal != null)
            ListTile(
              title: Text(goalStatus),
              subtitle: Text(
                'Hạn ${_day(DateTime.parse(goal['deadline'] as String).subtract(const Duration(milliseconds: 1)))}'
                '\n${widget.moneyVisible ? "Tiến độ ${goal['progress']}% · " : ""}Mục tiêu ${_display(goal['target'])}'
                '\nCòn thiếu ${_display(goal['remaining'])} · ${_display(goal['monthlyNeeded'])}/tháng',
              ),
            ),
          Wrap(
            children: [
              TextButton(
                onPressed: () => _goal(jar),
                child: const Text('Mục tiêu'),
              ),
              TextButton(
                onPressed:
                    locked ||
                        _amount(jar['balance']) <= 0 ||
                        _rows(data, 'jars').length < 2
                    ? null
                    : () => _transfer(data, jar),
                child: const Text('Chuyển hũ'),
              ),
              TextButton(
                onPressed: () => _mutate(
                  locked ? 'Mở khóa hũ' : 'Khóa chuyển tiền từ hũ',
                  'PUT',
                  'jars/${jar['id']}/settings',
                  {'locked': !locked},
                ),
                child: Text(locked ? 'Mở khóa' : 'Khóa chuyển'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.showJars ? 'Kế hoạch hũ' : 'Kế hoạch tài chính'),
      actions: [
        TextButton(
          onPressed: _changeMonth,
          child: Text('${_month.month}/${_month.year}'),
        ),
      ],
    ),
    body: StreamBuilder<FinancePayload>(
      stream: _stream,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(
                () => _stream = widget.repository.watchPlanning(_month),
              ),
              child: const Text('Chưa tải được kế hoạch. Thử lại'),
            ),
          );
        }
        if (data == null ||
            snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            ListTile(
              title: const Text('Ngân sách tháng'),
              subtitle: Text(
                data['budget'] == null
                    ? 'Chưa thiết lập'
                    : _display(data['budget']),
              ),
              trailing: TextButton(
                onPressed: () => _budget(data['budget']),
                child: const Text('Thiết lập'),
              ),
            ),
            if (!widget.showJars) _plans(data),
            for (final jar in _rows(data, 'jars')) _jar(data, jar),
            if (widget.showJars)
              ExpansionTile(
                title: const Text('Lịch sử chuyển hũ'),
                children: [
                  if (_rows(data, 'transfers').isEmpty)
                    const ListTile(title: Text('Chưa có lần chuyển hũ.')),
                  for (final t in _rows(data, 'transfers'))
                    ListTile(
                      title: Text('${t['fromTitle']} → ${t['toTitle']}'),
                      subtitle: Text(_day(DateTime.parse(t['at'] as String))),
                      trailing: Text(_display(t['amount'])),
                    ),
                ],
              ),
          ],
        );
      },
    ),
  );
}

class _ConfirmPlanning extends StatefulWidget {
  const _ConfirmPlanning({
    required this.title,
    required this.summary,
    required this.submit,
  });
  final String title;
  final Widget? summary;
  final Future<void> Function() submit;

  @override
  State<_ConfirmPlanning> createState() => _ConfirmPlanningState();
}

class _ConfirmPlanningState extends State<_ConfirmPlanning> {
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.submit();
      if (mounted) Navigator.pop(context);
    } on FinanceRuleException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa xác nhận được. Vui lòng thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [?widget.summary, if (_error != null) Text(_error!)],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Đóng'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: Text(
            _busy
                ? 'Đang lưu…'
                : _error == null
                ? 'Xác nhận'
                : 'Thử lại',
          ),
        ),
      ],
    ),
  );
}

typedef _FormResult = ({
  String amount,
  String? name,
  String? direction,
  DateTime? date,
  String? jarId,
});

Future<_FormResult?> _planningForm(
  BuildContext context,
  String title, {
  String? amount,
  String? name,
  String? direction,
  DateTime? date,
  List<FinancePayload>? jars,
  String? jarId,
}) async {
  final money = TextEditingController(text: amount);
  final description = TextEditingController(text: name);
  final form = GlobalKey<FormState>();
  if (jars != null && !jars.any((jar) => jar['id'] == jarId)) jarId = null;
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<_FormResult>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (name != null)
                  TextFormField(
                    controller: description,
                    maxLength: 80,
                    decoration: const InputDecoration(labelText: 'Tên khoản'),
                    validator: (value) =>
                        value!.trim().isEmpty ? 'Nhập tên khoản' : null,
                  ),
                TextFormField(
                  controller: money,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Số tiền VND'),
                  validator: (value) =>
                      RegExp(r'^[1-9][0-9]{0,11}$').hasMatch(value!.trim())
                      ? null
                      : 'Nhập số nguyên dương tối đa 12 chữ số',
                ),
                if (direction != null)
                  DropdownButtonFormField<String>(
                    initialValue: direction,
                    items: const [
                      DropdownMenuItem(
                        value: 'income',
                        child: Text('Thu dự kiến'),
                      ),
                      DropdownMenuItem(
                        value: 'expense',
                        child: Text('Chi dự kiến'),
                      ),
                    ],
                    onChanged: (value) => direction = value,
                  ),
                if (jars != null)
                  DropdownButtonFormField<String>(
                    initialValue: jarId ?? '',
                    decoration: InputDecoration(
                      labelText: name == null
                          ? 'Hũ đích'
                          : 'Nguồn hoặc hũ nhận',
                    ),
                    isExpanded: true,
                    items: [
                      DropdownMenuItem(
                        value: '',
                        child: Text(
                          name == null ? 'Chọn hũ' : 'Tiền chưa phân bổ',
                        ),
                      ),
                      for (final jar in jars)
                        DropdownMenuItem(
                          value: jar['id'] as String,
                          child: Text(
                            jar['title'] as String,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => jarId = value == '' ? null : value,
                    validator: (value) =>
                        name == null && (value?.isEmpty ?? true)
                        ? 'Chọn hũ đích'
                        : null,
                  ),
                if (date != null)
                  TextButton.icon(
                    icon: const Icon(Icons.calendar_today),
                    label: Text(_day(date!)),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: date,
                        firstDate: DateTime(1970),
                        lastDate: DateTime(2199, 12, 31),
                      );
                      if (picked != null && context.mounted) {
                        update(() => date = picked);
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
          FilledButton(
            onPressed: () {
              if (!form.currentState!.validate()) return;
              Navigator.pop(context, (
                amount: money.text.trim(),
                name: description.text.trim(),
                direction: direction,
                date: date,
                jarId: jarId,
              ));
            },
            child: const Text('Tiếp tục'),
          ),
        ],
      ),
    ),
  );
  try {
    final result = await navigator.push(route);
    await route.completed;
    return result;
  } finally {
    money.dispose();
    description.dispose();
  }
}
