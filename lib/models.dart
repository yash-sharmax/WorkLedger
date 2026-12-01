// Data models matching the Supabase tables (all RLS-protected, owner-only).

class Worker {
  final String id;
  final String ownerId;
  final String name;
  final double dailyRate;
  final int shiftHours;
  final bool isActive;
  final String? email;
  final String? mobile;
  final DateTime? joiningDate;
  // The auth user id of this worker's login account. Set at creation
  // time; null for workers created before the column existed (until
  // the migration backfills it or the worker signs in once).
  final String? authUserId;
  // Profile photo URL (Cloudinary). Optional; null means no photo.
  final String? photoUrl;
  // Pay type: 'daily' (hours-based, as before) or 'monthly' (day
  // marks: Full / Half / Absent + manual OT hours). Defaults to
  // 'daily' so every worker created before this column existed keeps
  // working exactly as before.
  final String payType;
  // Monthly salary (₹ / month). Only used when payType is 'monthly';
  // null for daily workers. dailyRate is stored as 0 for monthly
  // workers and must not be used for them.
  final double? monthlySalary;

  Worker({
    required this.id,
    required this.ownerId,
    required this.name,
    required this.dailyRate,
    required this.shiftHours,
    required this.isActive,
    this.email,
    this.mobile,
    this.joiningDate,
    this.authUserId,
    this.photoUrl,
    this.payType = 'daily',
    this.monthlySalary,
  });

  factory Worker.fromMap(Map<String, dynamic> m) => Worker(
        id: m['id'] as String,
        ownerId: m['owner_id'] as String,
        name: m['name'] as String,
        dailyRate: (m['daily_rate'] as num).toDouble(),
        shiftHours: (m['shift_hours'] as num?)?.toInt() ?? 8,
        isActive: (m['is_active'] as bool?) ?? true,
        email: m['email'] as String?,
        mobile: m['mobile'] as String?,
        joiningDate: m['joining_date'] == null
            ? null
            : DateTime.parse(m['joining_date'] as String),
        authUserId: m['auth_user_id'] as String?,
        photoUrl: m['photo_url'] as String?,
        payType: (m['pay_type'] as String?) ?? 'daily',
        monthlySalary: (m['monthly_salary'] as num?)?.toDouble(),
      );

  bool get isMonthly => payType == 'monthly';

  /// Hourly rate = daily rate / shift hours.
  double get hourlyRate => shiftHours > 0 ? dailyRate / shiftHours : 0;

  /// Pay for [hours] worked: pro-rata, overtime at the same hourly rate.
  double payFor(double hours) => hours * hourlyRate;

  /// OT hourly rate for a monthly worker: monthly salary spread over
  /// every hour of the month (days in month × shift hours).
  double monthlyOtRate(int daysInMonth) {
    if ((monthlySalary ?? 0) <= 0 || daysInMonth <= 0 || shiftHours <= 0) {
      return 0;
    }
    return monthlySalary! / (daysInMonth * shiftHours);
  }

  /// Pay for ONE marked day of a monthly worker: one day's share of
  /// the monthly salary (half share for a half day). OT is extra.
  double monthlyDayAmount(int daysInMonth, {bool half = false}) {
    if ((monthlySalary ?? 0) <= 0 || daysInMonth <= 0) return 0;
    return monthlySalary! / daysInMonth * (half ? 0.5 : 1);
  }

  /// One-line rate summary, e.g. "₹400 / 8 hours" or "₹30,000 / month".
  String get rateSummary => isMonthly
      ? '${inr(monthlySalary ?? 0)} / month'
      : '${inr(dailyRate)} / $shiftHours hours';
}

class AttendanceRow {
  final String id;
  final String workerId;
  final DateTime workDate;
  final double hours;
  final String? note;
  // Monthly marking: 'full' or 'half' (null for daily workers and for
  // rows made before this column existed). Absent = no row.
  final String? dayType;
  // Manually entered OT hours for the day (monthly workers only).
  final double otHours;

  AttendanceRow({
    required this.id,
    required this.workerId,
    required this.workDate,
    required this.hours,
    this.note,
    this.dayType,
    this.otHours = 0,
  });

  factory AttendanceRow.fromMap(Map<String, dynamic> m) => AttendanceRow(
        id: m['id'] as String,
        workerId: m['worker_id'] as String,
        workDate: DateTime.parse(m['work_date'] as String),
        hours: (m['hours'] as num).toDouble(),
        note: m['note'] as String?,
        dayType: m['day_type'] as String?,
        otHours: (m['ot_hours'] as num?)?.toDouble() ?? 0,
      );

  bool get isFullDay => dayType == 'full';
  bool get isHalfDay => dayType == 'half';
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

/// The signed-in user's own account profile.
class UserProfile {
  final String name;
  final String email;
  final String role; // 'manager' or 'worker'
  final String? mobile;

  UserProfile(
      {required this.name,
      required this.email,
      required this.role,
      this.mobile});
}

/// One document stored for a worker (e.g. Aadhaar). The file itself
/// lives on Cloudinary; only its URL is stored here.
class WorkerDocument {
  final String id;
  final String workerId;
  final String docType; // 'aadhaar', 'pan', 'other'
  final String fileUrl;
  final DateTime uploadedAt;

  WorkerDocument({
    required this.id,
    required this.workerId,
    required this.docType,
    required this.fileUrl,
    required this.uploadedAt,
  });

  factory WorkerDocument.fromMap(Map<String, dynamic> m) => WorkerDocument(
        id: m['id'] as String,
        workerId: m['worker_id'] as String,
        docType: (m['doc_type'] as String?) ?? 'other',
        fileUrl: m['file_url'] as String,
        uploadedAt: DateTime.parse(m['uploaded_at'] as String),
      );

  String get displayType {
    switch (docType) {
      case 'aadhaar':
        return 'Aadhaar Card';
      case 'pan':
        return 'PAN Card';
      default:
        return 'Document';
    }
  }
}

/// Strip spaces / dashes / country code from a typed mobile number, so
/// '98268 75811', '+91 9826875811' and '09826875811' all become
/// '9826875811'.
String normalizeMobile(String raw) {
  var digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.length == 12 && digits.startsWith('91')) {
    digits = digits.substring(2);
  } else if (digits.length == 11 && digits.startsWith('0')) {
    digits = digits.substring(1);
  }
  return digits;
}

/// Indian mobile: exactly 10 digits, starting with 6–9.
bool isValidIndianMobile(String raw) =>
    RegExp(r'^[6-9][0-9]{9}$').hasMatch(normalizeMobile(raw));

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
  // Monthly workers only: marked days counted after the last clear.
  final int fullDays;
  final int halfDays;

  WorkerBalance({
    required this.worker,
    required this.totalHours,
    required this.overtimeHours,
    required this.grossPay,
    required this.advances,
    required this.balance,
    required this.lastClearDate,
    this.fullDays = 0,
    this.halfDays = 0,
  });
}

/// One month of monthly pay, computed by [computeMonthlyPay].
class MonthlyPay {
  final int fullDays;
  final int halfDays;
  final double otHours;
  final double salary;
  final double otPay;
  double get gross => salary + otPay;
  const MonthlyPay({
    required this.fullDays,
    required this.halfDays,
    required this.otHours,
    required this.salary,
    required this.otPay,
  });
}

/// Number of calendar days in a month.
int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// MONTHLY PAY RULE (exact, per user spec) — applies to monthly workers
/// only; daily workers keep the hours-based rule (payFor).
///   salary = monthlySalary / daysInMonth * (fullDays + 0.5 * halfDays)
///   otPay  = otHours * (monthlySalary / (daysInMonth * shiftHours))
///   gross  = salary + otPay
/// daysInMonth is the calendar days of the month (28/29/30/31). Only
/// rows with an explicit day_type ('full' / 'half') count — rows made
/// before day_type existed (or daily rows of a switched worker) are
/// ignored for pay, never guessed.
MonthlyPay computeMonthlyPay({
  required double monthlySalary,
  required int shiftHours,
  required int daysInMonth,
  required int fullDays,
  required int halfDays,
  required double otHours,
}) {
  if (monthlySalary <= 0 || daysInMonth <= 0 || shiftHours <= 0) {
    return const MonthlyPay(
        fullDays: 0, halfDays: 0, otHours: 0, salary: 0, otPay: 0);
  }
  final salary =
      monthlySalary / daysInMonth * (fullDays + 0.5 * halfDays);
  final otPay = otHours * (monthlySalary / (daysInMonth * shiftHours));
  return MonthlyPay(
    fullDays: fullDays,
    halfDays: halfDays,
    otHours: otHours,
    salary: salary,
    otPay: otPay,
  );
}

String inr(double v) => '\u20B9${v.toStringAsFixed(0)}';

String fmtDate(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Joining date as DDMMYYYY (e.g. 01012026) — the worker's first password.
String ddmmyyyy(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}'
    '${d.month.toString().padLeft(2, '0')}${d.year}';

/// Monthly stats for one worker: present/absent days, overtime, pay.
/// For monthly workers, present = full + half marked days and gross is
/// the monthly formula for that month (see computeMonthlyPay).
class WorkerStats {
  final Worker worker;
  final int presentDays;
  final int absentDays;
  final double overtimeHours;
  final double grossPay;
  final double advances;
  final double balance;
  final DateTime? lastClearDate;
  final int fullDays;
  final int halfDays;

  WorkerStats({
    required this.worker,
    required this.presentDays,
    required this.absentDays,
    required this.overtimeHours,
    required this.grossPay,
    required this.advances,
    required this.balance,
    required this.lastClearDate,
    this.fullDays = 0,
    this.halfDays = 0,
  });
}

/// One row of the manager's Excel-style daily-hours grid. For monthly
/// workers [dayMarks] holds 'F' / 'H' per marked day (absent = no entry)
/// and [fullDays]/[halfDays] the month's counts; [dayHours] keeps the
/// stored hours (shift hours for a full day, half of that for a half
/// day) so totals stay meaningful.
class MonthlyGridRow {
  final Worker worker;
  final Map<int, double> dayHours; // day of month -> hours worked
  final Map<int, String> dayMarks; // day of month -> 'F' or 'H' (monthly)
  final int fullDays;
  final int halfDays;
  final double totalHours;
  final double overtimeHours;
  final double grossPay;
  final double otPay;
  final double advances;
  final double balance;

  MonthlyGridRow({
    required this.worker,
    required this.dayHours,
    this.dayMarks = const {},
    this.fullDays = 0,
    this.halfDays = 0,
    required this.totalHours,
    required this.overtimeHours,
    required this.grossPay,
    this.otPay = 0,
    required this.advances,
    required this.balance,
  });
}

/// One month of one worker's full history: attendance, advances and
/// payments (clears). Used by the manager's worker history screen.
class WorkerMonthDetail {
  final List<AttendanceRow> attendance;
  final List<Advance> advances;
  final List<Payment> payments;

  WorkerMonthDetail({
    required this.attendance,
    required this.advances,
    required this.payments,
  });
}

String fmtDateTime(DateTime d) =>
    '${fmtDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
