// Worker home: my full profile, my month's attendance + salary, and my
// full history (attendance, advances, payments) for the selected month.
// Change Password and Delete Account live inside Settings (gear icon),
// not on this screen. Workers see everything about themselves,
// including joining date and mobile number.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';
import 'worker_settings_screen.dart';

class WorkerHomeScreen extends StatefulWidget {
  const WorkerHomeScreen({super.key});
  @override
  State<WorkerHomeScreen> createState() => _WorkerHomeScreenState();
}

class _WorkerHomeScreenState extends State<WorkerHomeScreen> {
  Worker? _worker;
  WorkerStats? _stats;
  List<AttendanceRow> _monthAtt = [];
  List<Advance> _monthAdv = [];
  List<Payment> _monthPay = [];
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final w = await Db.getMyWorkerRow();
      if (w == null) {
        if (mounted) {
          setState(() => _error =
              'No worker profile is linked to this account. Please ask your manager to check the email on your worker record.');
        }
        return;
      }
      final stats = await Db.getWorkerStats(w, _month.year, _month.month);
      final detail = await Db.getWorkerMonthDetail(w.id, _month.year,
          _month.month,
          asWorker: true);
      if (mounted) {
        setState(() {
          _worker = w;
          _stats = stats;
          _monthAtt = detail.attendance;
          _monthAdv = detail.advances;
          _monthPay = detail.payments;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not load your profile. Please check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _changeMonth(int delta) async {
    setState(
        () => _month = DateTime(_month.year, _month.month + delta));
    await _load();
  }

  Future<void> _logout() async {
    if (!await confirmLogout(context)) return;
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (_) {
      if (mounted) {
        showMessage(context,
            'Could not log out. Please check your connection and try again.',
            isError: true);
      }
    }
  }

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const WorkerSettingsScreen()),
    );
  }

  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
  ];

  @override
  Widget build(BuildContext context) {
    final w = _worker;
    final s = _stats;
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Profile'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: _openSettings,
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: _logout,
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
                                    // The `!` also promotes `w` to non-null
                                    // for the rest of this build method.
                                    workerAvatar(w!, radius: 26),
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
                        // Overall amount still to be received (after the
                        // last clear). s.balance comes from Db.getBalance,
                        // so this is the uncleared balance, not just this
                        // month's figure.
                        Card(
                          color: Colors.teal.shade100,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text('Remaining to receive',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold)),
                                Text(inr(s!.balance),
                                    style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold)),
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
                                const Text('This Month',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),
                                _line('Present days',
                                    '${s.presentDays} days'),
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
                        if (_monthAtt.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No attendance recorded this month yet.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ..._monthAtt.map((a) => Card(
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
                        if (_monthAdv.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No advances this month.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ..._monthAdv.map((a) => Card(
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
                        if (_monthPay.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No payments this month.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ..._monthPay.map((p) => Card(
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
