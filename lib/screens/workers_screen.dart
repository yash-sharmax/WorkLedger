// Workers: list, add, edit, deactivate, delete.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';

class WorkersScreen extends StatefulWidget {
  // Bumped by HomeShell whenever this tab is selected; the screen reloads
  // its data when the token changes (see didUpdateWidget).
  final int refreshToken;
  const WorkersScreen({super.key, this.refreshToken = 0});
  @override
  State<WorkersScreen> createState() => _WorkersScreenState();
}

class _WorkersScreenState extends State<WorkersScreen> {
  List<Worker> _workers = [];
  bool _loading = true;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(WorkersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshToken != oldWidget.refreshToken) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final w = await Db.getWorkers();
      if (mounted) setState(() => _workers = w);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not load workers. Please check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showForm({Worker? worker}) async {
    late final AppSettings settings;
    try {
      settings = await Db.getSettings();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
      return;
    }
    if (!mounted) return;
    final formKey = GlobalKey<FormState>();
    final nameC = TextEditingController(text: worker?.name ?? '');
    final rateC = TextEditingController(
        text: worker != null ? worker.dailyRate.toStringAsFixed(0) : '');
    final hoursC = TextEditingController(
        text: '${worker?.shiftHours ?? settings.defaultShiftHours}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(worker == null ? 'New Worker' : 'Edit Worker'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameC,
                decoration: const InputDecoration(labelText: 'Name'),
                textCapitalization: TextCapitalization.words,
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Name is required' : null,
              ),
              TextFormField(
                controller: rateC,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Daily rate (₹ / shift)'),
                validator: (v) {
                  final r = double.tryParse((v ?? '').trim());
                  if (r == null || r <= 0) {
                    return 'Enter a daily rate above 0';
                  }
                  return null;
                },
              ),
              TextFormField(
                controller: hoursC,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Hours per shift'),
                validator: (v) {
                  final h = int.tryParse((v ?? '').trim());
                  if (h == null || h < 1 || h > 24) {
                    return 'Enter hours from 1 to 24';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() == true) {
                  Navigator.pop(ctx, true);
                }
              },
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return;
    final name = nameC.text.trim();
    final rate = double.parse(rateC.text.trim());
    final hours = int.parse(hoursC.text.trim());
    setState(() => _busy = true);
    try {
      if (worker == null) {
        await Db.addWorker(name, rate, hours);
      } else {
        await Db.updateWorker(worker, name, rate, hours);
      }
      if (mounted) {
        showMessage(context,
            worker == null ? 'Worker added' : 'Worker updated');
      }
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleActive(Worker w) async {
    setState(() => _busy = true);
    try {
      await Db.setWorkerActive(w, !w.isActive);
      if (mounted) {
        showMessage(context,
            w.isActive ? '${w.name} deactivated' : '${w.name} activated');
      }
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(Worker w) async {
    final yes = await confirmDelete(
      context,
      title: 'Remove this worker?',
      message:
          'Deleting ${w.name} will also delete all of their attendance, advance and payment records.',
    );
    if (!yes) return;
    setState(() => _busy = true);
    try {
      await Db.deleteWorker(w);
      if (mounted) showMessage(context, '${w.name} deleted');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorView(message: _error!, onRetry: _load)
              : _workers.isEmpty
                  ? const Center(
                      child: Text(
                          'No workers yet.\nTap + to add your first worker.',
                          textAlign: TextAlign.center))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: Centered(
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
                                  enabled: !_busy,
                                  onSelected: (v) async {
                                    if (v == 'edit') {
                                      await _showForm(worker: w);
                                    } else if (v == 'toggle') {
                                      await _toggleActive(w);
                                    } else if (v == 'delete') {
                                      await _delete(w);
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                        value: 'edit', child: Text('Edit')),
                                    PopupMenuItem(
                                        value: 'toggle',
                                        child: Text(w.isActive
                                            ? 'Deactivate'
                                            : 'Activate')),
                                    const PopupMenuItem(
                                        value: 'delete',
                                        child: Text('Delete')),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
      floatingActionButton: FloatingActionButton(
        onPressed: _busy ? null : () => _showForm(),
        tooltip: 'New worker',
        child: const Icon(Icons.add),
      ),
    );
  }
}
