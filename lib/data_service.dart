// All Supabase access for Work Ledger. Every query runs as the signed-in
// user, so RLS (owner_id = auth.uid()) applies automatically. We still pass
// owner_id explicitly on inserts.
import 'package:supabase_flutter/supabase_flutter.dart';
import 'models.dart';

class Db {
  static SupabaseClient get _c => Supabase.instance.client;
  static String get uid => _c.auth.currentUser!.id;

  // ---------- Validation (defence in depth) ----------
  // Screens validate first; these guards make sure bad data can never
  // reach the database even if a caller forgets to check.
  static void _checkWorker(String name, double rate, int hours) {
    if (name.trim().isEmpty) {
      throw ArgumentError('Worker name is required.');
    }
    if (rate <= 0) {
      throw ArgumentError('Daily rate must be more than 0.');
    }
    if (hours < 1 || hours > 24) {
      throw ArgumentError('Shift hours must be between 1 and 24.');
    }
  }

  static void _checkAmount(double amount) {
    if (amount <= 0) {
      throw ArgumentError('Amount must be more than 0.');
    }
  }

  static void _checkHours(double hours) {
    if (hours < 0 || hours > 24) {
      throw ArgumentError('Hours must be between 0 and 24.');
    }
  }

  // ---------- Settings ----------
  static Future<AppSettings> getSettings() async {
    final rows = await _c
        .from('app_settings')
        .select()
        .eq('owner_id', uid)
        .maybeSingle();
    if (rows == null) return const AppSettings();
    return AppSettings.fromMap(rows);
  }

  static Future<void> saveSettings(AppSettings s) async {
    await _c.from('app_settings').upsert({
      'owner_id': uid,
      'default_shift_hours': s.defaultShiftHours,
      'month_start_day': s.monthStartDay,
    });
  }

  static Future<void> ensureProfile({String? displayName}) async {
    final user = _c.auth.currentUser;
    if (user == null) return;
    final metaName = user.userMetadata?['display_name'];
    final name = (displayName?.trim().isNotEmpty == true)
        ? displayName!.trim()
        : (metaName is String && metaName.trim().isNotEmpty)
            ? metaName.trim()
            : user.email?.split('@').first ?? '';
    await _c.from('profiles').upsert({
      'id': user.id,
      'email': user.email ?? '',
      'display_name': name,
    });
  }

  // ---------- Workers ----------
  static Future<List<Worker>> getWorkers({bool activeOnly = false}) async {
    var q = _c.from('workers').select().eq('owner_id', uid);
    final res = await q.order('name');
    final list =
        (res as List).map((e) => Worker.fromMap(e as Map<String, dynamic>));
    final all = list.toList();
    return activeOnly ? all.where((w) => w.isActive).toList() : all;
  }

  static Future<void> addWorker(
      String name, double dailyRate, int shiftHours) async {
    _checkWorker(name, dailyRate, shiftHours);
    await _c.from('workers').insert({
      'owner_id': uid,
      'name': name.trim(),
      'daily_rate': dailyRate,
      'shift_hours': shiftHours,
      'is_active': true,
    });
  }

  static Future<void> updateWorker(
      Worker w, String name, double dailyRate, int shiftHours) async {
    _checkWorker(name, dailyRate, shiftHours);
    await _c.from('workers').update({
      'name': name.trim(),
      'daily_rate': dailyRate,
      'shift_hours': shiftHours,
    }).eq('id', w.id);
  }

  static Future<void> setWorkerActive(Worker w, bool active) async {
    await _c
        .from('workers')
        .update({'is_active': active}).eq('id', w.id);
  }

  static Future<void> deleteWorker(Worker w) async {
    await _c.from('workers').delete().eq('id', w.id);
  }

  // ---------- Attendance ----------
  static Future<Map<String, AttendanceRow>> getAttendanceForDate(
      DateTime date) async {
    final res = await _c
        .from('attendance')
        .select()
        .eq('owner_id', uid)
        .eq('work_date', dateKey(date));
    final map = <String, AttendanceRow>{};
    for (final e in (res as List)) {
      final row = AttendanceRow.fromMap(e as Map<String, dynamic>);
      map[row.workerId] = row;
    }
    return map;
  }

  static Future<List<AttendanceRow>> getAttendanceForWorker(
      String workerId) async {
    final res = await _c
        .from('attendance')
        .select()
        .eq('owner_id', uid)
        .eq('worker_id', workerId)
        .order('work_date');
    return (res as List)
        .map((e) => AttendanceRow.fromMap(e as Map<String, dynamic>))
        .toList();
  }

  /// Save (upsert) one day's hours for a worker. 0 hours removes the row.
  static Future<void> saveAttendance(
      String workerId, DateTime date, double hours,
      {String? note}) async {
    _checkHours(hours);
    if (hours <= 0) {
      await _c
          .from('attendance')
          .delete()
          .eq('owner_id', uid)
          .eq('worker_id', workerId)
          .eq('work_date', dateKey(date));
      return;
    }
    await _c.from('attendance').upsert(
      {
        'owner_id': uid,
        'worker_id': workerId,
        'work_date': dateKey(date),
        'hours': hours,
        'note': note,
      },
      onConflict: 'worker_id,work_date',
    );
  }

  // ---------- Advances ----------
  static Future<List<Advance>> getAdvancesForWorker(String workerId) async {
    final res = await _c
        .from('advances')
        .select()
        .eq('owner_id', uid)
        .eq('worker_id', workerId)
        .order('advance_date', ascending: false);
    return (res as List)
        .map((e) => Advance.fromMap(e as Map<String, dynamic>))
        .toList();
  }

  static Future<void> addAdvance(
      String workerId, double amount, DateTime date, String? note) async {
    _checkAmount(amount);
    await _c.from('advances').insert({
      'owner_id': uid,
      'worker_id': workerId,
      'amount': amount,
      'advance_date': dateKey(date),
      'note': note,
    });
  }

  static Future<void> deleteAdvance(String id) async {
    await _c.from('advances').delete().eq('id', id);
  }

  // ---------- Payments (Clear & Reset) ----------
  static Future<List<Payment>> getPaymentsForWorker(String workerId) async {
    final res = await _c
        .from('payments')
        .select()
        .eq('owner_id', uid)
        .eq('worker_id', workerId)
        .order('paid_at', ascending: false);
    return (res as List)
        .map((e) => Payment.fromMap(e as Map<String, dynamic>))
        .toList();
  }

  /// Record a payment. [clearedThrough] = the date up to which the hisaab
  /// is now CLEAR. Everything on/before it is settled; the balance restarts
  /// from zero for work after it.
  static Future<void> addPayment(String workerId, double amount,
      DateTime clearedThrough, String? note) async {
    _checkAmount(amount);
    await _c.from('payments').insert({
      'owner_id': uid,
      'worker_id': workerId,
      'amount': amount,
      'paid_at': DateTime.now().toUtc().toIso8601String(),
      'cleared_through_date': dateKey(clearedThrough),
      'note': note,
    });
  }

  // ---------- Balance (Clear & Reset rule) ----------
  static Future<WorkerBalance> getBalance(Worker w) async {
    final att = await getAttendanceForWorker(w.id);
    final adv = await getAdvancesForWorker(w.id);
    final pay = await getPaymentsForWorker(w.id);

    DateTime? lastClear;
    for (final p in pay) {
      if (lastClear == null || p.clearedThroughDate.isAfter(lastClear)) {
        lastClear = p.clearedThroughDate;
      }
    }

    bool afterClear(DateTime d) {
      if (lastClear == null) return true;
      final dd = DateTime(d.year, d.month, d.day);
      final cc = DateTime(lastClear.year, lastClear.month, lastClear.day);
      return dd.isAfter(cc);
    }

    double hours = 0, ot = 0, gross = 0, advances = 0;
    for (final a in att) {
      if (!afterClear(a.workDate)) continue;
      hours += a.hours;
      if (a.hours > w.shiftHours) ot += a.hours - w.shiftHours;
      gross += w.payFor(a.hours);
    }
    for (final a in adv) {
      if (afterClear(a.advanceDate)) advances += a.amount;
    }
    return WorkerBalance(
      worker: w,
      totalHours: hours,
      overtimeHours: ot,
      grossPay: gross,
      advances: advances,
      balance: gross - advances,
      lastClearDate: lastClear,
    );
  }

  static Future<List<WorkerBalance>> getAllBalances() async {
    final workers = await getWorkers(activeOnly: true);
    final out = <WorkerBalance>[];
    for (final w in workers) {
      out.add(await getBalance(w));
    }
    return out;
  }
}
