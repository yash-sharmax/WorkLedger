// Monthly report: per worker — total hours, overtime, total earned,
// advance, payments, to pay. Month picker included.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';
import 'export_screen.dart';

class ReportScreen extends StatefulWidget {
  // Bumped by HomeShell whenever this tab is selected; the screen reloads
  // its data when the token changes (see didUpdateWidget).
  final int refreshToken;
  const ReportScreen({super.key, this.refreshToken = 0});
  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  List<_Row> _rows = [];
  List<MonthlyGridRow> _grid = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ReportScreen oldWidget) {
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
      final grid = await Db.getMonthlyGrid(_month.year, _month.month);
      final start = DateTime(_month.year, _month.month, 1);
      final end = DateTime(_month.year, _month.month + 1, 1)
          .subtract(const Duration(days: 1));
      final rows = <_Row>[];
      final gridByWorker = {for (final g in grid) g.worker.id: g};
      for (final w in workers) {
        final att = await Db.getAttendanceForWorker(w.id);
        final adv = await Db.getAdvancesForWorker(w.id);
        final pay = await Db.getPaymentsForWorker(w.id);
        // Overall uncleared balance (after the last clear) — what is
        // still to be paid. Distinct from this month's balance below.
        final remaining = (await Db.getBalance(w)).balance;
        double hours = 0, ot = 0, gross = 0, advances = 0, paid = 0;
        var fullDays = 0, halfDays = 0;
        final g = gridByWorker[w.id];
        if (w.isMonthly && g != null) {
          // Monthly workers: hours, OT and gross come from the grid
          // row, which already applied the monthly formula for this
          // month (full/half day counts + manual OT hours).
          hours = g.totalHours;
          ot = g.overtimeHours;
          gross = g.grossPay;
          fullDays = g.fullDays;
          halfDays = g.halfDays;
        } else {
          for (final a in att) {
            if (a.workDate.isBefore(start) || a.workDate.isAfter(end)) {
              continue;
            }
            hours += a.hours;
            if (a.hours > w.shiftHours) ot += a.hours - w.shiftHours;
            gross += w.payFor(a.hours);
          }
        }
        for (final a in adv) {
          if (a.advanceDate.isBefore(start) ||
              a.advanceDate.isAfter(end)) {
            continue;
          }
          advances += a.amount;
        }
        for (final p in pay) {
          final d = p.paidAt;
          if (d.isBefore(start) || d.isAfter(end)) continue;
          paid += p.amount;
        }
        rows.add(_Row(w, hours, ot, gross, advances, paid, remaining,
            fullDays: fullDays, halfDays: halfDays));
      }
      if (mounted) {
        setState(() {
          _rows = rows;
          _grid = grid;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Could not load the report. Please check your connection and try again.';
        });
      }
    }
  }

  Future<void> _pickMonth() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _month,
      firstDate: DateTime(2024),
      lastDate: DateTime(now.year, now.month + 1, 0),
    );
    if (picked != null) {
      setState(() => _month = DateTime(picked.year, picked.month));
      await _load();
    }
  }

  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
  ];

  @override
  Widget build(BuildContext context) {
    final totalGross = _rows.fold<double>(0, (s, r) => s + r.gross);
    final totalAdv = _rows.fold<double>(0, (s, r) => s + r.advances);
    final totalPaid = _rows.fold<double>(0, (s, r) => s + r.paid);
    final totalHours = _rows.fold<double>(0, (s, r) => s + r.hours);
    final totalRemaining = _rows.fold<double>(0, (s, r) => s + r.remaining);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () async {
                  setState(() => _month =
                      DateTime(_month.year, _month.month - 1));
                  await _load();
                },
              ),
              Expanded(
                child: InkWell(
                  onTap: _pickMonth,
                  child: Text(
                    '${_months[_month.month - 1]} ${_month.year}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: () async {
                  setState(() => _month =
                      DateTime(_month.year, _month.month + 1));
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
                  : _rows.isEmpty
                      ? const Center(child: Text('No workers yet.'))
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: Centered(
                            child: ListView(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                        children: [
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                    builder: (_) => const ExportScreen()),
                              ),
                              icon: const Icon(Icons.download),
                              label: const Text('Download Report'),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Card(
                            color: Colors.teal.shade50,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                children: [
                                  _sum('Total hours',
                                      totalHours.toStringAsFixed(1)),
                                  _sum('Total pay (gross)', inr(totalGross)),
                                  _sum('Advances', inr(totalAdv)),
                                  _sum('Payments made', inr(totalPaid)),
                                  _sum('Total remaining', inr(totalRemaining)),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text('Daily Hours',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 4),
                          Card(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                columnSpacing: 12,
                                // Two-line Total cells need room when a
                                // worker has overtime.
                                dataRowMinHeight: 48,
                                dataRowMaxHeight: 64,
                                columns: [
                                  const DataColumn(label: Text('Worker')),
                                  ...List.generate(
                                    DateTime(_month.year, _month.month + 1, 0)
                                        .day,
                                    (i) => DataColumn(
                                        label: Text('${i + 1}'),
                                        numeric: true),
                                  ),
                                  const DataColumn(
                                      label: Text('Total'),
                                      numeric: true),
                                  const DataColumn(
                                      label: Text('OT'), numeric: true),
                                  const DataColumn(
                                      label: Text('Total (₹)'),
                                      numeric: true),
                                  const DataColumn(
                                      label: Text('Adv'), numeric: true),
                                  const DataColumn(
                                      label: Text('To Pay'), numeric: true),
                                ],
                                rows: _grid
                                    .map((g) => DataRow(cells: [
                                          DataCell(Text(g.worker.name)),
                                          ...List.generate(
                                            DateTime(_month.year,
                                                    _month.month + 1, 0)
                                                .day,
                                            (i) {
                                              // Monthly workers show
                                              // the day mark (F/H);
                                              // daily workers show hours.
                                              final mark =
                                                  g.dayMarks[i + 1];
                                              if (mark != null) {
                                                return DataCell(
                                                    Text(mark));
                                              }
                                              final h =
                                                  g.dayHours[i + 1];
                                              return DataCell(Text(h == null
                                                  ? ''
                                                  : h.toStringAsFixed(1)));
                                            },
                                          ),
                                          DataCell(Text(g.worker.isMonthly
                                              ? '${g.fullDays}F ${g.halfDays}H'
                                              : g.totalHours
                                                  .toStringAsFixed(1))),
                                          DataCell(Text(g.overtimeHours
                                              .toStringAsFixed(1))),
                                          DataCell(_totalCell(g)),
                                          DataCell(
                                              Text(inr(g.advances))),
                                          // To Pay = overall uncleared
                                          // balance (MonthlyGridRow.balance
                                          // comes from Db.getBalance — after
                                          // the last clear, not this month's
                                          // balance).
                                          DataCell(
                                              Text(inr(g.balance))),
                                        ]))
                                    .toList(),
                              ),
                            ),
                          ),
                          ..._rows.map((r) => Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(r.worker.name,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16)),
                                      const SizedBox(height: 4),
                                      if (r.worker.isMonthly) ...[
                                        _line('Full days', '${r.fullDays}'),
                                        _line('Half days', '${r.halfDays}'),
                                        _line('OT hours',
                                            '${r.overtime.toStringAsFixed(1)} hours'),
                                      ] else ...[
                                        _line('Total hours',
                                            r.hours.toStringAsFixed(1)),
                                        _line('Overtime',
                                            '${r.overtime.toStringAsFixed(1)} hours'),
                                      ],
                                      _line('Gross pay', inr(r.gross)),
                                      _line('Advances', inr(r.advances)),
                                      _line('Payments made', inr(r.paid)),
                                      const Divider(),
                                      _line("This month's balance",
                                          inr(r.gross - r.advances - r.paid),
                                          bold: true),
                                      _line('Remaining', inr(r.remaining),
                                          bold: true),
                                    ],
                                  ),
                                ),
                              )),
                          const Padding(
                            padding: EdgeInsets.all(8),
                            child: Text(
                              "Note: this month's balance = total − advances − payments. "
                              'To Pay is the overall balance still to be paid after the last clear.',
                              style: TextStyle(
                                  color: Colors.grey, fontSize: 12),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ],
                      ),
                    )),
        ),
      ],
    );
  }

  /// Total earned for the month. Overtime is paid at the same hourly
  /// rate, so it is already inside the total; when there is overtime
  /// the second line shows the split (base pay + OT pay), e.g.
  /// rate ₹400/8h with 2h overtime → "₹400 + ₹100" under ₹500.
  /// For monthly workers the OT pay comes from the monthly formula
  /// (grid row), not from an hourly rate.
  Widget _totalCell(MonthlyGridRow g) {
    final otPay = g.otPay;
    final basePay = g.grossPay - otPay;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(inr(g.grossPay)),
        if (g.overtimeHours > 0)
          Text('${inr(basePay)} + ${inr(otPay)}',
              style: const TextStyle(fontSize: 11, color: Colors.grey)),
      ],
    );
  }

  Widget _sum(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [Text(k), Text(v, style: const TextStyle(fontWeight: FontWeight.bold))],
        ),
      );

  Widget _line(String k, String v, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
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

class _Row {
  final Worker worker;
  final double hours;
  final double overtime;
  final double gross;
  final double advances;
  final double paid;
  final double remaining;
  final int fullDays;
  final int halfDays;
  _Row(this.worker, this.hours, this.overtime, this.gross, this.advances,
      this.paid, this.remaining,
      {this.fullDays = 0, this.halfDays = 0});
}
