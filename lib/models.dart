// Data models matching the Supabase tables (all RLS-protected, owner-only).

class Worker {
  final String id;
  final String ownerId;
  final String name;
  final double dailyRate;
  final int shiftHours;
  final bool isActive;

  Worker({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.dailyRate,
    required this.shiftHours,
    required this.isActive,
  });

  factory Worker.fromMap(Map<String, dynamic> m) => Worker(
        id: m['id'] as String,
        ownerId: m['owner_id'] as String,
        name: m['name'] as String,
        dailyRate: (m['daily_rate'] as num).toDouble(),
        shiftHours: (m['shift_hours'] as num?)?.toInt() ?? 8,
        isActive: (m['is_active'] as bool?) ?? true,
      );

  /// Hourly rate = daily rate / shift hours.
  double get hourlyRate => shiftHours > 0 ? dailyRate / shiftHours : 0;

  /// Pay for [hours] worked: pro-rata, overtime at the same hourly rate.
  double payFor(double hours) => hours * hourlyRate;
}

class AttendanceRow {
  final String id;
  final String workerId;
  final DateTime workDate;
  final double hours;
  final String? note;

  AttendanceRow({
    required this.id,
    required this.workerId,
    required this.workDate,
    required this.hours,
    this.note,
  });

  factory AttendanceRow.fromMap(Map<String, dynamic> m) => AttendanceRow(
        id: m['id'] as String,
        workerId: m['worker_id'] as String,
        workDate: DateTime.parse(m['work_date'] as String),
        hours: (m['hours'] as num).toDouble(),
        note: m['note'] as String?,
      );
}

class Advance {
  final String id;
  final String workerId;
  final double amount;
  final DateTime advanceDate;
  final String? note;

  Advance({
    required this.id,
    required this.workerId,
    required this.amount,
    required this.advanceDate,
    this.note,
  });

  factory Advance.fromMap(Map<String, dynamic> m) => Advance(
        id: m['id'] as String,
        workerId: m['worker_id'] as String,
        amount: (m['amount'] as num).toDouble(),
        advanceDate: DateTime.parse(m['advance_date'] as String),
        note: m['note'] as String?,
      );
}

class Payment {
  final String id;
  final String workerId;
  final double amount;
  final DateTime paidAt;
  final DateTime clearedThroughDate;
  final String? note;

  Payment({
    required this.id,
    required this.workerId,
    required this.amount,
    required this.paidAt,
    required this.clearedThroughDate,
    this.note,
  });

  factory Payment.fromMap(Map<String, dynamic> m) => Payment(
        id: m['id'] as String,
        workerId: m['worker_id'] as String,
        amount: (m['amount'] as num).toDouble(),
        paidAt: DateTime.parse(m['paid_at'] as String),
        clearedThroughDate:
            DateTime.parse(m['cleared_through_date'] as String),
        note: m['note'] as String?,
      );
}

class AppSettings {
  final int defaultShiftHours;
  final int monthStartDay;

  const AppSettings({this.defaultShiftHours = 8, this.monthStartDay = 1});

  factory AppSettings.fromMap(Map<String, dynamic> m) => AppSettings(
        defaultShiftHours: (m['default_shift_hours'] as num?)?.toInt() ?? 8,
        monthStartDay: (m['month_start_day'] as num?)?.toInt() ?? 1,
      );
}

/// Balance summary for one worker, computed with the CLEAR & RESET rule:
/// only attendance/advances AFTER the last cleared_through_date count.
/// Anything on or before the last clear date is already settled and is
/// NEVER added again.
class WorkerBalance {
  final Worker worker;
  final double totalHours;
  final double overtimeHours;
  final double grossPay;
  final double advances;
  final double balance;
  final DateTime? lastClearDate;

  WorkerBalance({
    required this.worker,
    required this.totalHours,
    required this.overtimeHours,
    required this.grossPay,
    required this.advances,
    required this.balance,
    required this.lastClearDate,
  });
}

String inr(double v) => '\u20B9${v.toStringAsFixed(0)}';

String fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String fmtDateTime(DateTime d) =>
    '${fmtDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
