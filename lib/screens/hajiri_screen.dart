// Daily hajiri: pick a date, enter hours per worker (0.5-hour steps).
// Overtime = hours above the worker's shift hours, same hourly rate.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';

class HajiriScreen extends StatefulWidget {
  const HajiriScreen({super.key});
  @override
  State<HajiriScreen> createState() => _HajiriScreenState();
}

class _HajiriScreenState extends State<HajiriScreen> {
  DateTime _date = DateTime.now();
  List<Worker> _workers = [];
  Map<String, AttendanceRow> _saved = {};
  Map<String, double> _hours = {};
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final workers = await Db.getWorkers(activeOnly: true);
      final saved = await Db.getAttendanceForDate(_date);
      final hours = <String, double>{};
      for (final w in workers) {
        hours[w.id] = saved[w.id]?.hours ?? 0;
      }
      if (mounted) {
        setState(() {
          _workers = workers;
          _saved = saved;
          _hours = hours;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (d != null) {
      setState(() => _date = d);
      await _load();
    }
  }

  void _bump(String workerId, double delta) {
    setState(() {
      final v = (_hours[workerId] ?? 0) + delta;
      _hours[workerId] = v < 0 ? 0 : (v > 24 ? 24 : v);
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      for (final w in _workers) {
        final h = _hours[w.id] ?? 0;
        final old = _saved[w.id]?.hours ?? 0;
        if (h != old) {
          await Db.saveAttendance(w.id, _date, h);
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Hajiri save ho gayi')));
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Save nahi hui: $e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isToday = dateKey(_date) == dateKey(DateTime.now());
    return Scaffold(
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () async {
                    setState(() =>
                        _date = _date.subtract(const Duration(days: 1)));
                    await _load();
                  },
                ),
                Expanded(
                  child: InkWell(
                    onTap: _pickDate,
                    child: Column(
                      children: [
                        Text(fmtDate(_date),
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold)),
                        Text(isToday ? 'Aaj' : 'Date badalne ke liye tap karo',
                            style: const TextStyle(color: Colors.grey)),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () async {
                    setState(
                        () => _date = _date.add(const Duration(days: 1)));
                    await _load();
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _workers.isEmpty
                    ? const Center(
                        child: Text(
                            'Pehle Workers tab me worker add karo.',
                            textAlign: TextAlign.center))
                    : ListView.builder(
                        itemCount: _workers.length,
                        itemBuilder: (ctx, i) {
                          final w = _workers[i];
                          final h = _hours[w.id] ?? 0;
                          final ot =
                              h > w.shiftHours ? h - w.shiftHours : 0;
                          final pay = w.payFor(h);
                          return Card(
                            margin: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 4),
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(w.name,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16)),
                                      Text(inr(pay),
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16)),
                                    ],
                                  ),
                                  Text(
                                      '${inr(w.dailyRate)} / ${w.shiftHours} ghante'
                                      '${ot > 0 ? '  •  OT ${ot.toStringAsFixed(1)} ghante' : ''}',
                                      style:
                                          const TextStyle(color: Colors.grey)),
                                  const SizedBox(height: 8),
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      IconButton(
                                        icon: const Icon(Icons.remove_circle,
                                            size: 32),
                                        onPressed: () => _bump(w.id, -0.5),
                                      ),
                                      SizedBox(
                                        width: 90,
                                        child: Text(
                                          '${h.toStringAsFixed(1)} ghante',
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                              fontSize: 18,
                                              fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.add_circle,
                                            size: 32),
                                        onPressed: () => _bump(w.id, 0.5),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _saving ? null : _save,
        icon: const Icon(Icons.save),
        label: _saving ? const Text('Save ho raha...') : const Text('Save Karo'),
      ),
    );
  }
}
