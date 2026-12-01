// Workers: list, add, edit, deactivate, delete.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../cloudinary_service.dart';
import '../data_service.dart';
import '../models.dart';
import '../photo_picker.dart';
import '../widgets.dart';
import 'worker_profile_screen.dart';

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
  // Overall uncleared balance per worker id (what is still to be paid).
  Map<String, double> _remaining = {};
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
      final workers = await Db.getWorkers();
      // One call for all active workers' overall balances. Inactive
      // workers are not covered by getAllBalances, so fetch theirs
      // individually (rare).
      final balances = await Db.getAllBalances();
      final remaining = <String, double>{
        for (final b in balances) b.worker.id: b.balance
      };
      for (final worker in workers) {
        if (!remaining.containsKey(worker.id)) {
          remaining[worker.id] = (await Db.getBalance(worker)).balance;
        }
      }
      if (mounted) {
        setState(() {
          _workers = workers;
          _remaining = remaining;
        });
      }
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
    setState(() => _busy = true);
    try {
      final saved = await showWorkerForm(context, worker: worker);
      if (saved) await _load();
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
                                onTap: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          WorkerProfileScreen(worker: w),
                                    ),
                                  );
                                  await _load();
                                },
                                leading: workerAvatar(w),
                                title: Text(w.name,
                                    style: TextStyle(
                                        decoration: w.isActive
                                            ? null
                                            : TextDecoration.lineThrough)),
                                subtitle: Text(
                                    '${w.rateSummary}'
                                    '${w.isMonthly ? '' : '  •  ₹${w.hourlyRate.toStringAsFixed(0)}/hour'}'
                                    '${w.isActive ? '' : '  •  Inactive'}'
                                    '${w.email != null ? '\n${w.email}' : ''}'
                                    '${w.mobile != null && w.mobile!.isNotEmpty ? '  •  ${w.mobile}' : ''}'
                                    '${w.joiningDate != null ? '\nJoined ${fmtDate(w.joiningDate!)}' : ''}'
                                    '\nRemaining ${inr(_remaining[w.id] ?? 0)}'),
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

/// Add/edit worker dialog shared by the Workers list and the worker
/// history screen. Returns true when a worker was created or updated.
Future<bool> showWorkerForm(BuildContext context, {Worker? worker}) async {
  late final AppSettings settings;
  try {
    settings = await Db.getSettings();
  } catch (e) {
    if (context.mounted) showMessage(context, friendlyError(e), isError: true);
    return false;
  }
  if (!context.mounted) return false;
  final formKey = GlobalKey<FormState>();
  final nameC = TextEditingController(text: worker?.name ?? '');
  final emailC = TextEditingController(text: worker?.email ?? '');
  final mobileC = TextEditingController(text: worker?.mobile ?? '');
  DateTime joiningDate = worker?.joiningDate ?? DateTime.now();
  // Pay type: 'daily' (rate per shift, hours-based) or 'monthly'
  // (fixed salary per month, marked by days). Daily is the default so
  // the dialog behaves exactly as before for existing workers.
  String payType = worker?.payType ?? 'daily';
  final rateC = TextEditingController(
      text: worker != null && !worker.isMonthly
          ? worker.dailyRate.toStringAsFixed(0)
          : '');
  final salaryC = TextEditingController(
      text: worker != null && worker.isMonthly
          ? (worker.monthlySalary ?? 0).toStringAsFixed(0)
          : '');
  final hoursC = TextEditingController(
      text: '${worker?.shiftHours ?? settings.defaultShiftHours}');
  // Optional photo: picked bytes are kept here and uploaded only after
  // the worker is saved, so a failed upload never blocks creating the
  // worker.
  Uint8List? photoBytes;
  String? photoName;
  bool photoRemoved = false;
  // Optional document (new worker only): same pattern as the photo —
  // picked here, uploaded only after the worker exists.
  Uint8List? docBytes;
  String? docName;
  String docType = 'aadhaar';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialog) => AlertDialog(
        title: Text(worker == null ? 'New Worker' : 'Edit Worker'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (photoBytes != null)
                      CircleAvatar(
                        radius: 28,
                        backgroundImage: MemoryImage(photoBytes!),
                      )
                    else if (worker?.photoUrl != null && !photoRemoved)
                      workerAvatar(worker!, radius: 28)
                    else
                      const CircleAvatar(
                        radius: 28,
                        child: Icon(Icons.person),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Photo (optional)',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          Row(
                            children: [
                              TextButton(
                                onPressed: () async {
                                  // Camera / Gallery chooser + square
                                  // crop. Cancel at any step keeps the
                                  // dialog as-is; the photo stays optional.
                                  final picked =
                                      await pickWorkerPhoto(context);
                                  if (picked == null) return;
                                  setDialog(() {
                                    photoName = picked.$1;
                                    photoBytes = picked.$2;
                                    photoRemoved = false;
                                  });
                                },
                                child: const Text('Choose photo'),
                              ),
                              if (photoBytes != null ||
                                  (worker?.photoUrl != null &&
                                      !photoRemoved))
                                TextButton(
                                  onPressed: () => setDialog(() {
                                    photoBytes = null;
                                    photoName = null;
                                    photoRemoved = true;
                                  }),
                                  child: const Text('Remove',
                                      style: TextStyle(color: Colors.red)),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: nameC,
                  decoration: const InputDecoration(labelText: 'Name'),
                  textCapitalization: TextCapitalization.words,
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? 'Name is required'
                      : null,
                ),
                TextFormField(
                  controller: emailC,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                      labelText: 'Email (optional)'),
                  validator: (v) {
                    final e = (v ?? '').trim();
                    if (e.isNotEmpty && !e.contains('@')) {
                      return 'Enter a valid email address';
                    }
                    return null;
                  },
                ),
                TextFormField(
                  controller: mobileC,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                      labelText: 'Mobile number (required)'),
                  validator: (v) {
                    if (!isValidIndianMobile(v ?? '')) {
                      return 'Enter a valid 10-digit mobile number';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                          'Joining date: ${fmtDate(joiningDate)}'),
                    ),
                    TextButton(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: joiningDate,
                          firstDate: DateTime(2020),
                          lastDate: DateTime.now(),
                        );
                        if (picked != null) {
                          setDialog(() => joiningDate = picked);
                        }
                      },
                      child: const Text('Change'),
                    ),
                  ],
                ),
                if (worker == null)
                  const Text(
                    'The worker logs in with their mobile number and joining date (e.g. 01012026). The login account is created as soon as you save. Email is optional — only the mobile number is needed. No email verification is needed: the worker can log in right away.',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: payType,
                  decoration: const InputDecoration(
                    labelText: 'Pay type',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'daily', child: Text('Daily wage')),
                    DropdownMenuItem(
                        value: 'monthly', child: Text('Monthly salary')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialog(() => payType = v);
                  },
                ),
                const SizedBox(height: 8),
                if (payType == 'monthly') ...[
                  TextFormField(
                    controller: salaryC,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Monthly salary (₹ / month)'),
                    validator: (v) {
                      final s = double.tryParse((v ?? '').trim());
                      if (s == null || s <= 0) {
                        return 'Enter a monthly salary above 0';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Pay is calculated from marked days: full days count as one day, half days as half a day. OT hours are added on top.',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ] else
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
                if (worker == null) ...[
                  const SizedBox(height: 16),
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Add document (optional)',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'For example an Aadhaar card, so a worker cannot disappear with an advance. You can add more later from the worker\'s profile.',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: docType,
                    decoration: const InputDecoration(
                      labelText: 'Document type',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                          value: 'aadhaar', child: Text('Aadhaar Card')),
                      DropdownMenuItem(
                          value: 'pan', child: Text('PAN Card')),
                      DropdownMenuItem(
                          value: 'other', child: Text('Other')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialog(() => docType = v);
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.attach_file),
                          label: Text(docName ?? 'Choose file (photo or PDF)'),
                          onPressed: () async {
                            final picked = await pickFileBytes(
                              extensions: const [
                                'jpg',
                                'jpeg',
                                'png',
                                'pdf'
                              ],
                            );
                            if (picked == null) return;
                            setDialog(() {
                              docName = picked.$1;
                              docBytes = picked.$2;
                            });
                          },
                        ),
                      ),
                      if (docBytes != null)
                        TextButton(
                          onPressed: () => setDialog(() {
                            docBytes = null;
                            docName = null;
                          }),
                          child: const Text('Remove',
                              style: TextStyle(color: Colors.red)),
                        ),
                    ],
                  ),
                ],
              ],
            ),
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
    ),
  );
  if (ok != true) return false;
  final name = nameC.text.trim();
  final email = emailC.text.trim();
  final mobile = mobileC.text.trim();
  final monthly = payType == 'monthly';
  // Only the visible pay field is parsed — the hidden one is empty
  // and its validator never ran, so parsing it would throw.
  final rate = monthly ? 0.0 : double.parse(rateC.text.trim());
  final monthlySalary =
      monthly ? double.parse(salaryC.text.trim()) : null;
  final hours = int.parse(hoursC.text.trim());
  try {
    Worker savedWorker;
    if (worker == null) {
      final result = await Db.createWorker(
        name: name,
        email: email.isEmpty ? null : email,
        mobile: mobile,
        joiningDate: joiningDate,
        dailyRate: rate,
        shiftHours: hours,
        payType: payType,
        monthlySalary: monthlySalary,
      );
      savedWorker = result.worker;
      if (context.mounted) {
        showMessage(
          context,
          result.authCreated
              ? 'Worker added. Login account created — they log in with mobile ${normalizeMobile(mobile)} and joining date ${ddmmyyyy(joiningDate)} as the password.'
              : 'Worker added, but ${result.authError ?? 'the login account could not be created.'}',
          isError: !result.authCreated,
        );
      }
    } else {
      await Db.updateWorker(
        worker,
        name,
        rate,
        hours,
        email: email.isEmpty ? null : email,
        mobile: mobile,
        joiningDate: joiningDate,
        payType: payType,
        monthlySalary: monthlySalary,
      );
      savedWorker = worker;
      if (photoRemoved) {
        await Db.updateWorkerPhoto(worker, null);
      }
      if (context.mounted) showMessage(context, 'Worker updated');
    }
    // Optional photo: uploaded only after the worker exists, so a
    // failed upload never blocks creating or updating the worker.
    if (photoBytes != null) {
      try {
        final url = await CloudinaryService.uploadDocument(
          bytes: photoBytes!,
          fileName: photoName ?? 'photo.jpg',
        );
        await Db.updateWorkerPhoto(savedWorker, url);
      } catch (e) {
        if (context.mounted) {
          showMessage(
            context,
            'Worker saved, but the photo could not be uploaded: ${friendlyError(e)}',
            isError: true,
          );
        }
      }
    }
    // Optional document (new worker only): uploaded only after the
    // worker exists, so a failed upload never blocks creating the
    // worker. More documents can be added later from the profile.
    if (worker == null && docBytes != null) {
      try {
        final url = await CloudinaryService.uploadDocument(
          bytes: docBytes!,
          fileName: docName ?? 'document.pdf',
        );
        await Db.addWorkerDocument(
          workerId: savedWorker.id,
          docType: docType,
          fileUrl: url,
        );
      } catch (e) {
        if (context.mounted) {
          showMessage(
            context,
            'Worker saved, but the document could not be uploaded: ${friendlyError(e)}',
            isError: true,
          );
        }
      }
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      showMessage(context, friendlyError(e), isError: true);
    }
    return false;
  }
}
