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

/// Joining date as DDMMYYYY (e.g. 01012026) — the worker's first password.
String ddmmyyyy(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}'
    '${d.month.toString().padLeft(2, '0')}${d.year}';

/// Monthly stats for one worker: present/absent days, overtime, pay.
class WorkerStats {
  final Worker worker;
  final int presentDays;
  final int absentDays;
  final double overtimeHours;
  final double grossPay;
  final double advances;
  final double balance;
  final DateTime? lastClearDate;

  WorkerStats({
    required this.worker,
    required this.presentDays,
    required this.absentDays,
    required this.overtimeHours,
    required this.grossPay,
    required this.advances,
    required this.balance,
    required this.lastClearDate,
  });
}

/// One row of the manager's Excel-style daily-hours grid.
class MonthlyGridRow {
  final Worker worker;
  final Map<int, double> dayHours; // day of month -> hours worked
  final double totalHours;
  final double overtimeHours;
  final double grossPay;
  final double advances;
  final double balance;

  MonthlyGridRow({
    required this.worker,
    required this.dayHours,
    required this.totalHours,
    required this.overtimeHours,
    required this.grossPay,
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
