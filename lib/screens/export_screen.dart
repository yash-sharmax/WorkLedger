// Download Report (manager only): pick months, workers and columns,
// preview the first month, then download one .xlsx file with one sheet
// per month. Total is the month's gross pay; To Pay is the overall
// uncleared balance (same figure as the "Remaining" shown on the Report
// tab); This month's balance is (total − advances − payments made).
// Report download is platform-conditional (see report_file_saver.dart):
// web downloads via dart:html Blob + AnchorElement, mobile saves the file
// and opens the share sheet.
import 'report_file_saver.dart';

import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';

class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key});
  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

/// One worker's figures for one month, ready for the sheet and preview.
class _ExportRow {
  final Worker worker;
  final Map<int, double> dayHours;
  // Monthly workers: day marks ('F' / 'H') per day, shown in the day
  // cells instead of hours. Daily workers have an empty map.
  final Map<int, String> dayMarks;
  // Overtime hours for the month: manual OT for monthly workers,
  // hours above shift hours for daily workers.
  final double otHours;
  final double gross;
  final double advances;
  final double paid;
  final DateTime? clearDate;
  final double toPay;
  /// This month's balance (total − advances − payments made).
  double get monthBalance => gross - advances - paid;
  _ExportRow({
    required this.worker,
    required this.dayHours,
    this.dayMarks = const {},
    this.otHours = 0,
    required this.gross,
    required this.advances,
    required this.paid,
    required this.clearDate,
    required this.toPay,
  });
}

/// One cell of the sheet/preview: display text plus the raw number when
/// the cell is numeric (numbers stay real numbers in the .xlsx so the
/// manager can total them; totals sum the numeric values).
class _Cell {
  final String text;
  final double? numeric;
  const _Cell(this.text, [this.numeric]);
}

class _ExportScreenState extends State<ExportScreen> {
  static const _fullMonths = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
  ];
  static const _shortMonths = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];

  List<DateTime> _months = [];
  List<Worker> _workers = [];
  final Set<String> _selectedMonths = {};
  final Set<String> _selectedWorkers = {};
  // Last clear date per worker (overall, not month-scoped), loaded once.
  final Map<String, DateTime?> _clearDates = {};

  bool _colDailyHours = true;
  bool _colOtHours = true;
  bool _colTotal = true;
  bool _colAdvances = true;
  bool _colPayments = true;
  bool _colClearDate = true;
  bool _colToPay = true;
  bool _colMonthBalance = true;
  bool _includeTotal = true;

  bool _loading = true;
  String? _error;
  bool _previewLoading = false;
  // Guards the preview against out-of-order loads when the manager
  // toggles selections quickly: only the newest load may apply.
  int _previewSeq = 0;
  DateTime? _previewMonth;
  List<_ExportRow> _previewRows = [];
  bool _downloading = false;

  static String _monthKey(DateTime m) => '${m.year}-${m.month}';
  static String _monthLabel(DateTime m) =>
      '${_fullMonths[m.month - 1]} ${m.year}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final months = await Db.getMonthsWithData();
      final workers = await Db.getWorkers(activeOnly: true);
      // Overall last clear date per worker, loaded once for the session.
      final clearDates = <String, DateTime?>{};
      for (final w in workers) {
        final pays = await Db.getPaymentsForWorker(w.id);
        DateTime? last;
        for (final p in pays) {
          if (last == null || p.clearedThroughDate.isAfter(last)) {
            last = p.clearedThroughDate;
          }
        }
        clearDates[w.id] = last;
      }
      if (mounted) {
        setState(() {
          _months = months;
          _workers = workers;
          _clearDates.addAll(clearDates);
          _selectedMonths.addAll(months.map(_monthKey));
          _selectedWorkers.addAll(workers.map((w) => w.id));
          _loading = false;
        });
        await _loadPreview();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Could not load the report options. Please check your connection and try again.';
        });
      }
    }
  }

  List<DateTime> get _chosenMonths {
    final list = _months
        .where((m) => _selectedMonths.contains(_monthKey(m)))
        .toList()
      ..sort();
    return list;
  }

  List<Worker> get _chosenWorkers =>
      _workers.where((w) => _selectedWorkers.contains(w.id)).toList();

  /// Figures for one month and the given workers, from the existing
  /// month queries (daily hours + money from getMonthlyGrid, payments
  /// made in the month from getWorkerPayments).
  Future<List<_ExportRow>> _loadMonthData(
      DateTime month, List<Worker> workers) async {
    final grid = await Db.getMonthlyGrid(month.year, month.month);
    final byId = {for (final g in grid) g.worker.id: g};
    final rows = <_ExportRow>[];
    for (final w in workers) {
      final g = byId[w.id];
      final pays =
          await Db.getWorkerPayments(w.id, month.year, month.month);
      final paid = pays.fold<double>(0, (s, p) => s + p.amount);
      rows.add(_ExportRow(
        worker: w,
        dayHours: g?.dayHours ?? {},
        dayMarks: g?.dayMarks ?? {},
        otHours: g?.overtimeHours ?? 0,
        gross: g?.grossPay ?? 0,
        advances: g?.advances ?? 0,
        paid: paid,
        clearDate: _clearDates[w.id],
        // Overall uncleared balance — the same "Remaining" figure.
        toPay: g?.balance ?? 0,
      ));
    }
    return rows;
  }

  Future<void> _loadPreview() async {
    final months = _chosenMonths;
    final workers = _chosenWorkers;
    if (months.isEmpty || workers.isEmpty) {
      setState(() {
        _previewMonth = null;
        _previewRows = [];
      });
      return;
    }
    setState(() => _previewLoading = true);
    final seq = ++_previewSeq;
    try {
      final rows = await _loadMonthData(months.first, workers);
      if (mounted && seq == _previewSeq) {
        setState(() {
          _previewMonth = months.first;
          _previewRows = rows;
          _previewLoading = false;
        });
      }
    } catch (_) {
      if (mounted && seq == _previewSeq) {
        setState(() => _previewLoading = false);
        showMessage(
            context,
            'Could not load the preview. Please check your connection and try again.',
            isError: true);
      }
    }
  }

  List<String> _headers(int daysInMonth) {
    final h = <String>['Worker'];
    if (_colDailyHours) {
      h.addAll(List.generate(daysInMonth, (i) => '${i + 1}'));
    }
    if (_colOtHours) h.add('OT (hours)');
    if (_colTotal) h.add('Total (₹)');
    if (_colAdvances) h.add('Advances (₹)');
    if (_colPayments) h.add('Payments Made (₹)');
    if (_colClearDate) h.add('Clear Date');
    if (_colToPay) h.add('To Pay (₹)');
    if (_colMonthBalance) h.add("This month's balance (₹)");
    return h;
  }

  List<_Cell> _rowCells(_ExportRow r, int daysInMonth) {
    final cells = <_Cell>[_Cell(r.worker.name)];
    if (_colDailyHours) {
      for (var d = 1; d <= daysInMonth; d++) {
        // Monthly workers show the day mark (F/H); daily workers
        // show hours. Marks are text, so the TOTAL row never sums them.
        final mark = r.dayMarks[d];
        if (mark != null) {
          cells.add(_Cell(mark));
          continue;
        }
        final h = r.dayHours[d];
        cells.add(_Cell(
            h == null ? '' : h.toStringAsFixed(1), h));
      }
    }
    if (_colOtHours) {
      cells.add(_Cell(r.otHours.toStringAsFixed(1), r.otHours));
    }
    if (_colTotal) cells.add(_Cell(inr(r.gross), r.gross));
    if (_colAdvances) cells.add(_Cell(inr(r.advances), r.advances));
    if (_colPayments) cells.add(_Cell(inr(r.paid), r.paid));
    if (_colClearDate) {
      cells.add(_Cell(
          r.clearDate == null ? '' : fmtDate(r.clearDate!)));
    }
    if (_colToPay) cells.add(_Cell(inr(r.toPay), r.toPay));
    if (_colMonthBalance) {
      cells.add(_Cell(inr(r.monthBalance), r.monthBalance));
    }
    return cells;
  }

  /// TOTAL row: sums of every numeric column; text cells stay blank.
  List<_Cell> _totalCells(List<_ExportRow> rows, int daysInMonth) {
    final totals = List<double>.filled(
        _headers(daysInMonth).length, 0);
    var first = true;
    for (final r in rows) {
      final cells = _rowCells(r, daysInMonth);
      for (var i = 0; i < cells.length; i++) {
        totals[i] += cells[i].numeric ?? 0;
      }
      first = false;
    }
    if (first) return [];
    final out = <_Cell>[const _Cell('TOTAL')];
    final headers = _headers(daysInMonth);
    for (var i = 1; i < headers.length; i++) {
      final isDayColumn = _colDailyHours && i <= daysInMonth;
      final isClearColumn = _colClearDate && headers[i] == 'Clear Date';
      final isOtColumn = _colOtHours && headers[i] == 'OT (hours)';
      if (isClearColumn) {
        out.add(const _Cell(''));
      } else if (isDayColumn || isOtColumn) {
        out.add(_Cell(totals[i].toStringAsFixed(1), totals[i]));
      } else {
        out.add(_Cell(inr(totals[i]), totals[i]));
      }
    }
    return out;
  }

  List<CellValue?> _toExcelCells(List<_Cell> cells) => cells
      .map((c) => c.numeric != null
          ? DoubleCellValue(c.numeric!)
          : TextCellValue(c.text))
      .toList();

  String _fileName(List<DateTime> months) {
    String m(DateTime d) => '${_shortMonths[d.month - 1]}-${d.year}';
    if (months.length == 1) {
      return 'StaffManager-Report-${m(months.first)}.xlsx';
    }
    return 'StaffManager-Report-${m(months.first)}-to-${m(months.last)}.xlsx';
  }

  Future<void> _download() async {
    if (_selectedMonths.isEmpty) {
      showMessage(context, 'Select at least one month.', isError: true);
      return;
    }
    if (_selectedWorkers.isEmpty) {
      showMessage(context, 'Select at least one worker.', isError: true);
      return;
    }
    setState(() => _downloading = true);
    try {
      final months = _chosenMonths;
      final workers = _chosenWorkers;
      final excel = Excel.createExcel();
      for (final month in months) {
        final rows = await _loadMonthData(month, workers);
        final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
        final sheetName = '${_shortMonths[month.month - 1]} ${month.year}';
        excel.appendRow(sheetName,
            _headers(daysInMonth).map((h) => TextCellValue(h)).toList());
        for (final r in rows) {
          excel.appendRow(
              sheetName, _toExcelCells(_rowCells(r, daysInMonth)));
        }
        if (_includeTotal && rows.isNotEmpty) {
          excel.appendRow(sheetName,
              _toExcelCells(_totalCells(rows, daysInMonth)));
        }
      }
      excel.delete('Sheet1');
      // Use encode(), NOT save(): on web, save() triggers a browser
      // download of 'FlutterExcel.xlsx' itself AND returns the bytes,
      // so our own download below would produce a second, duplicate
      // file. encode() returns the same bytes with no side effect.
      final bytes = excel.encode();
      if (bytes == null) {
        throw StateError('Could not create the file.');
      }
      await saveReportFile(bytes, _fileName(months));
      if (mounted) showMessage(context, 'Report downloaded');
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Download Report')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorView(message: _error!, onRetry: _load)
              : _months.isEmpty || _workers.isEmpty
                  ? const Center(
                      child: Text('No records yet. Add a worker and mark '
                          'some attendance first.'),
                    )
                  : Centered(
                      child: ListView(
                        padding: const EdgeInsets.all(16),
                        children: [
                          _sectionCard(
                            title: 'Months',
                            onSelectAll: () => setState(() =>
                                _selectedMonths.addAll(
                                    _months.map(_monthKey))),
                            onClearAll: () => setState(() {
                              _selectedMonths.clear();
                              _loadPreview();
                            }),
                            children: _months
                                .map((m) => CheckboxListTile(
                                      title: Text(_monthLabel(m)),
                                      value: _selectedMonths
                                          .contains(_monthKey(m)),
                                      onChanged: (v) {
                                        setState(() {
                                          if (v == true) {
                                            _selectedMonths.add(_monthKey(m));
                                          } else {
                                            _selectedMonths
                                                .remove(_monthKey(m));
                                          }
                                        });
                                        _loadPreview();
                                      },
                                    ))
                                .toList(),
                          ),
                          const SizedBox(height: 12),
                          _sectionCard(
                            title: 'Workers',
                            onSelectAll: () => setState(() =>
                                _selectedWorkers.addAll(
                                    _workers.map((w) => w.id))),
                            onClearAll: () => setState(() {
                              _selectedWorkers.clear();
                              _loadPreview();
                            }),
                            children: _workers
                                .map((w) => CheckboxListTile(
                                      title: Text(w.name),
                                      subtitle: Text(w.rateSummary),
                                      value:
                                          _selectedWorkers.contains(w.id),
                                      onChanged: (v) {
                                        setState(() {
                                          if (v == true) {
                                            _selectedWorkers.add(w.id);
                                          } else {
                                            _selectedWorkers.remove(w.id);
                                          }
                                        });
                                        _loadPreview();
                                      },
                                    ))
                                .toList(),
                          ),
                          const SizedBox(height: 12),
                          _sectionCard(
                            title: 'Columns',
                            onSelectAll: () => setState(() {
                              _colDailyHours = true;
                              _colOtHours = true;
                              _colTotal = true;
                              _colAdvances = true;
                              _colPayments = true;
                              _colClearDate = true;
                              _colToPay = true;
                              _colMonthBalance = true;
                            }),
                            onClearAll: () => setState(() {
                              _colDailyHours = false;
                              _colOtHours = false;
                              _colTotal = false;
                              _colAdvances = false;
                              _colPayments = false;
                              _colClearDate = false;
                              _colToPay = false;
                              _colMonthBalance = false;
                            }),
                            children: [
                              _colCheck('Daily hours (day 1–31)',
                                  _colDailyHours,
                                  (v) => setState(
                                      () => _colDailyHours = v)),
                              _colCheck('OT hours', _colOtHours,
                                  (v) => setState(() => _colOtHours = v)),
                              _colCheck('Total', _colTotal,
                                  (v) => setState(() => _colTotal = v)),
                              _colCheck('Advances', _colAdvances,
                                  (v) => setState(() => _colAdvances = v)),
                              _colCheck('Payments made', _colPayments,
                                  (v) => setState(() => _colPayments = v)),
                              _colCheck('Clear date', _colClearDate,
                                  (v) => setState(() => _colClearDate = v)),
                              _colCheck('To Pay', _colToPay,
                                  (v) => setState(() => _colToPay = v)),
                              _colCheck("This month's balance",
                                  _colMonthBalance,
                                  (v) => setState(
                                      () => _colMonthBalance = v)),
                              SwitchListTile(
                                title: const Text('Include TOTAL row'),
                                value: _includeTotal,
                                onChanged: (v) => setState(
                                    () => _includeTotal = v),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _previewMonth == null
                                        ? 'Preview'
                                        : 'Preview — ${_monthLabel(_previewMonth!)}',
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold),
                                  ),
                                  const SizedBox(height: 8),
                                  if (_previewLoading)
                                    const Center(
                                        child: CircularProgressIndicator())
                                  else if (_previewRows.isEmpty)
                                    const Text(
                                        'Select a month and a worker to see a preview.')
                                  else
                                    SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: DataTable(
                                        columnSpacing: 12,
                                        columns: _headers(DateTime(
                                                _previewMonth!.year,
                                                _previewMonth!.month + 1,
                                                0)
                                            .day)
                                            .map((h) => DataColumn(
                                                label: Text(h),
                                                numeric: h != 'Worker' &&
                                                    h != 'Clear Date'))
                                            .toList(),
                                        rows: _previewRows
                                            .take(10)
                                            .map((r) => DataRow(
                                                cells: _rowCells(
                                                        r,
                                                        DateTime(
                                                                _previewMonth!
                                                                    .year,
                                                                _previewMonth!
                                                                        .month +
                                                                    1,
                                                                0)
                                                            .day)
                                                    .map((c) => DataCell(
                                                        Text(c.text)))
                                                    .toList()))
                                            .toList(),
                                      ),
                                    ),
                                  if (_previewRows.length > 10)
                                    const Padding(
                                      padding: EdgeInsets.only(top: 8),
                                      child: Text(
                                        'Showing the first 10 workers — the file will have them all.',
                                        style: TextStyle(
                                            color: Colors.grey, fontSize: 12),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _downloading ? null : _download,
                              icon: _downloading
                                  ? const SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2))
                                  : const Icon(Icons.download),
                              label: Text(_downloading
                                  ? 'Preparing file…'
                                  : 'Download Excel'),
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'One file, one sheet per month. To Pay is the overall balance still to be paid after the last clear; This month\'s balance is (total − advances − payments made).',
                            style:
                                TextStyle(color: Colors.grey, fontSize: 12),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
    );
  }

  Widget _colCheck(
      String label, bool value, ValueChanged<bool> onChanged) {
    return CheckboxListTile(
      title: Text(label),
      value: value,
      onChanged: (v) => onChanged(v == true),
    );
  }

  Widget _sectionCard({
    required String title,
    required VoidCallback onSelectAll,
    required VoidCallback onClearAll,
    required List<Widget> children,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                  Row(
                    children: [
                      TextButton(
                          onPressed: onSelectAll,
                          child: const Text('Select all')),
                      TextButton(
                          onPressed: onClearAll,
                          child: const Text('Clear all')),
                    ],
                  ),
                ],
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}
