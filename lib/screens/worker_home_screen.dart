// Worker home: my full profile, my month's attendance + salary, and
// change password. Workers see everything about themselves, including
// joining date and mobile number.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';

class WorkerHomeScreen extends StatefulWidget {
  const WorkerHomeScreen({super.key});
  @override
  State<WorkerHomeScreen> createState() => _WorkerHomeScreenState();
}

class _WorkerHomeScreenState extends State<WorkerHomeScreen> {
  Worker? _worker;
  WorkerStats? _stats;
  List<AttendanceRow> _monthAtt = [];
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  bool _loading = true;
  String? _error;

  final _newPass = TextEditingController();
  final _confirmPass = TextEditingController();
  bool _showNew = false;
  bool _showConfirm = false;
  bool _changing = false;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _newPass.dispose();
    _confirmPass.dispose();
    super.dispose();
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
      final att = await Db.getAttendanceForWorker(w.id, asWorker: true);
      final start = DateTime(_month.year, _month.month, 1);
      final end = DateTime(_month.year, _month.month + 1, 0);
      final monthAtt = att
          .where((a) =>
              !a.workDate.isBefore(start) && !a.workDate.isAfter(end))
          .toList();
      if (mounted) {
        setState(() {
          _worker = w;
          _stats = stats;
          _monthAtt = monthAtt;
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

  Future<void> _changePassword() async {
    final np = _newPass.text;
    if (np.length < 6) {
      showMessage(context, 'The new password must be at least 6 characters.',
          isError: true);
      return;
    }
    if (np != _confirmPass.text) {
      showMessage(context, 'Passwords do not match. Please try again.',
          isError: true);
      return;
    }
    setState(() => _changing = true);
    try {
      await Db.changePassword(np);
      _newPass.clear();
      _confirmPass.clear();
      if (mounted) showMessage(context, 'Password changed');
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  Future<void> _logout() async {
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

  Future<void> _deleteAccount() async {
    final yes = await confirmDelete(
      context,
      title: 'Delete account?',
      message:
          'Your login will be deleted. Your work records stay with your manager.',
    );
    if (!yes) return;
    setState(() => _deleting = true);
    try {
      final ok = await Db.deleteWorkerAccount();
      if (!ok) {
        if (mounted) {
          showMessage(context,
              'Your login could not be removed. Please try again.',
              isError: true);
        }
        return;
      }
      // Login removed — sign out; the auth gate shows the login screen.
      try {
        await Supabase.instance.client.auth.signOut();
      } catch (_) {}
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _deleting = false);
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('My Profile'),
        actions: [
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
                                    CircleAvatar(
                                      radius: 26,
                                      child: Text(
                                        w!.name.isNotEmpty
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
                                _line('Daily rate', inr(w.dailyRate)),
                                _line('Shift hours', '${w.shiftHours} hours'),
                                _line('Hourly rate',
                                    '₹${w.hourlyRate.toStringAsFixed(0)}/hour'),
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
                                const Text('This Month',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),
                                _line('Present days',
                                    '${s!.presentDays} days'),
                                _line('Absent days',
                                    '${s.absentDays} days'),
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
                                subtitle: Text(
                                    '${a.hours.toStringAsFixed(1)} hours'),
                                trailing: Text(
                                  inr(w.payFor(a.hours)),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            )),
                        const SizedBox(height: 12),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Change Password',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold)),
                                const Text(
                                  'Your first password is your joining date (DDMMYYYY). You can change it here.',
                                  style: TextStyle(
                                      color: Colors.grey, fontSize: 12),
                                ),
                                const SizedBox(height: 12),
                                TextField(
                                  controller: _newPass,
                                  obscureText: !_showNew,
                                  decoration: InputDecoration(
                                    labelText: 'New password',
                                    border: const OutlineInputBorder(),
                                    prefixIcon: const Icon(Icons.lock),
                                    suffixIcon: IconButton(
                                      icon: Icon(_showNew
                                          ? Icons.visibility_off
                                          : Icons.visibility),
                                      onPressed: () => setState(
                                          () => _showNew = !_showNew),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TextField(
                                  controller: _confirmPass,
                                  obscureText: !_showConfirm,
                                  decoration: InputDecoration(
                                    labelText: 'Confirm new password',
                                    border: const OutlineInputBorder(),
                                    prefixIcon:
                                        const Icon(Icons.lock_outline),
                                    suffixIcon: IconButton(
                                      icon: Icon(_showConfirm
                                          ? Icons.visibility_off
                                          : Icons.visibility),
                                      onPressed: () => setState(() =>
                                          _showConfirm = !_showConfirm),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton(
                                    onPressed:
                                        _changing ? null : _changePassword,
                                    child: _changing
                                        ? const SizedBox(
                                            height: 18,
                                            width: 18,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2))
                                        : const Text('Change Password'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          color: Colors.red.shade50,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Delete Account',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.red)),
                                const SizedBox(height: 4),
                                const Text(
                                  'Your login will be deleted. Your work records stay with your manager.',
                                  style: TextStyle(
                                      color: Colors.grey, fontSize: 12),
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton(
                                    style: FilledButton.styleFrom(
                                        backgroundColor: Colors.red),
                                    onPressed:
                                        _deleting ? null : _deleteAccount,
                                    child: _deleting
                                        ? const SizedBox(
                                            height: 18,
                                            width: 18,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2))
                                        : const Text('Delete My Account'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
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
