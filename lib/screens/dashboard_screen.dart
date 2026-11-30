// Dashboard: per-worker current balance (baki dena) + month summary.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  List<WorkerBalance> _balances = [];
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
      final b = await Db.getAllBalances();
      if (mounted) setState(() => _balances = b);
    } catch (e) {
      if (mounted) setState(() => _error = 'Load nahi hua: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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
              ? Center(child: Text(_error!))
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Card(
                      color: Colors.teal.shade50,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Is mahine ka hisaab',
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            _row('Kul ghante', '${totalHours.toStringAsFixed(1)} ghante'),
                            _row('Kul pagar (gross)', inr(totalGross)),
                            _row('Advance diye', inr(totalAdv)),
                            const Divider(),
                            _row('KUL BAKI DENA', inr(totalBalance),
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
                          'Abhi koi worker nahi hai.\nWorkers tab me jaa kar pehla worker add karo.',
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
                              '${b.totalHours.toStringAsFixed(1)} ghante'
                              '  •  OT ${b.overtimeHours.toStringAsFixed(1)} ghante'
                              '  •  Rate ${inr(b.worker.dailyRate)}/${b.worker.shiftHours}gh',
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
                                const Text('baki dena',
                                    style: TextStyle(fontSize: 11)),
                              ],
                            ),
                          ),
                        )),
                    if (_balances.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(
                          'Balance = clear ke baad ke kaam ki pagar − advance. '
                          'Clear ki hui raqam dobara nahi judti.',
                          style: TextStyle(
                              color: Colors.grey.shade600, fontSize: 12),
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                ),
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
