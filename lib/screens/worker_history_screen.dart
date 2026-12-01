// Manager: one worker's full history — profile, month stats, and the
// month's attendance, advances and payments (clears). Reached by
// tapping a worker row in the Workers tab. Edit/delete stay available
// here, using the same form and confirm as the Workers tab.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';
import 'workers_screen.dart';

class WorkerHistoryScreen extends StatefulWidget {
  final Worker worker;
  const WorkerHistoryScreen({super.key, required this.worker});
  @override
  State<WorkerHistoryScreen> createState() => _WorkerHistoryScreenState();
}

class _WorkerHistoryScreenState extends State<WorkerHistoryScreen> {
  late Worker _worker;
  WorkerStats? _stats;
  WorkerMonthDetail? _detail;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  bool _loading = true;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _worker = widget.worker;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fresh = await Db.getWorkerById(_worker.id);
      final stats =
          await Db.getWorkerStats(_worker, _month.year, _month.month);
      final detail = await Db.getWorkerMonthDetail(
          _worker.id, _month.year, _month.month);
      if (mounted) {
        setState(() {
          if (fresh != null) _worker = fresh;
          _stats = stats;
          _detail = detail;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not load history. Please check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _changeMonth(int delta) async {
    setState(() => _month = DateTime(_month.year, _month.month + delta));
    await _load();
  }

  Future<void> _edit() async {
    final saved = await showWorkerForm(context, worker: _worker);
    if (saved) await _load();
  }

  Future<void> _delete() async {
    final yes = await confirmDelete(
      context,
      title: 'Remove this worker?',
      message:
          'Deleting ${_worker.name} will also delete all of their attendance, advance and payment records.',
    );
    if (!yes) return;
    setState(() => _busy = true);
    try {
      await Db.deleteWorker(_worker);
      if (mounted) {
        showMessage(context, '${_worker.name} deleted');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
  ];

  @override
  Widget build(BuildContext context) {
    final w = _worker;
    final s = _stats;
    final d = _detail;
    return Scaffold(
      appBar: AppBar(
        title: Text(w.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Edit worker',
            onPressed: _busy ? null : _edit,
          ),
          IconButton(
            icon: const Icon(Icons.delete),
            tooltip: 'Delete worker',
            onPressed: _busy ? null : _delete,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorView(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: Centered(
                    child: ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 26,
                                      child: Text(
                                        w.name.isNotEmpty
                                            ? w.name[0].toUpperCase()
                                            : '?',
                                        style: const TextStyle(fontSize: 22),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        w.name,
                                        style: const TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                _line('Email', w.email ?? '—'),
                                _line('Mobile', w.mobile ?? '—'),
                                _line(
                                    'Joining date',
                                    w.joiningDate == null
                                        ? '—'
                                        : fmtDate(w.joiningDate!)),
                                if (w.isMonthly) ...[
                                  _line('Monthly salary',
                                      inr(w.monthlySalary ?? 0)),
                                  _line('Shift hours',
                                      '${w.shiftHours} hours'),
                                ] else ...[
                                  _line('Daily rate', inr(w.dailyRate)),
                                  _line('Shift hours',
                                      '${w.shiftHours} hours'),
                                  _line('Hourly rate',
                                      '₹${w.hourlyRate.toStringAsFixed(0)}/hour'),
                                ],
                                if (!w.isActive)
                                  const Padding(
                                    padding: EdgeInsets.only(top: 8),
                                    child: Text('Inactive',
                                        style: TextStyle(color: Colors.red)),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.chevron_left),
                              onPressed: () => _changeMonth(-1),
                            ),
                            Expanded(
                              child: Text(
                                '${_months[_month.month - 1]} ${_month.year}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.chevron_right),
                              onPressed: () => _changeMonth(1),
                            ),
                          ],
                        ),
                        Card(
                          color: Colors.teal.shade50,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    '${_months[_month.month - 1]} ${_month.year}',
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),
                                _line('Present days',
                                    '${s!.presentDays} days'),
                                _line('Absent days',
                                    '${s.absentDays} days'),
                                if (s.worker.isMonthly) ...[
                                  _line('Full days', '${s.fullDays}'),
                                  _line('Half days', '${s.halfDays}'),
                                ],
                                _line('Overtime',
                                    '${s.overtimeHours.toStringAsFixed(1)} hours'),
                                _line('Gross pay', inr(s.grossPay)),
                                _line('Advances', inr(s.advances)),
                                const Divider(),
                                _line('Balance', inr(s.balance), bold: true),
                                if (s.lastClearDate != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      'Balance after clear on ${fmtDate(s.lastClearDate!)}.',
                                      style: const TextStyle(
                                          color: Colors.grey, fontSize: 12),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text('Attendance',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        if (d!.attendance.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No attendance recorded this month yet.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ...d.attendance.map((a) => Card(
                              child: ListTile(
                                title: Text(fmtDate(a.workDate)),
                                subtitle: Text(w.isMonthly
                                    ? '${a.isHalfDay ? 'Half day' : 'Full day'}'
                                        '${a.otHours > 0 ? '  •  OT ${a.otHours.toStringAsFixed(1)} hours' : ''}'
                                    : '${a.hours.toStringAsFixed(1)} hours'),
                                trailing: Text(
                                  inr(w.isMonthly
                                      ? w.monthlyDayAmount(
                                              daysInMonth(a.workDate.year,
                                                  a.workDate.month),
                                              half: a.isHalfDay) +
                                          a.otHours *
                                              w.monthlyOtRate(daysInMonth(
                                                  a.workDate.year,
                                                  a.workDate.month))
                                      : w.payFor(a.hours)),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            )),
                        const SizedBox(height: 12),
                        const Text('Advances',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        if (d.advances.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No advances this month.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ...d.advances.map((a) => Card(
                              child: ListTile(
                                title: Text(fmtDate(a.advanceDate)),
                                subtitle: Text(
                                  (a.note?.isNotEmpty == true)
                                      ? a.note!
                                      : 'Advance',
                                ),
                                trailing: Text(
                                  inr(a.amount),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            )),
                        const SizedBox(height: 12),
                        const Text('Payments & Clears',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        if (d.payments.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No payments this month.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ...d.payments.map((p) => Card(
                              child: ListTile(
                                title: Text(fmtDateTime(p.paidAt)),
                                subtitle: Text(
                                  'Cleared through ${fmtDate(p.clearedThroughDate)}'
                                  '${(p.note?.isNotEmpty == true) ? '\n${p.note!}' : ''}',
                                ),
                                trailing: Text(
                                  inr(p.amount),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            )),
                      ],
                    ),
                  ),
                ),
    );
  }

  Widget _line(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k),
            Text(v,
                style: TextStyle(
                    fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
          ],
        ),
      );
}
