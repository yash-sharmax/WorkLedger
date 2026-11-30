// Payments with CLEAR & RESET + Advances (two tabs).
// Paying a worker marks his hisaab CLEAR up to the chosen date (with date +
// time recorded). After that, the balance restarts from zero for work after
// the clear date — old cleared amounts are NEVER added again.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';
import 'advances_screen.dart';

class PaymentsScreen extends StatelessWidget {
  const PaymentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: TabBar(
          tabs: [
            Tab(icon: Icon(Icons.payments), text: 'Pay / Clear'),
            Tab(icon: Icon(Icons.arrow_downward), text: 'Advances'),
          ],
        ),
        body: TabBarView(
          children: [
            _PayTab(),
            AdvancesScreen(),
          ],
        ),
      ),
    );
  }
}

class _PayTab extends StatefulWidget {
  const _PayTab();
  @override
  State<_PayTab> createState() => _PayTabState();
}

class _PayTabState extends State<_PayTab> {
  List<Worker> _workers = [];
  Worker? _selected;
  WorkerBalance? _balance;
  List<Payment> _history = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadWorkers();
  }

  Future<void> _loadWorkers() async {
    final w = await Db.getWorkers(activeOnly: true);
    if (!mounted) return;
    setState(() {
      _workers = w;
      _selected = w.isNotEmpty ? w.first : null;
    });
    await _loadDetails();
  }

  Future<void> _loadDetails() async {
    if (_selected == null) return;
    setState(() => _loading = true);
    final b = await Db.getBalance(_selected!);
    final h = await Db.getPaymentsForWorker(_selected!.id);
    if (mounted) {
      setState(() {
        _balance = b;
        _history = h;
        _loading = false;
      });
    }
  }

  Future<void> _pay() async {
    if (_selected == null || _balance == null) return;
    final amountC = TextEditingController(
        text: _balance!.balance > 0
            ? _balance!.balance.toStringAsFixed(0)
            : '');
    final noteC = TextEditingController();
    DateTime clearDate = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Pay — ${_selected!.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Balance due: ${inr(_balance!.balance)}',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              TextField(
                controller: amountC,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Amount (₹)'),
              ),
              TextField(
                controller: noteC,
                decoration:
                    const InputDecoration(labelText: 'Note (optional)'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Clear up to which date?',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Row(
                children: [
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: clearDate,
                        firstDate: DateTime(2024),
                        lastDate: DateTime.now(),
                      );
                      if (d != null) setD(() => clearDate = d);
                    },
                    child: Text(fmtDate(clearDate)),
                  ),
                  const Expanded(
                    child: Text(
                      'The account will be marked CLEAR up to this date. From the next day, the balance starts again from zero.',
                      style: TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Mark Clear')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final amount = double.tryParse(amountC.text.trim()) ?? 0;
    if (amount <= 0) return;
    await Db.addPayment(_selected!.id, amount, clearDate,
        noteC.text.trim().isEmpty ? null : noteC.text.trim());
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(
              '${inr(amount)} paid — cleared up to ${fmtDate(clearDate)}')));
    }
    await _loadDetails();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: DropdownButtonFormField<Worker>(
            initialValue: _selected,
            decoration: const InputDecoration(
                labelText: 'Select worker', border: OutlineInputBorder()),
            items: _workers
                .map((w) => DropdownMenuItem(value: w, child: Text(w.name)))
                .toList(),
            onChanged: (w) async {
              setState(() => _selected = w);
              await _loadDetails();
            },
          ),
        ),
        if (_balance != null)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            color: Colors.teal.shade50,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Balance due',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      Text(inr(_balance!.balance),
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 20,
                              color: _balance!.balance > 0
                                  ? Colors.red.shade700
                                  : Colors.green)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Pay: ${inr(_balance!.grossPay)}'),
                      Text('Advance: ${inr(_balance!.advances)}'),
                    ],
                  ),
                  if (_balance!.lastClearDate != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Last cleared: up to ${fmtDate(_balance!.lastClearDate!)}',
                        style: const TextStyle(
                            color: Colors.grey, fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _pay,
                      icon: const Icon(Icons.check_circle),
                      label: const Text('Pay / Mark Clear'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text('Clear History',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _history.isEmpty
                  ? const Center(
                      child: Text('No payments yet.'))
                  : ListView.builder(
                      itemCount: _history.length,
                      itemBuilder: (ctx, i) {
                        final p = _history[i];
                        return Card(
                          child: ListTile(
                            leading: const Icon(Icons.check_circle,
                                color: Colors.green),
                            title: Text(
                                '${inr(p.amount)}  •  cleared up to ${fmtDate(p.clearedThroughDate)}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            subtitle: Text(
                                '${fmtDateTime(p.paidAt)}${p.note != null ? ' • ${p.note}' : ''}'),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
