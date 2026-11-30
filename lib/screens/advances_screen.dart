// Advances: add an advance for a worker, list them, delete.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';

class AdvancesScreen extends StatefulWidget {
  const AdvancesScreen({super.key});
  @override
  State<AdvancesScreen> createState() => _AdvancesScreenState();
}

class _AdvancesScreenState extends State<AdvancesScreen> {
  List<Worker> _workers = [];
  Worker? _selected;
  List<Advance> _list = [];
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
    await _loadList();
  }

  Future<void> _loadList() async {
    if (_selected == null) {
      return;
    }
    setState(() => _loading = true);
    final l = await Db.getAdvancesForWorker(_selected!.id);
    if (mounted) {
      setState(() {
        _list = l;
        _loading = false;
      });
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
                    const InputDecoration(labelText: 'Raqam (₹)'),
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
    if (amount <= 0) return;
    await Db.addAdvance(
        _selected!.id, amount, date, noteC.text.trim().isEmpty ? null : noteC.text.trim());
    await _loadList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: DropdownButtonFormField<Worker>(
              initialValue: _selected,
              decoration: const InputDecoration(
                  labelText: 'Worker chuno', border: OutlineInputBorder()),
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
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _list.isEmpty
                    ? const Center(child: Text('Koi advance nahi hai.'))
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
                                onPressed: () async {
                                  await Db.deleteAdvance(a.id);
                                  await _loadList();
                                },
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _selected == null ? null : _addAdvance,
        icon: const Icon(Icons.add),
        label: const Text('Advance Do'),
      ),
    );
  }
}
