// Dashboard: per-worker current balance (baki dena) + month summary.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';

class DashboardScreen extends StatefulWidget {
  // Bumped by HomeShell whenever this tab is selected; the screen reloads
  // its data when the token changes (see didUpdateWidget).
  final int refreshToken;
  const DashboardScreen({super.key, this.refreshToken = 0});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  List<WorkerBalance> _balances = [];
  String _managerName = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshToken != oldWidget.refreshToken) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final b = await Db.getAllBalances();
      String name = '';
      try {
        name = (await Db.getMyProfile()).name;
      } catch (_) {}
      if (mounted) {
        setState(() {
          _balances = b;
          _managerName = name;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error =
            'Could not load the dashboard. Please check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Time-based greeting (device local time — IST on the manager's
  /// phone). "Good morning, `<name>`" / afternoon / evening.
  String get _greeting {
    final hour = DateTime.now().hour;
    final when =
        hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';
    return _managerName.isEmpty ? when : '$when, $_managerName';
  }

  @override
  Widget build(BuildContext context) {
    final totalBalance =
        _balances.fold<double>(0, (s, b) => s + b.balance);
    final totalGross = _balances.fold<double>(0, (s, b) => s + b.grossPay);
    final totalAdv = _balances.fold<double>(0, (s, b) => s + b.advances);
    final totalHours = _balances.fold<double>(0, (s, b) => s + b.totalHours);

    return RefreshIndicator(
      onRefresh: _load,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorView(message: _error!, onRetry: _load)
              : Centered(
                  child: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 12),
                      child: Text(
                        _greeting,
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold),
                      ),
                    ),
                    Card(
                      color: Colors.teal.shade50,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text("Overall Balance Due",
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            _row('Total hours', '${totalHours.toStringAsFixed(1)} hours'),
                            _row('Total pay (gross)', inr(totalGross)),
                            _row('Advances given', inr(totalAdv)),
                            const Divider(),
                            _row('TOTAL BALANCE DUE', inr(totalBalance),
                                bold: true),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_balances.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No workers yet.\nGo to the Workers tab to add your first worker.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ..._balances.map((b) => Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              child: Text(b.worker.name.isNotEmpty
                                  ? b.worker.name[0].toUpperCase()
                                  : '?'),
                            ),
                            title: Text(b.worker.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            subtitle: Text(
                              b.worker.isMonthly
                                  ? '${b.fullDays}F ${b.halfDays}H'
                                      '  •  OT ${b.overtimeHours.toStringAsFixed(1)} hours'
                                      '  •  ${inr(b.worker.monthlySalary ?? 0)}/month'
                                  : '${b.totalHours.toStringAsFixed(1)} hours'
                                      '  •  OT ${b.overtimeHours.toStringAsFixed(1)} hours'
                                      '  •  Rate ${inr(b.worker.dailyRate)}/${b.worker.shiftHours}h',
                            ),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(inr(b.balance),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: b.balance > 0
                                          ? Colors.red.shade700
                                          : Colors.green,
                                    )),
                                const Text('balance due',
                                    style: TextStyle(fontSize: 11)),
                              ],
                            ),
                          ),
                        )),
                    if (_balances.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          'Balance = pay for work after the last clear − advances. '
                          'Cleared amounts are never added again.',
                          style: TextStyle(
                              color: Colors.grey.shade600, fontSize: 12),
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                )),
    );
  }

  Widget _row(String label, String value, {bool bold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(
                  fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
          Text(value,
              style: TextStyle(
                  fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
        ],
      ),
    );
  }
}
