// All Supabase access for Staff Manager. Every query runs as the signed-in
// user, so RLS (owner_id = auth.uid()) applies automatically. We still pass
// owner_id explicitly on inserts. Workers read their own rows through the
// extra RLS policies (matched by login email / profiles.worker_id).
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'models.dart';
import 'supabase_config.dart';

/// Result of creating a worker: the worker row is always saved; the login
/// account may fail separately (e.g. email rate limit) — see [authError].
class WorkerCreateResult {
  final Worker worker;
  final bool authCreated;
  final String? authError;
  WorkerCreateResult({
    required this.worker,
    required this.authCreated,
    this.authError,
  });
}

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

  static void _checkMonthlyWorker(
      String name, double monthlySalary, int hours) {
    if (name.trim().isEmpty) {
      throw ArgumentError('Worker name is required.');
    }
    if (monthlySalary <= 0) {
      throw ArgumentError('Monthly salary must be more than 0.');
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

  // ---------- Roles ----------
  /// After any sign-in / sign-up: link the signed-in user to their worker
  /// row (matched by login account id first, then by login email) or mark
  /// them as a manager. Creates or updates the profiles row with the
  /// role. Returns the role.
  static Future<String> linkWorkerAccount({String? displayName}) async {
    final user = _c.auth.currentUser;
    if (user == null) return 'manager';
    final email = (user.email ?? '').trim().toLowerCase();
    String role = 'manager';
    String? workerId;
    // Match by the login account id first: mobile-only workers have no
    // email on their worker row, so an email match can never find them.
    try {
      final row = await _c
          .from('workers')
          .select('id')
          .eq('auth_user_id', user.id)
          .maybeSingle();
      if (row != null) {
        role = 'worker';
        workerId = (row as Map)['id'] as String;
      }
    } catch (_) {}
    if (workerId == null && email.isNotEmpty) {
      try {
        final row = await _c
            .from('workers')
            .select('id')
            .eq('email', email)
            .maybeSingle();
        if (row != null) {
          role = 'worker';
          workerId = (row as Map)['id'] as String;
          // Backfill the auth user id on the worker row when it is
          // missing (workers created before the auth_user_id column
          // existed). A separate query, so a missing column can never
          // break role resolution — and best effort: RLS may deny a
          // worker updating their own row, which is fine, the
          // creation-time capture and the migration backfill are the
          // reliable paths.
          try {
            final authRow = await _c
                .from('workers')
                .select('auth_user_id')
                .eq('id', workerId)
                .maybeSingle();
            final existing =
                (authRow as Map?)?['auth_user_id'] as String?;
            if (existing == null || existing.isEmpty) {
              await _c.from('workers').update(
                {'auth_user_id': user.id},
              ).eq('id', workerId);
            }
          } catch (_) {}
        }
      } catch (_) {
        // Lookup failed (e.g. migration not run yet) — fall through as a
        // manager; the manager shell is the safe default.
      }
    }
    final metaName = user.userMetadata?['display_name'];
    final name = (displayName?.trim().isNotEmpty == true)
        ? displayName!.trim()
        : (metaName is String && metaName.trim().isNotEmpty)
            ? metaName.trim()
            : user.email?.split('@').first ?? '';
    // Only write a profiles row for a worker, or update one that
    // already exists. A manager whose account was deleted in-app must
    // NOT get a fresh profile row on the next sign-in: the delete does
    // remove the row, but every sign-in runs this method, and the old
    // unconditional upsert recreated it at once (live test #3: the
    // profile "survived" the delete). The login itself still works
    // after a delete — GoTrue refuses self-delete — but the deleted
    // profile must stay deleted. Managers without a row lose nothing:
    // getMyProfile and getMyRole fall back to auth metadata / email.
    bool writeProfile = role == 'worker';
    if (!writeProfile) {
      try {
        final existing = await _c
            .from('profiles')
            .select('id')
            .eq('id', user.id)
            .maybeSingle();
        writeProfile = existing != null;
      } catch (_) {}
    }
    if (writeProfile) {
      await _c.from('profiles').upsert({
        'id': user.id,
        'email': email,
        'display_name': name,
        'role': role,
        'worker_id': workerId,
      });
    }
    return role;
  }

  /// The signed-in user's role from their profiles row.
  static Future<String> getMyRole() async {
    try {
      final row = await _c
          .from('profiles')
          .select('role')
          .eq('id', uid)
          .maybeSingle();
      final role = (row as Map?)?['role'] as String?;
      if (role == 'worker') return 'worker';
      if (role == 'manager') return 'manager';
    } catch (_) {}
    return 'manager';
  }

  /// Change the signed-in user's own password.
  static Future<void> changePassword(String newPassword) async {
    if (newPassword.length < 6) {
      throw ArgumentError('The new password must be at least 6 characters.');
    }
    await _c.auth.updateUser(UserAttributes(password: newPassword));
  }

  /// The signed-in worker's own worker row. Preferred match is the
  /// profiles row (it links the login to its worker row), which works
  /// for mobile-only workers too; the login-email match is the fallback
  /// for workers created with an email.
  static Future<Worker?> getMyWorkerRow() async {
    final user = _c.auth.currentUser;
    if (user == null) return null;
    try {
      final p = await _c
          .from('profiles')
          .select('worker_id')
          .eq('id', user.id)
          .maybeSingle();
      final wid = (p as Map?)?['worker_id'] as String?;
      if (wid != null && wid.isNotEmpty) {
        final w = await getWorkerById(wid);
        if (w != null) return w;
      }
    } catch (_) {}
    final email = (user.email ?? '').trim().toLowerCase();
    if (email.isEmpty) return null;
    final row = await _c
        .from('workers')
        .select()
        .eq('email', email)
        .maybeSingle();
    if (row == null) return null;
    return Worker.fromMap(row);
  }

  /// Mobile + joining-date worker login. The check runs in the
  /// SECURITY DEFINER function verify_worker_login, which returns the
  /// worker's login email ONLY on an exact match — a wrong guess returns
  /// nothing, and anonymous callers can never list workers. Returns the
  /// login email on success, null otherwise.
  static Future<String?> verifyWorkerLogin({
    required String mobile,
    required String joiningDate,
  }) async {
    final cleanMobile = normalizeMobile(mobile);
    final cleanDate = joiningDate.replaceAll(RegExp(r'\D'), '');
    if (!isValidIndianMobile(cleanMobile) || cleanDate.length != 8) {
      return null;
    }
    final res = await _c.rpc('verify_worker_login', params: {
      'p_mobile': cleanMobile,
      'p_joining_date': cleanDate,
    });
    final rows = res as List?;
    if (rows == null || rows.isEmpty) return null;
    return (rows.first as Map)['login_email'] as String?;
  }

  // ---------- Account ----------
  /// The signed-in user's own profile (name, email, role, mobile).
  /// Falls back to the auth metadata / email when no profiles row
  /// exists yet.
  static Future<UserProfile> getMyProfile() async {
    final user = _c.auth.currentUser;
    final email = (user?.email ?? '').trim().toLowerCase();
    String name = '';
    String role = 'manager';
    String? mobile;
    try {
      final row = await _c
          .from('profiles')
          .select('display_name, email, role, mobile')
          .eq('id', uid)
          .maybeSingle();
      if (row != null) {
        name = ((row as Map)['display_name'] as String?) ?? '';
        role = ((row as Map)['role'] as String?) ?? 'manager';
        mobile = (row as Map)['mobile'] as String?;
      }
    } catch (_) {}
    if (name.isEmpty) {
      final meta = user?.userMetadata?['display_name'];
      if (meta is String) name = meta.trim();
    }
    if (name.isEmpty && email.isNotEmpty) name = email.split('@').first;
    return UserProfile(name: name, email: email, role: role, mobile: mobile);
  }

  /// Update the signed-in user's own profile: name and mobile. The
  /// name is also kept in the auth metadata, so the dashboard greeting
  /// works even before a profiles row exists. (A profiles row is only
  /// created here from the Profile screen — never on sign-in — so a
  /// deleted profile is never resurrected by logging in.)
  static Future<void> updateMyProfile({
    required String name,
    String? mobile,
  }) async {
    final cleanName = name.trim();
    if (cleanName.length < 2) {
      throw ArgumentError('Please enter your full name.');
    }
    final cleanMobile =
        (mobile ?? '').trim().isEmpty ? null : normalizeMobile(mobile!);
    if (cleanMobile != null && !isValidIndianMobile(cleanMobile)) {
      throw ArgumentError('Enter a valid 10-digit mobile number.');
    }
    final role = await getMyRole();
    await _c.from('profiles').upsert({
      'id': uid,
      'email': _c.auth.currentUser?.email ?? '',
      'display_name': cleanName,
      'mobile': cleanMobile,
      'role': role,
    });
    await _c.auth.updateUser(
      UserAttributes(data: {'display_name': cleanName}),
    );
  }

  /// Manager: delete ALL owned app data. The login account itself
  /// CANNOT be removed from the app: this project's GoTrue refuses
  /// self-delete (DELETE /auth/v1/user answers 405, Allow: GET, PUT),
  /// so only an admin can remove the login in the Supabase dashboard.
  /// The caller signs the user out and tells them that.
  ///
  /// Linked logins are checked FIRST: if any of this manager's workers
  /// still has a login account linked to it, NOTHING is deleted and the
  /// refusal is thrown. The reliable signal is workers.auth_user_id
  /// (stored at worker creation, so it catches logins even for workers
  /// who never signed in — their profiles row only exists after the
  /// first sign-in). The old profiles check runs as a fallback (e.g.
  /// when the auth_user_id migration has not run yet). The workers
  /// delete runs before the other data deletes, so a linked login
  /// (enforced by the profiles.worker_id foreign key) refuses the
  /// whole operation before any data is lost.
  ///
  /// The refusal cannot tell a live login from a stale one: the client
  /// cannot read auth.users, so a worker whose login was already
  /// removed in the dashboard still leaves a stale auth_user_id on
  /// their worker row and the refusal would block the manager forever
  /// (live test #3, step 4). The escape hatch is [force]: with
  /// force=true the refusal checks are skipped and the worker rows are
  /// deleted along with everything else. The UI must warn the manager
  /// first — those logins are left orphaned (signed in to an empty
  /// account) and an admin must remove them in the dashboard.
  static const linkedLoginsRefusal =
      'Some workers still have login accounts linked to them. Ask those workers to delete their accounts first, then try again.';

  static Future<void> deleteManagerAccount({bool force = false}) async {
    final myUid = uid;
    const refusal = linkedLoginsRefusal;
    // 1. Reliable check: any of my workers still has a linked login?
    // Skipped when force=true (see the doc comment above).
    bool hasLinked = false;
    if (!force) {
      try {
        final List linked = await _c
            .from('workers')
            .select('id')
            .eq('owner_id', myUid)
            .not('auth_user_id', 'is', null)
            .limit(1);
        hasLinked = linked.isNotEmpty;
      } catch (_) {
        // Column not present yet (migration not run) — fall through to
        // the profiles check below.
      }
      if (!hasLinked) {
        // Fallback check: any worker profile linked to one of my
        // workers? (Profiles RLS is owner-only, so this may return
        // nothing even when links exist — the workers delete below is
        // the real enforcement.)
        final myWorkers =
            await _c.from('workers').select('id').eq('owner_id', myUid);
        final ids = (myWorkers as List)
            .map((e) => (e as Map)['id'] as String)
            .toList();
        if (ids.isNotEmpty) {
          final List linked = await _c
              .from('profiles')
              .select('id')
              .inFilter('worker_id', ids)
              .limit(1);
          hasLinked = linked.isNotEmpty;
        }
      }
      if (hasLinked) {
        throw ArgumentError(refusal);
      }
    }
    // 2. Delete the workers FIRST, one by one through deleteWorker:
    // each removes its own records and the profiles link left by a
    // sign-in. (A bulk workers delete cannot do this: the profiles
    // foreign key refuses it, and the manager cannot delete another
    // user's profiles row through RLS — live test #5: the "delete
    // anyway" path failed with the linked-logins refusal for exactly
    // this reason.) A linked login refuses this delete (foreign key),
    // and nothing else has been touched yet.
    try {
      final myWorkerRows =
          await _c.from('workers').select('id').eq('owner_id', myUid);
      for (final row in (myWorkerRows as List)) {
        await deleteWorkerById((row as Map)['id'] as String);
      }
    } on PostgrestException catch (e) {
      if (e.code == '23503') {
        throw ArgumentError(refusal);
      }
      rethrow;
    }
    // 3. Now delete the rest of the owned data.
    await _c.from('attendance').delete().eq('owner_id', myUid);
    await _c.from('advances').delete().eq('owner_id', myUid);
    await _c.from('payments').delete().eq('owner_id', myUid);
    await _c.from('app_settings').delete().eq('owner_id', myUid);
    await _c.from('profiles').delete().eq('id', myUid);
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

  /// Create a worker AND their login account immediately.
  /// Email is OPTIONAL; the mobile number is REQUIRED (it is the
  /// worker's login identifier). The worker row is saved first and is
  /// kept even if the account creation fails (the result says why).
  /// The login password is the joining date in DDMMYYYY form. The
  /// account is created with a plain HTTP call to GoTrue, so the
  /// manager's own session is never touched. When the worker has no
  /// email, the login account uses a generated address
  /// (`w<mobile>@workledger.local`) — it never receives mail; the worker
  /// logs in with mobile number + joining date. The password is never
  /// logged or stored anywhere.
  ///
  /// NO EMAIL VERIFICATION FOR WORKERS — EVER. Worker creation never
  /// asks anyone to verify anything: with email confirmation OFF (the
  /// current project setting) the account is confirmed at once and the
  /// worker logs in immediately. If confirmation is ever switched ON,
  /// GoTrue would hold the new account unconfirmed; in that case the
  /// worker is STILL created instantly and the result carries a clear
  /// message saying an admin must confirm the login once in the
  /// Supabase dashboard (or use the server-side Edge Function in
  /// supabase/functions/create-worker-login, which creates the login
  /// pre-confirmed). The verify/resend flow is for the MANAGER's own
  /// sign-up only — never for workers.
  static Future<WorkerCreateResult> createWorker({
    required String name,
    String? email,
    required String mobile,
    required DateTime joiningDate,
    required double dailyRate,
    required int shiftHours,
    String? photoUrl,
    String payType = 'daily',
    double? monthlySalary,
  }) async {
    final monthly = payType == 'monthly';
    if (monthly) {
      _checkMonthlyWorker(name, monthlySalary ?? 0, shiftHours);
    } else {
      _checkWorker(name, dailyRate, shiftHours);
    }
    final cleanMobile = normalizeMobile(mobile);
    if (!isValidIndianMobile(cleanMobile)) {
      throw ArgumentError('Enter a valid 10-digit mobile number.');
    }
    final cleanEmail = (email ?? '').trim().toLowerCase();
    if (cleanEmail.isNotEmpty && !cleanEmail.contains('@')) {
      throw ArgumentError('Enter a valid email address.');
    }
    // Mobile must be unique per manager — it is the login identifier.
    final mobileTaken = await _c
        .from('workers')
        .select('id')
        .eq('owner_id', uid)
        .eq('mobile', cleanMobile)
        .maybeSingle();
    if (mobileTaken != null) {
      throw ArgumentError('A worker with this mobile number already exists.');
    }
    if (cleanEmail.isNotEmpty) {
      final existing = await _c
          .from('workers')
          .select('id')
          .eq('owner_id', uid)
          .eq('email', cleanEmail)
          .maybeSingle();
      if (existing != null) {
        throw ArgumentError('A worker with this email already exists.');
      }
    }
    // The login address: the real email when given, otherwise a
    // generated one tied to the mobile number.
    final loginEmail =
        cleanEmail.isNotEmpty ? cleanEmail : 'w$cleanMobile@workledger.local';
    final insertRow = <String, dynamic>{
      'owner_id': uid,
      'name': name.trim(),
      'daily_rate': monthly ? 0 : dailyRate,
      'shift_hours': shiftHours,
      'is_active': true,
      'email': cleanEmail.isEmpty ? null : cleanEmail,
      'mobile': cleanMobile,
      'joining_date': dateKey(joiningDate),
      // Stored separately so a later mobile change never breaks login.
      'login_email': loginEmail,
      'photo_url': photoUrl,
      'pay_type': monthly ? 'monthly' : 'daily',
      'monthly_salary': monthly ? monthlySalary : null,
    };
    // If migration v2c has not run yet the new columns do not exist:
    // retry once without them so worker creation never breaks — the
    // worker is then saved as daily and the manager can fix the pay
    // type after the migration runs.
    Map<String, dynamic> inserted;
    try {
      inserted =
          await _c.from('workers').insert(insertRow).select().single();
    } on PostgrestException catch (e) {
      final msg = e.message.toLowerCase();
      if (msg.contains('pay_type') || msg.contains('monthly_salary')) {
        insertRow.remove('pay_type');
        insertRow.remove('monthly_salary');
        inserted =
            await _c.from('workers').insert(insertRow).select().single();
      } else {
        rethrow;
      }
    }
    final worker = Worker.fromMap(inserted);

    String? authError;
    try {
      final res = await http.post(
        Uri.parse('${SupabaseConfig.url}/auth/v1/signup'),
        headers: {
          'apikey': SupabaseConfig.anonKey,
          'Authorization': 'Bearer ${SupabaseConfig.anonKey}',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'email': loginEmail,
          'password': ddmmyyyy(joiningDate),
          'data': {'display_name': name.trim(), 'role': 'worker'},
        }),
      );
      if (res.statusCode == 200 || res.statusCode == 201) {
        // Confirmation check: with email confirmation OFF GoTrue
        // returns a session (access_token) and the account is usable
        // at once. With confirmation ON it returns the user with
        // confirmation_sent_at and NO session — the account exists but
        // the worker cannot log in until someone confirms it. The
        // worker row is already saved either way; only the message
        // changes, and it never asks the worker to verify anything.
        bool confirmationPending = false;
        try {
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          final hasSession = (body['access_token'] as String?) != null;
          final userObj = body['user'] as Map<String, dynamic>?;
          final sentAt = userObj?['confirmation_sent_at'] as String?;
          confirmationPending =
              !hasSession && sentAt != null && sentAt.isNotEmpty;
        } catch (_) {}
        if (confirmationPending) {
          authError = cleanEmail.isNotEmpty
              ? 'Worker added, but their login email needs confirmation. Ask them to open the confirmation email (check Spam) and tap the link — then they can log in with mobile number and joining date.'
              : 'Worker added, but email confirmation is switched on in the project, so this login cannot confirm itself. An admin must confirm it once in the Supabase dashboard (Authentication → Users → $loginEmail → Confirm email) — after that the worker logs in with mobile number and joining date.';
        }
        // Account created. Capture the new auth user id on the worker
        // row — the manager-delete refusal needs this signal even for
        // workers who never sign in (their profiles row only exists
        // after the first sign-in). Any session in the response is
        // ignored on purpose — the manager stays signed in as the
        // manager. Best effort: the column may not exist yet if the
        // migration has not run — the worker and login are still
        // created.
        try {
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          final userObj = body['user'] as Map<String, dynamic>?;
          final authUserId = userObj?['id'] as String?;
          if (authUserId != null && authUserId.isNotEmpty) {
            await _c.from('workers').update(
              {'auth_user_id': authUserId},
            ).eq('id', worker.id);
          }
        } catch (_) {}
      } else if (res.statusCode == 429) {
        authError =
            'Email limit reached. The login account was not created yet — please delete this worker and add them again later.';
      } else {
        String msg = '';
        try {
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          msg = ((body['msg'] ?? body['message'] ?? '') as String?) ?? '';
        } catch (_) {}
        if (msg.toLowerCase().contains('already registered') ||
            msg.toLowerCase().contains('already exists')) {
          authError = 'An account with this login email already exists.';
        } else if (msg.isNotEmpty) {
          authError = msg;
        } else {
          authError =
              'The login account could not be created. The worker cannot log in yet — please delete this worker and add them again.';
        }
      }
    } catch (_) {
      authError =
          'The login account could not be created. Please check your connection and try again — if it keeps failing, delete this worker and add them again.';
    }
    return WorkerCreateResult(
      worker: worker,
      authCreated: authError == null,
      authError: authError,
    );
  }

  static Future<void> updateWorker(
    Worker w,
    String name,
    double dailyRate,
    int shiftHours, {
    String? email,
    String? mobile,
    DateTime? joiningDate,
    String? payType,
    double? monthlySalary,
  }) async {
    final monthly = (payType ?? w.payType) == 'monthly';
    if (monthly) {
      _checkMonthlyWorker(name, monthlySalary ?? w.monthlySalary ?? 0,
          shiftHours);
    } else {
      _checkWorker(name, dailyRate, shiftHours);
    }
    // Mobile is required (it is the worker's login identifier); email
    // stays optional. Changing the mobile is safe: the login account's
    // address is stored separately (login_email) and never changes.
    final cleanMobile = normalizeMobile(mobile ?? '');
    if (!isValidIndianMobile(cleanMobile)) {
      throw ArgumentError('Enter a valid 10-digit mobile number.');
    }
    final cleanEmail = (email ?? '').trim().toLowerCase();
    if (cleanEmail.isNotEmpty && !cleanEmail.contains('@')) {
      throw ArgumentError('Enter a valid email address.');
    }
    if (cleanMobile != (w.mobile ?? '')) {
      final taken = await _c
          .from('workers')
          .select('id')
          .eq('owner_id', uid)
          .eq('mobile', cleanMobile)
          .neq('id', w.id)
          .maybeSingle();
      if (taken != null) {
        throw ArgumentError(
            'A worker with this mobile number already exists.');
      }
    }
    final updateRow = <String, dynamic>{
      'name': name.trim(),
      'daily_rate': monthly ? 0 : dailyRate,
      'shift_hours': shiftHours,
      'email': cleanEmail.isEmpty ? null : cleanEmail,
      'mobile': cleanMobile,
      'joining_date':
          joiningDate == null ? null : dateKey(joiningDate),
      'pay_type': monthly ? 'monthly' : 'daily',
      'monthly_salary': monthly ? monthlySalary : null,
    };
    // Same migration fallback as createWorker: if v2c has not run yet,
    // retry without the new columns.
    try {
      await _c.from('workers').update(updateRow).eq('id', w.id);
    } on PostgrestException catch (e) {
      final msg = e.message.toLowerCase();
      if (msg.contains('pay_type') || msg.contains('monthly_salary')) {
        updateRow.remove('pay_type');
        updateRow.remove('monthly_salary');
        await _c.from('workers').update(updateRow).eq('id', w.id);
      } else {
        rethrow;
      }
    }
  }

  static Future<void> setWorkerActive(Worker w, bool active) async {
    await _c.from('workers').update({'is_active': active}).eq('id', w.id);
  }

  /// Set or clear a worker's profile photo (Cloudinary URL, or null to
  /// remove it). Used by the worker form and the profile screen; the
  /// photo is always optional and never blocks anything else.
  static Future<void> updateWorkerPhoto(Worker w, String? photoUrl) async {
    await _c
        .from('workers')
        .update({'photo_url': photoUrl}).eq('id', w.id);
  }

  /// Delete a worker and ALL of their records (attendance, advances,
  /// payments, documents) plus the profiles link created when they
  /// signed in. Runs as the SECURITY DEFINER function delete_worker:
  /// the manager cannot delete another user's profiles row through
  /// RLS, and its foreign key (profiles.worker_id, no cascade) would
  /// otherwise refuse the worker delete — live test #5: worker delete
  /// failed 3x once the worker had signed in. The worker's GoTrue
  /// login itself is NOT removed — an admin removes it in the
  /// dashboard; it is left with no data.
  static Future<void> deleteWorker(Worker w) async {
    await deleteWorkerById(w.id);
  }

  static Future<void> deleteWorkerById(String workerId) async {
    await _c.rpc('delete_worker', params: {'p_worker_id': workerId});
  }

  // ---------- Worker documents (Cloudinary URLs) ----------
  static Future<List<WorkerDocument>> getWorkerDocuments(
      String workerId) async {
    final res = await _c
        .from('worker_documents')
        .select()
        .eq('worker_id', workerId)
        .order('uploaded_at', ascending: false);
    return (res as List)
        .map((e) => WorkerDocument.fromMap(e as Map<String, dynamic>))
        .toList();
  }

  static Future<WorkerDocument> addWorkerDocument({
    required String workerId,
    required String docType,
    required String fileUrl,
  }) async {
    final inserted = await _c.from('worker_documents').insert({
      'worker_id': workerId,
      'doc_type': docType,
      'file_url': fileUrl,
    }).select().single();
    return WorkerDocument.fromMap(inserted);
  }

  static Future<void> deleteWorkerDocument(String id) async {
    await _c.from('worker_documents').delete().eq('id', id);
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
    String workerId, {
    bool asWorker = false,
  }) async {
    var q = _c.from('attendance').select().eq('worker_id', workerId);
    if (!asWorker) q = q.eq('owner_id', uid);
    final res = await q.order('work_date');
    return (res as List)
        .map((e) => AttendanceRow.fromMap(e as Map<String, dynamic>))
        .toList();
  }

  /// Save (upsert) one day's attendance for a worker. 0 hours removes
  /// the row. Daily workers pass [hours] as before (dayType stays null).
  /// Monthly workers pass [dayType] ('full' / 'half' / 'absent') plus
  /// optional manual [otHours]; [shiftHours] is needed to store the
  /// day's hours (full = shift hours, half = half of them). Absent
  /// deletes the row, exactly like 0 hours for daily workers.
  static Future<void> saveAttendance(
    String workerId,
    DateTime date,
    double hours, {
    String? note,
    String? dayType,
    double otHours = 0,
    int? shiftHours,
  }) async {
    if (dayType != null) {
      if (dayType == 'absent') {
        await _c
            .from('attendance')
            .delete()
            .eq('owner_id', uid)
            .eq('worker_id', workerId)
            .eq('work_date', dateKey(date));
        return;
      }
      if (dayType != 'full' && dayType != 'half') {
        throw ArgumentError('Day marking must be Full, Half or Absent.');
      }
      if (otHours < 0 || otHours > 24) {
        throw ArgumentError('OT hours must be between 0 and 24.');
      }
      final shift = shiftHours ?? 8;
      final storedHours = dayType == 'full' ? shift.toDouble() : shift / 2;
      await _c.from('attendance').upsert(
        {
          'owner_id': uid,
          'worker_id': workerId,
          'work_date': dateKey(date),
          'hours': storedHours,
          'note': note,
          'day_type': dayType,
          'ot_hours': otHours,
        },
        onConflict: 'worker_id,work_date',
      );
      return;
    }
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
  static Future<List<Advance>> getAdvancesForWorker(
    String workerId, {
    bool asWorker = false,
  }) async {
    var q = _c.from('advances').select().eq('worker_id', workerId);
    if (!asWorker) q = q.eq('owner_id', uid);
    final res = await q.order('advance_date', ascending: false);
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
  static Future<List<Payment>> getPaymentsForWorker(
    String workerId, {
    bool asWorker = false,
  }) async {
    var q = _c.from('payments').select().eq('worker_id', workerId);
    if (!asWorker) q = q.eq('owner_id', uid);
    final res = await q.order('paid_at', ascending: false);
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

  /// Monthly pay for one calendar month from its attendance rows.
  /// Only rows with an explicit day_type count (see computeMonthlyPay).
  static MonthlyPay _monthlyPayForMonth(
      Worker w, Iterable<AttendanceRow> rows, int year, int month) {
    var full = 0, half = 0;
    var ot = 0.0;
    for (final a in rows) {
      if (a.workDate.year != year || a.workDate.month != month) continue;
      if (a.isFullDay) full++;
      if (a.isHalfDay) half++;
      ot += a.otHours;
    }
    return computeMonthlyPay(
      monthlySalary: w.monthlySalary ?? 0,
      shiftHours: w.shiftHours,
      daysInMonth: daysInMonth(year, month),
      fullDays: full,
      halfDays: half,
      otHours: ot,
    );
  }

  static Future<WorkerBalance> getBalance(
    Worker w, {
    bool asWorker = false,
  }) async {
    final att = await getAttendanceForWorker(w.id, asWorker: asWorker);
    final adv = await getAdvancesForWorker(w.id, asWorker: asWorker);
    final pay = await getPaymentsForWorker(w.id, asWorker: asWorker);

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

    if (w.isMonthly) {
      // MONTHLY PAY RULE, applied per calendar month and summed, so
      // attendance spanning two months uses each month's own day count
      // as the divisor. Only days after the last clear count — Clear &
      // Reset works exactly as for daily workers.
      final after = att.where((a) => afterClear(a.workDate)).toList();
      final months = <String>{};
      for (final a in after) {
        months.add('${a.workDate.year}-${a.workDate.month}');
      }
      var full = 0, half = 0;
      var ot = 0.0, gross = 0.0, hours = 0.0;
      for (final key in months) {
        final parts = key.split('-');
        final y = int.parse(parts[0]);
        final m = int.parse(parts[1]);
        final mp = _monthlyPayForMonth(w, after, y, m);
        full += mp.fullDays;
        half += mp.halfDays;
        ot += mp.otHours;
        gross += mp.gross;
      }
      for (final a in after) {
        hours += a.hours;
      }
      var advances = 0.0;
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
        fullDays: full,
        halfDays: half,
      );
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

  // ---------- Worker stats (for the worker's own profile) ----------
  /// Monthly stats: present = days with hours > 0; absent = days elapsed
  /// in the month (up to today for the current month, counted from the
  /// joining date when the worker joined mid-month) minus present.
  static Future<WorkerStats> getWorkerStats(
      Worker w, int year, int month) async {
    final att = await getAttendanceForWorker(w.id, asWorker: true);
    final adv = await getAdvancesForWorker(w.id, asWorker: true);
    final start = DateTime(year, month, 1);
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final end = DateTime(year, month, daysInMonth);
    final now = DateTime.now();

    DateTime elapsedStart = start;
    if (w.joiningDate != null &&
        w.joiningDate!.isAfter(start) &&
        !w.joiningDate!.isAfter(end)) {
      final j = w.joiningDate!;
      elapsedStart = DateTime(j.year, j.month, j.day);
    }
    DateTime elapsedEnd;
    if (year == now.year && month == now.month) {
      elapsedEnd = DateTime(now.year, now.month, now.day);
    } else if (end.isAfter(now)) {
      elapsedEnd = DateTime(now.year, now.month, now.day);
    } else {
      elapsedEnd = end;
    }
    int elapsedDays = elapsedEnd.difference(elapsedStart).inDays + 1;
    if (elapsedDays < 0) elapsedDays = 0;
    if (elapsedDays > daysInMonth) elapsedDays = daysInMonth;

    if (w.isMonthly) {
      // Monthly stats: present = full + half marked days; gross is the
      // monthly formula for this month (same no-clear-filter pattern as
      // the daily stats above — only the overall balance applies the
      // clear). Overtime is the month's manual OT hours.
      final mp = _monthlyPayForMonth(w, att, year, month);
      final present = mp.fullDays + mp.halfDays;
      double advances = 0;
      for (final a in adv) {
        if (a.advanceDate.isBefore(start) || a.advanceDate.isAfter(end)) {
          continue;
        }
        advances += a.amount;
      }
      final balance = await getBalance(w, asWorker: true);
      final absent = (elapsedDays - present).clamp(0, elapsedDays);
      return WorkerStats(
        worker: w,
        presentDays: present,
        absentDays: absent,
        overtimeHours: mp.otHours,
        grossPay: mp.gross,
        advances: advances,
        balance: balance.balance,
        lastClearDate: balance.lastClearDate,
        fullDays: mp.fullDays,
        halfDays: mp.halfDays,
      );
    }

    int present = 0;
    double ot = 0, gross = 0;
    for (final a in att) {
      if (a.workDate.isBefore(start) || a.workDate.isAfter(end)) continue;
      if (a.hours > 0) present++;
      if (a.hours > w.shiftHours) ot += a.hours - w.shiftHours;
      gross += w.payFor(a.hours);
    }
    double advances = 0;
    for (final a in adv) {
      if (a.advanceDate.isBefore(start) || a.advanceDate.isAfter(end)) {
        continue;
      }
      advances += a.amount;
    }
    final balance = await getBalance(w, asWorker: true);
    final absent = (elapsedDays - present).clamp(0, elapsedDays);
    return WorkerStats(
      worker: w,
      presentDays: present,
      absentDays: absent,
      overtimeHours: ot,
      grossPay: gross,
      advances: advances,
      balance: balance.balance,
      lastClearDate: balance.lastClearDate,
    );
  }

  /// Verify the signed-in user's current password by signing in again
  /// with it. Throws ArgumentError('Current password is incorrect.')
  /// when the credentials are rejected. Other failures (e.g. network)
  /// are rethrown as-is. The password is never logged or stored.
  static Future<void> verifyCurrentPassword(String currentPassword) async {
    final email = _c.auth.currentUser?.email;
    if (email == null || email.isEmpty) {
      throw StateError('You are not signed in.');
    }
    try {
      await _c.auth.signInWithPassword(
          email: email, password: currentPassword);
    } on AuthException catch (e) {
      if (e.message.toLowerCase().contains('invalid login credentials')) {
        throw ArgumentError('Current password is incorrect.');
      }
      rethrow;
    }
  }

  /// Change password, but only after the current password has been
  /// verified. The current password is never logged or stored.
  static Future<void> changePasswordVerified({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (newPassword.length < 6) {
      throw ArgumentError('The new password must be at least 6 characters.');
    }
    await verifyCurrentPassword(currentPassword);
    await changePassword(newPassword);
  }

  // ---------- Manager daily-hours grid ----------
  /// Months (year + month) that have any record at all — attendance,
  /// an advance, or a payment — oldest first. Used by the Download
  /// Report picker so the manager only sees months worth exporting.
  static Future<List<DateTime>> getMonthsWithData() async {
    final keys = <String>{};
    void add(String raw) {
      final d = DateTime.parse(raw);
      keys.add('${d.year}-${d.month}');
    }

    final att =
        await _c.from('attendance').select('work_date').eq('owner_id', uid);
    for (final e in (att as List)) {
      add((e as Map<String, dynamic>)['work_date'] as String);
    }
    final adv =
        await _c.from('advances').select('advance_date').eq('owner_id', uid);
    for (final e in (adv as List)) {
      add((e as Map<String, dynamic>)['advance_date'] as String);
    }
    final pay =
        await _c.from('payments').select('paid_at').eq('owner_id', uid);
    for (final e in (pay as List)) {
      add((e as Map<String, dynamic>)['paid_at'] as String);
    }
    final out = keys.map((k) {
      final p = k.split('-');
      return DateTime(int.parse(p[0]), int.parse(p[1]));
    }).toList()
      ..sort();
    return out;
  }

  /// Excel-style data for one month: every worker with hours per day.
  /// Monthly workers get day marks (F/H) instead of hours, and their
  /// gross comes from the monthly formula for that month.
  static Future<List<MonthlyGridRow>> getMonthlyGrid(
      int year, int month) async {
    final workers = await getWorkers();
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final start = DateTime(year, month, 1);
    final end = DateTime(year, month, daysInMonth);
    final rows = <MonthlyGridRow>[];
    for (final w in workers) {
      final att = await getAttendanceForWorker(w.id);
      final adv = await getAdvancesForWorker(w.id);
      final dayHours = <int, double>{};
      final dayMarks = <int, String>{};
      double hours = 0, ot = 0, gross = 0, advances = 0, otPay = 0;
      var full = 0, half = 0;
      for (final a in att) {
        if (a.workDate.isBefore(start) || a.workDate.isAfter(end)) continue;
        dayHours[a.workDate.day] = a.hours;
        hours += a.hours;
        if (w.isMonthly) {
          if (a.isFullDay) {
            full++;
            dayMarks[a.workDate.day] = 'F';
          } else if (a.isHalfDay) {
            half++;
            dayMarks[a.workDate.day] = 'H';
          }
          ot += a.otHours;
        } else {
          if (a.hours > w.shiftHours) ot += a.hours - w.shiftHours;
          gross += w.payFor(a.hours);
        }
      }
      if (w.isMonthly) {
        final mp = _monthlyPayForMonth(w, att, year, month);
        gross = mp.gross;
        otPay = mp.otPay;
      } else {
        otPay = ot * w.hourlyRate;
      }
      for (final a in adv) {
        if (a.advanceDate.isBefore(start) ||
            a.advanceDate.isAfter(end)) {
          continue;
        }
        advances += a.amount;
      }
      final balance = await getBalance(w);
      rows.add(MonthlyGridRow(
        worker: w,
        dayHours: dayHours,
        dayMarks: dayMarks,
        fullDays: full,
        halfDays: half,
        totalHours: hours,
        overtimeHours: ot,
        grossPay: gross,
        otPay: otPay,
        advances: advances,
        balance: balance.balance,
      ));
    }
    return rows;
  }

  // ---------- Worker history ----------
  static Future<Worker?> getWorkerById(String id) async {
    final row =
        await _c.from('workers').select().eq('id', id).maybeSingle();
    if (row == null) return null;
    return Worker.fromMap(row);
  }

  /// True when [d] falls inside the given month (whole days, so
  /// timestamps on the last day of the month still count).
  static bool _inMonth(DateTime d, int year, int month) {
    final start = DateTime(year, month, 1);
    final next = DateTime(year, month + 1, 1);
    return !d.isBefore(start) && d.isBefore(next);
  }

  /// One worker's advances for one month, newest first.
  static Future<List<Advance>> getWorkerAdvances(
    String workerId,
    int year,
    int month, {
    bool asWorker = false,
  }) async {
    final all = await getAdvancesForWorker(workerId, asWorker: asWorker);
    return all.where((a) => _inMonth(a.advanceDate, year, month)).toList();
  }

  /// One worker's payments (clears) for one month, newest first.
  /// Scoped by the payment date (paid_at).
  static Future<List<Payment>> getWorkerPayments(
    String workerId,
    int year,
    int month, {
    bool asWorker = false,
  }) async {
    final all = await getPaymentsForWorker(workerId, asWorker: asWorker);
    return all.where((p) => _inMonth(p.paidAt, year, month)).toList();
  }

  /// One worker's full month: attendance, advances and payments.
  static Future<WorkerMonthDetail> getWorkerMonthDetail(
    String workerId,
    int year,
    int month, {
    bool asWorker = false,
  }) async {
    final att = await getAttendanceForWorker(workerId, asWorker: asWorker);
    final adv = await getAdvancesForWorker(workerId, asWorker: asWorker);
    final pay = await getPaymentsForWorker(workerId, asWorker: asWorker);
    return WorkerMonthDetail(
      attendance:
          att.where((a) => _inMonth(a.workDate, year, month)).toList(),
      advances:
          adv.where((a) => _inMonth(a.advanceDate, year, month)).toList(),
      payments: pay.where((p) => _inMonth(p.paidAt, year, month)).toList(),
    );
  }
}
