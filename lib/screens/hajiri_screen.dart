// Daily hajiri: pick a date, enter hours per worker (0.5-hour steps).
// Overtime = hours above the worker's shift hours, same hourly rate.
// Monthly workers are marked Full day / Half day / Absent instead,
// with optional OT hours added manually for the day.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';

class HajiriScreen extends StatefulWidget {
  // Bumped by HomeShell whenever this tab is selected; the screen reloads
  // its data when the token changes (see didUpdateWidget).
  final int refreshToken;
  const HajiriScreen({super.key, this.refreshToken = 0});
  @override
  State<HajiriScreen> createState() => _HajiriScreenState();
}

class _HajiriScreenState extends State<HajiriScreen> {
  DateTime _date = DateTime.now();
  List<Worker> _workers = [];
  Map<String, AttendanceRow> _saved = {};
  Map<String, double> _hours = {};
  // Monthly workers: day marking per worker ('full' / 'half' /
  // 'absent') + manually entered OT hours for the day.
  Map<String, String> _marks = {};
  Map<String, double> _otHours = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(HajiriScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshToken != oldWidget.refreshToken) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final workers = await Db.getWorkers(activeOnly: true);
      final saved = await Db.getAttendanceForDate(_date);
      final hours = <String, double>{};
      final marks = <String, String>{};
      final otHours = <String, double>{};
      for (final w in workers) {
        hours[w.id] = saved[w.id]?.hours ?? 0;
        if (w.isMonthly) {
          final row = saved[w.id];
          // A row without a day_type is a legacy daily row (from
          // before the worker became monthly): show it as Full when
          // it has hours, so the manager sees something sane. Pay
          // still ignores such rows — only explicit marks count.
          marks[w.id] = row?.dayType ??
              ((row?.hours ?? 0) > 0 ? 'full' : 'absent');
          otHours[w.id] = row?.otHours ?? 0;
        }
      }
      if (mounted) {
        setState(() {
          _workers = workers;
          _saved = saved;
          _hours = hours;
          _marks = marks;
          _otHours = otHours;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not load attendance. Please check your connection and try again.');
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

  void _bumpOt(String workerId, double delta) {
    setState(() {
      final v = (_otHours[workerId] ?? 0) + delta;
      _otHours[workerId] = v < 0 ? 0 : (v > 24 ? 24 : v);
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      for (final w in _workers) {
        if (w.isMonthly) {
          final mark = _marks[w.id] ?? 'absent';
          final ot = _otHours[w.id] ?? 0;
          final oldRow = _saved[w.id];
          final oldMark = oldRow?.dayType ??
              ((oldRow?.hours ?? 0) > 0 ? 'full' : 'absent');
          final oldOt = oldRow?.otHours ?? 0;
          if (mark != oldMark || ot != oldOt) {
            await Db.saveAttendance(
              w.id,
              _date,
              0,
              dayType: mark,
              otHours: ot,
              shiftHours: w.shiftHours,
            );
          }
          continue;
        }
        final h = _hours[w.id] ?? 0;
        final old = _saved[w.id]?.hours ?? 0;
        if (h != old) {
          await Db.saveAttendance(w.id, _date, h);
        }
      }
      if (mounted) {
        showMessage(context, 'Attendance saved');
      }
      await _load();
    } catch (e) {
      if (mounted) {
        showMessage(context, friendlyError(e), isError: true);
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
                        Text(isToday ? 'Today' : 'Tap to change date',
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
                : _error != null
                    ? ErrorView(message: _error!, onRetry: _load)
                    : _workers.isEmpty
                        ? const Center(
                            child: Text(
                                'Add a worker in the Workers tab first.',
                                textAlign: TextAlign.center))
                        : Centered(
                            child: ListView.builder(
                        itemCount: _workers.length,
                        itemBuilder: (ctx, i) {
                          final w = _workers[i];
                          final days = daysInMonth(_date.year, _date.month);
                          final h = _hours[w.id] ?? 0;
                          final ot =
                              h > w.shiftHours ? h - w.shiftHours : 0;
                          final mark = _marks[w.id] ?? 'absent';
                          final otH = _otHours[w.id] ?? 0;
                          final pay = w.isMonthly
                              ? (mark == 'absent'
                                  ? otH * w.monthlyOtRate(days)
                                  : w.monthlyDayAmount(days,
                                          half: mark == 'half') +
                                      otH * w.monthlyOtRate(days))
                              : w.payFor(h);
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
                                      w.isMonthly
                                          ? '${inr(w.monthlySalary ?? 0)} / month'
                                              '  •  ${w.shiftHours} hours / shift'
                                              '${otH > 0 ? '  •  OT ${otH.toStringAsFixed(1)} hours' : ''}'
                                          : '${inr(w.dailyRate)} / ${w.shiftHours} hours'
                                              '${ot > 0 ? '  •  OT ${ot.toStringAsFixed(1)} hours' : ''}',
                                      style: const TextStyle(
                                          color: Colors.grey)),
                                  const SizedBox(height: 8),
                                  if (w.isMonthly) ...[
                                    SegmentedButton<String>(
                                      segments: const [
                                        ButtonSegment(
                                            value: 'full',
                                            label: Text('Full day')),
                                        ButtonSegment(
                                            value: 'half',
                                            label: Text('Half day')),
                                        ButtonSegment(
                                            value: 'absent',
                                            label: Text('Absent')),
                                      ],
                                      selected: {mark},
                                      onSelectionChanged: (s) {
                                        setState(
                                            () => _marks[w.id] = s.first);
                                      },
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const Text('OT hours: '),
                                        IconButton(
                                          icon: const Icon(Icons.remove_circle,
                                              size: 28),
                                          onPressed: () => _bumpOt(w.id, -0.5),
                                        ),
                                        SizedBox(
                                          width: 56,
                                          child: Text(
                                            otH.toStringAsFixed(1),
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                                fontSize: 18,
                                                fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.add_circle,
                                              size: 28),
                                          onPressed: () => _bumpOt(w.id, 0.5),
                                        ),
                                      ],
                                    ),
                                  ] else
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        IconButton(
                                          icon: const Icon(Icons.remove_circle,
                                              size: 32),
                                          onPressed: () => _bump(w.id, -0.5),
                                        ),
                                        SizedBox(
                                          width: 90,
                                          child: Text(
                                            '${h.toStringAsFixed(1)} hours',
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
                      )),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _saving ? null : _save,
        icon: const Icon(Icons.save),
        label: _saving ? const Text('Saving...') : const Text('Save'),
      ),
    );
  }
}
