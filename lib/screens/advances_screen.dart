// Advances: add an advance for a worker, list them, delete.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';

class AdvancesScreen extends StatefulWidget {
  // Bumped by PaymentsScreen whenever this tab is selected; the screen
  // reloads its data when the token changes (see didUpdateWidget).
  final int refreshToken;
  const AdvancesScreen({super.key, this.refreshToken = 0});
  @override
  State<AdvancesScreen> createState() => _AdvancesScreenState();
}

class _AdvancesScreenState extends State<AdvancesScreen> {
  List<Worker> _workers = [];
  Worker? _selected;
  List<Advance> _list = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadWorkers();
  }

  @override
  void didUpdateWidget(AdvancesScreen oldWidget) {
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
      await _loadList();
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

  Future<void> _loadList() async {
    if (_selected == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    try {
      final l = await Db.getAdvancesForWorker(_selected!.id);
      if (mounted) {
        setState(() {
          _list = l;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Could not load advances. Please check your connection and try again.';
        });
      }
    }
  }

  Future<void> _addAdvance() async {
    if (_selected == null) return;
    final amountC = TextEditingController();
    final noteC = TextEditingController();
    DateTime date = DateTime.now();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Advance — ${_selected!.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: amountC,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'Amount (₹)'),
              ),
              TextField(
                controller: noteC,
                decoration:
                    const InputDecoration(labelText: 'Note (optional)'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Text('Date: '),
                  TextButton(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: date,
                        firstDate: DateTime(2024),
                        lastDate: DateTime.now(),
                      );
                      if (d != null) setD(() => date = d);
                    },
                    child: Text(fmtDate(date)),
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
                child: const Text('Save')),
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
    setState(() => _busy = true);
    try {
      await Db.addAdvance(_selected!.id, amount, date,
          noteC.text.trim().isEmpty ? null : noteC.text.trim());
      if (mounted) showMessage(context, 'Advance of ${inr(amount)} saved');
      await _loadList();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAdvance(Advance a) async {
    final yes = await confirmDelete(
      context,
      title: 'Delete this advance?',
      message: 'This will remove the advance of ${inr(a.amount)} '
          'dated ${fmtDate(a.advanceDate)}.',
    );
    if (!yes) return;
    setState(() => _busy = true);
    try {
      await Db.deleteAdvance(a.id);
      if (mounted) showMessage(context, 'Advance deleted');
      await _loadList();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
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
      child: Scaffold(
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: DropdownButtonFormField<Worker>(
                initialValue: _selected,
                decoration: const InputDecoration(
                    labelText: 'Select worker', border: OutlineInputBorder()),
                items: _workers
                    .map((w) =>
                        DropdownMenuItem(value: w, child: Text(w.name)))
                    .toList(),
                onChanged: (w) async {
                  setState(() => _selected = w);
                  await _loadList();
                },
              ),
            ),
            Expanded(
              child: _list.isEmpty
                  ? const Center(child: Text('No advances yet.'))
                  : ListView.builder(
                      itemCount: _list.length,
                      itemBuilder: (ctx, i) {
                        final a = _list[i];
                        return Card(
                          child: ListTile(
                            leading: const Icon(Icons.arrow_downward,
                                color: Colors.orange),
                            title: Text(inr(a.amount),
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold)),
                            subtitle: Text(
                                '${fmtDate(a.advanceDate)}${a.note != null ? ' • ${a.note}' : ''}'),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete,
                                  color: Colors.red),
                              tooltip: 'Delete advance',
                              onPressed:
                                  _busy ? null : () => _deleteAdvance(a),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed:
              (_selected == null || _busy) ? null : _addAdvance,
          icon: const Icon(Icons.add),
          label: const Text('Give Advance'),
        ),
      ),
    );
  }
}
