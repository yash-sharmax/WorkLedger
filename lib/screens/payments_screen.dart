// Payments with CLEAR & RESET + Advances (two tabs).
// Paying a worker marks his hisaab CLEAR up to the chosen date (with date +
// time recorded). After that, the balance restarts from zero for work after
// the clear date — old cleared amounts are NEVER added again.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';
import 'advances_screen.dart';

class PaymentsScreen extends StatefulWidget {
  // Bumped by HomeShell whenever this tab is selected; both inner tabs
  // reload their data when the token changes (see didUpdateWidget).
  final int refreshToken;
  const PaymentsScreen({super.key, this.refreshToken = 0});
  @override
  State<PaymentsScreen> createState() => _PaymentsScreenState();
}

class _PaymentsScreenState extends State<PaymentsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  // Bumped for an inner tab whenever it is selected, so it reloads its
  // data instead of showing stale data (TabBarView keeps tabs alive).
  final List<int> _innerTokens = [0, 0];
  int _prevIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(_onTabChanged);
  }

  void _onTabChanged() {
    if (_tabController.index != _prevIndex) {
      _prevIndex = _tabController.index;
      setState(() => _innerTokens[_tabController.index]++);
    }
  }

  @override
  void didUpdateWidget(PaymentsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshToken != oldWidget.refreshToken) {
      setState(() => _innerTokens[_tabController.index]++);
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TabBar(
        controller: _tabController,
        tabs: const [
          Tab(icon: Icon(Icons.payments), text: 'Pay / Clear'),
          Tab(icon: Icon(Icons.arrow_downward), text: 'Advances'),
        ],
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _PayTab(refreshToken: _innerTokens[0]),
          AdvancesScreen(refreshToken: _innerTokens[1]),
        ],
      ),
    );
  }
}

class _PayTab extends StatefulWidget {
  // Bumped by PaymentsScreen whenever this tab is selected; the tab reloads
  // its data when the token changes (see didUpdateWidget).
  final int refreshToken;
  const _PayTab({this.refreshToken = 0});
  @override
  State<_PayTab> createState() => _PayTabState();
}

class _PayTabState extends State<_PayTab> {
  List<Worker> _workers = [];
  Worker? _selected;
  WorkerBalance? _balance;
  List<Payment> _history = [];
  bool _loading = true;
  bool _paying = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadWorkers();
  }

  @override
  void didUpdateWidget(_PayTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshToken != oldWidget.refreshToken) _loadWorkers();
  }

  Future<void> _loadWorkers() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final w = await Db.getWorkers(activeOnly: true);
      if (!mounted) return;
      setState(() {
        _workers = w;
        _selected = w.isNotEmpty ? w.first : null;
      });
      await _loadDetails();
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Could not load workers. Please check your connection and try again.';
        });
      }
    }
  }

  Future<void> _loadDetails() async {
    if (_selected == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    try {
      final b = await Db.getBalance(_selected!);
      final h = await Db.getPaymentsForWorker(_selected!.id);
      if (mounted) {
        setState(() {
          _balance = b;
          _history = h;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Could not load this worker. Please check your connection and try again.';
        });
      }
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
    if (amount <= 0) {
      if (mounted) {
        showMessage(context, 'Enter an amount above 0.', isError: true);
      }
      return;
    }
    setState(() => _paying = true);
    try {
      await Db.addPayment(_selected!.id, amount, clearDate,
          noteC.text.trim().isEmpty ? null : noteC.text.trim());
      if (mounted) {
        showMessage(context,
            '${inr(amount)} paid — cleared up to ${fmtDate(clearDate)}. Balance restarts from zero from the next day.');
      }
      await _loadDetails();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ErrorView(message: _error!, onRetry: _loadWorkers);
    }
    if (_workers.isEmpty) {
      return const Center(
        child: Text('No active workers yet.\nAdd a worker first.',
            textAlign: TextAlign.center),
      );
    }
    return Centered(
      child: Column(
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
                        onPressed: _paying ? null : _pay,
                        icon: _paying
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2))
                            : const Icon(Icons.check_circle),
                        label: Text(
                            _paying ? 'Saving...' : 'Pay / Mark Clear'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Clear & Reset: paying marks the account CLEAR up to the date you choose. Work after that date starts a fresh balance from zero — cleared amounts are never counted again.',
                      style: TextStyle(color: Colors.grey, fontSize: 12),
                      textAlign: TextAlign.center,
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
                  style:
                      TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
          ),
          Expanded(
            child: _history.isEmpty
                ? const Center(child: Text('No payments yet.'))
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
                              style:
                                  const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(
                              '${fmtDateTime(p.paidAt)}${p.note != null ? ' • ${p.note}' : ''}'),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
