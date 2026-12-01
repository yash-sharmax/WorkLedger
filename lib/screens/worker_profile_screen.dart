// Worker Profile (manager side): all of one worker's details in one
// place — contact, joining date, rate, balance summary — plus their
// documents (e.g. Aadhaar, stored on Cloudinary). Reached by tapping a
// worker in the Workers list. Edit and full History are one tap away.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../cloudinary_service.dart';
import '../config/cloudinary_config.dart';
import '../data_service.dart';
import '../models.dart';
import '../photo_picker.dart';
import '../widgets.dart';
import 'worker_history_screen.dart';
import 'workers_screen.dart';

class WorkerProfileScreen extends StatefulWidget {
  final Worker worker;
  const WorkerProfileScreen({super.key, required this.worker});
  @override
  State<WorkerProfileScreen> createState() => _WorkerProfileScreenState();
}

class _WorkerProfileScreenState extends State<WorkerProfileScreen> {
  late Worker _worker;
  WorkerBalance? _balance;
  WorkerStats? _stats;
  List<WorkerDocument> _docs = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  // Documents load independently: if they fail (e.g. a missing table
  // permission), the rest of the profile still shows and this flag
  // drives a small warning under Documents instead of the whole
  // screen failing.
  bool _docsError = false;

  @override
  void initState() {
    super.initState();
    _worker = widget.worker;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _docsError = false;
    });
    try {
      final fresh = await Db.getWorkerById(_worker.id);
      final w = fresh ?? _worker;
      final balance = await Db.getBalance(w);
      final now = DateTime.now();
      final stats = await Db.getWorkerStats(w, now.year, now.month);
      // Documents are optional: load them on their own so a failure
      // here never hides the worker's details, balance and stats.
      List<WorkerDocument> docs = [];
      bool docsError = false;
      try {
        docs = await Db.getWorkerDocuments(w.id);
      } catch (_) {
        docsError = true;
      }
      if (mounted) {
        setState(() {
          _worker = w;
          _balance = balance;
          _stats = stats;
          _docs = docs;
          _docsError = docsError;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Could not load this worker. Please check your connection and try again.';
        });
      }
    }
  }

  Future<void> _edit() async {
    setState(() => _busy = true);
    try {
      final saved = await showWorkerForm(context, worker: _worker);
      if (saved) await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openHistory() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => WorkerHistoryScreen(worker: _worker),
      ),
    );
    await _load();
  }

  Future<void> _uploadDocument() async {
    if (!CloudinaryConfig.isConfigured) {
      showMessage(
        context,
        'Document upload is not set up yet. Ask the manager to add the Cloudinary details.',
        isError: true,
      );
      return;
    }
    String docType = 'aadhaar';
    String? fileName;
    Uint8List? bytes;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => _PickDocumentDialog(
        onPick: (name, data) {
          fileName = name;
          bytes = data;
        },
        onType: (t) => docType = t,
      ),
    );
    if (confirmed != true || bytes == null || fileName == null) return;
    setState(() => _busy = true);
    try {
      final url = await CloudinaryService.uploadDocument(
        bytes: bytes!,
        fileName: fileName!,
      );
      await Db.addWorkerDocument(
        workerId: _worker.id,
        docType: docType,
        fileUrl: url,
      );
      if (mounted) showMessage(context, 'Document uploaded');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openDocument(WorkerDocument doc) async {
    final uri = Uri.tryParse(doc.fileUrl);
    if (uri == null) return;
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        showMessage(context, 'Could not open the document.', isError: true);
      }
    }
  }

  Future<void> _deleteDocument(WorkerDocument doc) async {
    final yes = await confirmDelete(
      context,
      title: 'Remove this document?',
      message: 'The ${doc.displayType} file will be removed from this worker.',
    );
    if (!yes) return;
    setState(() => _busy = true);
    try {
      await Db.deleteWorkerDocument(doc.id);
      if (mounted) showMessage(context, 'Document removed');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Change the worker's profile photo (optional). The photo is picked,
  /// uploaded to Cloudinary, and the URL is saved on the worker row.
  Future<void> _changePhoto() async {
    if (!CloudinaryConfig.isConfigured) {
      showMessage(
        context,
        'Photo upload is not set up yet. Ask the manager to add the Cloudinary details.',
        isError: true,
      );
      return;
    }
    // Camera / Gallery chooser + square crop. Cancel at any step keeps
    // the current photo; the photo stays optional.
    final picked = await pickWorkerPhoto(context);
    if (picked == null) return;
    final (fileName, bytes) = picked;
    setState(() => _busy = true);
    try {
      final url = await CloudinaryService.uploadDocument(
        bytes: bytes,
        fileName: fileName,
      );
      await Db.updateWorkerPhoto(_worker, url);
      if (mounted) showMessage(context, 'Photo updated');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removePhoto() async {
    final yes = await confirmDelete(
      context,
      title: 'Remove photo?',
      message: 'The profile photo will be removed from this worker.',
    );
    if (!yes) return;
    setState(() => _busy = true);
    try {
      await Db.updateWorkerPhoto(_worker, null);
      if (mounted) showMessage(context, 'Photo removed');
      await _load();
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = _worker;
    final b = _balance;
    final s = _stats;
    return Scaffold(
      appBar: AppBar(
        title: Text(w.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Edit worker',
            onPressed: _busy ? null : _edit,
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
                                    workerAvatar(w, radius: 26),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        w.name,
                                        style: const TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                    if (!w.isActive)
                                      const Chip(
                                        label: Text('Inactive'),
                                        backgroundColor:
                                            Color(0xFFFFEBEE),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    TextButton.icon(
                                      icon: const Icon(Icons.photo_camera,
                                          size: 18),
                                      label: Text(w.photoUrl == null
                                          ? 'Add photo'
                                          : 'Change photo'),
                                      onPressed:
                                          _busy ? null : _changePhoto,
                                    ),
                                    if (w.photoUrl != null)
                                      TextButton.icon(
                                        icon: const Icon(Icons.delete,
                                            size: 18, color: Colors.red),
                                        label: const Text('Remove photo',
                                            style:
                                                TextStyle(color: Colors.red)),
                                        onPressed:
                                            _busy ? null : _removePhoto,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                _line('Mobile', w.mobile ?? '—'),
                                _line('Email', w.email ?? '—'),
                                _line(
                                    'Joining date',
                                    w.joiningDate == null
                                        ? '—'
                                        : fmtDate(w.joiningDate!)),
                                if (w.isMonthly) ...[
                                  _line('Monthly salary',
                                      inr(w.monthlySalary ?? 0)),
                                  _line('Shift hours',
                                      '${w.shiftHours} hours'),
                                ] else ...[
                                  _line('Daily rate', inr(w.dailyRate)),
                                  _line('Shift hours',
                                      '${w.shiftHours} hours'),
                                  _line('Hourly rate',
                                      '₹${w.hourlyRate.toStringAsFixed(0)}/hour'),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Card(
                          color: Colors.teal.shade100,
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Remaining to pay',
                                    style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),
                                if (b?.worker.isMonthly == true) ...[
                                  _line('Full days', '${b?.fullDays ?? 0}'),
                                  _line('Half days', '${b?.halfDays ?? 0}'),
                                ] else
                                  _line('Total hours',
                                      '${(b?.totalHours ?? 0).toStringAsFixed(1)} hours'),
                                _line('Overtime',
                                    '${(b?.overtimeHours ?? 0).toStringAsFixed(1)} hours'),
                                _line('Gross pay', inr(b?.grossPay ?? 0)),
                                _line('Advances', inr(b?.advances ?? 0)),
                                const Divider(),
                                _line('Balance', inr(b?.balance ?? 0),
                                    bold: true),
                                if (b?.lastClearDate != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      'Balance after clear on ${fmtDate(b!.lastClearDate!)}.',
                                      style: const TextStyle(
                                          color: Colors.grey, fontSize: 12),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (s != null) ...[
                          const SizedBox(height: 12),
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
                                      '${s.presentDays} days'),
                                  _line('Absent days',
                                      '${s.absentDays} days'),
                                  if (s.worker.isMonthly) ...[
                                    _line('Full days', '${s.fullDays}'),
                                    _line('Half days', '${s.halfDays}'),
                                  ],
                                  _line('Overtime',
                                      '${s.overtimeHours.toStringAsFixed(1)} hours'),
                                  _line('Gross pay', inr(s.grossPay)),
                                  _line('Advances', inr(s.advances)),
                                ],
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text('Documents',
                                        style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold)),
                                    FilledButton.icon(
                                      onPressed:
                                          _busy ? null : _uploadDocument,
                                      icon: const Icon(Icons.upload_file,
                                          size: 18),
                                      label: const Text('Upload'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'Optional — for example an Aadhaar card, so a worker cannot disappear with an advance. Files are stored on Cloudinary.',
                                  style: TextStyle(
                                      color: Colors.grey, fontSize: 12),
                                ),
                                const SizedBox(height: 8),
                                if (_docsError)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 8),
                                    child: Row(
                                      children: [
                                        const Expanded(
                                          child: Text(
                                            'Could not load documents. The worker details above are unaffected.',
                                            style: TextStyle(
                                                color: Colors.orange),
                                          ),
                                        ),
                                        TextButton(
                                          onPressed:
                                              _busy ? null : _load,
                                          child: const Text('Retry'),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (_docs.isEmpty && !_docsError)
                                  const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 8),
                                    child: Text(
                                        'No documents uploaded yet.',
                                        style:
                                            TextStyle(color: Colors.grey)),
                                  ),
                                ..._docs.map((d) => ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: const Icon(
                                          Icons.description_outlined),
                                      title: Text(d.displayType),
                                      subtitle: Text(
                                        fmtDateTime(d.uploadedAt),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            icon: const Icon(
                                                Icons.open_in_new),
                                            tooltip: 'Open',
                                            onPressed: () =>
                                                _openDocument(d),
                                          ),
                                          IconButton(
                                            icon: const Icon(Icons.delete,
                                                color: Colors.red),
                                            tooltip: 'Remove',
                                            onPressed: _busy
                                                ? null
                                                : () =>
                                                    _deleteDocument(d),
                                          ),
                                        ],
                                      ),
                                    )),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.history),
                            label: const Text('View full history'),
                            onPressed: _openHistory,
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

/// Upload dialog: pick the document type, choose a file (photo or PDF),
/// then upload. The picked file and type are reported through the
/// callbacks; the dialog returns true on confirm, null on cancel.
class _PickDocumentDialog extends StatefulWidget {
  final void Function(String name, Uint8List bytes) onPick;
  final void Function(String type) onType;
  const _PickDocumentDialog({required this.onPick, required this.onType});

  @override
  State<_PickDocumentDialog> createState() => _PickDocumentDialogState();
}

class _PickDocumentDialogState extends State<_PickDocumentDialog> {
  String _type = 'aadhaar';
  String? _fileName;

  Future<void> _chooseFile() async {
    final picked = await pickFileBytes(
      extensions: const ['jpg', 'jpeg', 'png', 'pdf'],
    );
    if (picked == null) return;
    final (name, bytes) = picked;
    widget.onPick(name, bytes);
    setState(() => _fileName = name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Upload document'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _type,
            decoration: const InputDecoration(
              labelText: 'Document type',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'aadhaar', child: Text('Aadhaar Card')),
              DropdownMenuItem(value: 'pan', child: Text('PAN Card')),
              DropdownMenuItem(value: 'other', child: Text('Other')),
            ],
            onChanged: (v) {
              if (v != null) {
                setState(() => _type = v);
                widget.onType(v);
              }
            },
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.attach_file),
              label: Text(_fileName ?? 'Choose file (photo or PDF)'),
              onPressed: _chooseFile,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed:
              _fileName == null ? null : () => Navigator.pop(context, true),
          child: const Text('Upload'),
        ),
      ],
    );
  }
}
