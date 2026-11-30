// Workers: list, add, edit, deactivate, delete.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';

class WorkersScreen extends StatefulWidget {
  const WorkersScreen({super.key});
  @override
  State<WorkersScreen> createState() => _WorkersScreenState();
}

class _WorkersScreenState extends State<WorkersScreen> {
  List<Worker> _workers = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final w = await Db.getWorkers();
      if (mounted) setState(() => _workers = w);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showForm({Worker? worker}) async {
    final settings = await Db.getSettings();
    if (!mounted) return;
    final nameC = TextEditingController(text: worker?.name ?? '');
    final rateC = TextEditingController(
        text: worker != null ? worker.dailyRate.toStringAsFixed(0) : '');
    final hoursC = TextEditingController(
        text: '${worker?.shiftHours ?? settings.defaultShiftHours}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(worker == null ? 'New Worker' : 'Edit Worker'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameC,
              decoration: const InputDecoration(labelText: 'Name'),
              textCapitalization: TextCapitalization.words,
            ),
            TextField(
              controller: rateC,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Daily rate (₹ / shift)'),
            ),
            TextField(
              controller: hoursC,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Hours per shift'),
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
    );
    if (ok != true) return;
    final name = nameC.text.trim();
    final rate = double.tryParse(rateC.text.trim()) ?? 0;
    final hours = int.tryParse(hoursC.text.trim()) ?? 8;
    if (name.isEmpty || rate <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Enter a name and a valid daily rate')));
      }
      return;
    }
    if (worker == null) {
      await Db.addWorker(name, rate, hours);
    } else {
      await Db.updateWorker(worker, name, rate, hours);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _workers.isEmpty
              ? const Center(
                  child: Text('No workers yet.\nTap + to add your first worker.',
                      textAlign: TextAlign.center))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.builder(
                    itemCount: _workers.length,
                    itemBuilder: (ctx, i) {
                      final w = _workers[i];
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                              child: Text(w.name.isNotEmpty
                                  ? w.name[0].toUpperCase()
                                  : '?')),
                          title: Text(w.name,
                              style: TextStyle(
                                  decoration: w.isActive
                                      ? null
                                      : TextDecoration.lineThrough)),
                          subtitle: Text(
                              '${inr(w.dailyRate)} / ${w.shiftHours} hours'
                              '  •  ₹${w.hourlyRate.toStringAsFixed(0)}/hour'
                              '${w.isActive ? '' : '  •  Inactive'}'),
                          trailing: PopupMenuButton<String>(
                            onSelected: (v) async {
                              if (v == 'edit') {
                                await _showForm(worker: w);
                              } else if (v == 'toggle') {
                                await Db.setWorkerActive(w, !w.isActive);
                                await _load();
                              } else if (v == 'delete') {
                                final yes = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: const Text('Remove this worker?'),
                                    content: Text(
                                        'Deleting ${w.name} will also delete all of their attendance, advance and payment records.'),
                                    actions: [
                                      TextButton(
                                          onPressed: () =>
                                              Navigator.pop(c, false),
                                          child: const Text('Cancel')),
                                      FilledButton(
                                          onPressed: () =>
                                              Navigator.pop(c, true),
                                          child: const Text('Delete')),
                                    ],
                                  ),
                                );
                                if (yes == true) {
                                  await Db.deleteWorker(w);
                                  await _load();
                                }
                              }
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                  value: 'edit', child: Text('Edit')),
                              PopupMenuItem(
                                  value: 'toggle',
                                  child: Text(
                                      w.isActive ? 'Deactivate' : 'Activate')),
                              const PopupMenuItem(
                                  value: 'delete', child: Text('Delete')),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showForm(),
        tooltip: 'New worker',
        child: const Icon(Icons.add),
      ),
    );
  }
}
