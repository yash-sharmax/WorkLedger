// Login / sign-up screen.
//
// Login has no role selector: one identifier field + one secret field.
//   - Email + password → manager OR worker sign-in (Supabase
//     email + password; the actual role is resolved after sign-in).
//   - Mobile number + joining date (DDMMYYYY) → worker sign-in. The
//     mobile + date are checked by the verify_worker_login function,
//     which returns the worker's login email only on an exact match;
//     the app then signs in with that email + the joining date.
// Sign-up is manager-only: workers never sign up — the manager adds
// them, and they log in with mobile number + joining date.
//
// VERIFY FLOW (manager sign-up only — never for workers): after Create
// account, the screen branches on the ACTUAL signup response. If no
// session was returned, confirmation is required and the screen turns
// into a dedicated "Verify your email" state: the manager is told to
// open the link, plus an "Email not received?" option with the
// spam-folder hint and a Resend button (Supabase resend, 30s cooldown
// so it cannot be spam-clicked). If a session was returned, the
// account is ready right away. The same resend help is also reachable
// from the login screen ("Didn't receive the confirmation email?").
import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data_service.dart';
import '../models.dart';
import '../supabase_config.dart';
import '../widgets.dart';

class AuthScreen extends StatefulWidget {
  /// Shown once at the top of the form, e.g. when an email link
  /// (reset/confirmation) could not be used. Null = no message.
  final String? initialError;
  const AuthScreen({super.key, this.initialError});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _name = TextEditingController();
  final _identifier = TextEditingController();
  final _secret = TextEditingController();
  final _confirm = TextEditingController();
  bool _isSignup = false;
  bool _busy = false;
  bool _showSecret = false;
  bool _showConfirm = false;
  String? _error;
  String? _info;
  // Set when the manager's sign-up needs email confirmation: the
  // screen switches to the dedicated "Verify your email" state for
  // this email. Null = the normal login / sign-up form.
  String? _verifyEmail;
  // "Email not received?" help shown on the verify state.
  bool _showResendHelp = false;
  bool _resendBusy = false;
  String? _resendMsg;
  int _resendCooldown = 0;
  Timer? _resendTimer;

  @override
  void initState() {
    super.initState();
    // A message set before a sign-out (e.g. a wrong-role rejection, or
    // the account-deletion note) survives the auth-state rebuild here.
    _error = AuthNotice.take() ?? widget.initialError;
    _info = AuthNotice.takeInfo();
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _name.dispose();
    _identifier.dispose();
    _secret.dispose();
    _confirm.dispose();
    super.dispose();
  }

  // 30-second cooldown after a resend, so the button cannot be
  // spam-clicked. The label shows the remaining seconds.
  void _startResendCooldown() {
    _resendTimer?.cancel();
    setState(() => _resendCooldown = 30);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_resendCooldown <= 1) {
        t.cancel();
        setState(() => _resendCooldown = 0);
      } else {
        setState(() => _resendCooldown--);
      }
    });
  }

  /// Ask Supabase to send the sign-up confirmation email again.
  /// Returns null on success, the error text on failure. Used by both
  /// the verify state and the login screen's resend dialog.
  Future<String?> _resendConfirmation(String email) async {
    try {
      await Supabase.instance.client.auth.resend(
        type: OtpType.signup,
        email: email.trim(),
        emailRedirectTo: kIsWeb ? SupabaseConfig.authRedirectUrl : null,
      );
      return null;
    } on AuthException catch (e) {
      return e.message;
    } catch (_) {
      return 'Could not send the email. Check your connection and try again.';
    }
  }

  Future<void> _sendResendFromVerify() async {
    final email = _verifyEmail;
    if (email == null || _resendBusy || _resendCooldown > 0) return;
    setState(() {
      _resendBusy = true;
      _resendMsg = null;
    });
    final err = await _resendConfirmation(email);
    if (!mounted) return;
    setState(() {
      _resendBusy = false;
      _resendMsg = err ??
          'Confirmation email sent again. Check your inbox (and Spam folder).';
    });
    if (err == null) _startResendCooldown();
  }

  /// Login-screen resend dialog: asks for the email (prefilled with
  /// the typed identifier when it is an email) and shows the same
  /// spam-check hint + Resend button as the verify state.
  Future<void> _showResendDialog() async {
    final emailCtrl = TextEditingController(
      text: _identifier.text.contains('@') ? _identifier.text.trim() : '',
    );
    bool busy = false;
    String? msg;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text("Didn't receive the confirmation email?"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  hintText: 'The email you signed up with',
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Check your Spam / Junk folder — the email sometimes lands there.',
                style: TextStyle(fontSize: 13),
              ),
              if (msg != null) ...[
                const SizedBox(height: 10),
                Text(msg!, style: const TextStyle(fontSize: 13)),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      final email = emailCtrl.text.trim();
                      if (email.isEmpty || !email.contains('@')) {
                        setDialog(() =>
                            msg = 'Enter the email you signed up with.');
                        return;
                      }
                      setDialog(() {
                        busy = true;
                        msg = null;
                      });
                      final err = await _resendConfirmation(email);
                      if (!ctx.mounted) return;
                      setDialog(() {
                        busy = false;
                        msg = err ??
                            'Confirmation email sent again. Check your inbox (and Spam folder).';
                      });
                    },
              child: const Text('Resend email'),
            ),
          ],
        ),
      ),
    );
    emailCtrl.dispose();
  }

  /// True when the typed identifier is a 10-digit Indian mobile number.
  bool get _isMobileLogin =>
      isValidIndianMobile(_identifier.text.trim());

  Future<void> _submit() async {
    final name = _name.text.trim();
    final identifier = _identifier.text.trim();
    final secret = _secret.text;
    if (_isSignup && name.length < 2) {
      setState(() => _error = 'Please enter your full name.');
      return;
    }
    if (identifier.isEmpty) {
      setState(
          () => _error = 'Enter your email address or mobile number.');
      return;
    }
    if (_isSignup) {
      if (!identifier.contains('@')) {
        setState(() => _error = 'Enter a valid email address.');
        return;
      }
      if (secret.length < 6) {
        setState(
            () => _error = 'The password must be at least 6 characters.');
        return;
      }
      if (secret != _confirm.text) {
        setState(() => _error = 'Passwords do not match. Please try again.');
        return;
      }
    } else if (_isMobileLogin) {
      if (secret.replaceAll(RegExp(r'\D'), '').length != 8) {
        setState(() => _error =
            'Enter your joining date as DDMMYYYY (for example 01122026).');
        return;
      }
    } else {
      if (!identifier.contains('@')) {
        setState(() => _error = 'Enter a valid email address.');
        return;
      }
      if (secret.length < 6) {
        setState(
            () => _error = 'The password must be at least 6 characters.');
        return;
      }
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final auth = Supabase.instance.client.auth;
      if (_isSignup) {
        // Manager-only sign-up. Branch on the ACTUAL response: a
        // session means the account is ready right away (email
        // confirmation is off); no session means a confirmation email
        // was sent and the manager must confirm first.
        final res = await auth.signUp(
          email: identifier,
          password: secret,
          emailRedirectTo: kIsWeb ? SupabaseConfig.authRedirectUrl : null,
          data: {'display_name': name, 'role': 'manager'},
        );
        if (res.session == null) {
          // No session = confirmation required. Switch to the
          // dedicated "Verify your email" state; the account is NOT
          // ready yet. (Session present = ready right away.)
          if (mounted) {
            setState(() {
              _verifyEmail = identifier;
              _showResendHelp = false;
              _resendMsg = null;
              _resendCooldown = 0;
            });
          }
          return;
        }
        // Signed in right away: link the account (manager role).
        await Db.linkWorkerAccount(displayName: name);
        return;
      }
      if (_isMobileLogin) {
        // Worker login: verify mobile + joining date, then sign in
        // with the returned login email. Any failure shows the same
        // generic message, so nothing about the account is leaked.
        const generic = 'Worker not found. Invalid credentials.';
        final loginEmail = await Db.verifyWorkerLogin(
          mobile: identifier,
          joiningDate: secret,
        );
        if (loginEmail == null) {
          if (mounted) setState(() => _error = generic);
          return;
        }
        try {
          await auth.signInWithPassword(
              email: loginEmail, password: secret);
        } on AuthException {
          if (mounted) setState(() => _error = generic);
          return;
        }
        await Db.linkWorkerAccount();
      } else {
        await auth.signInWithPassword(email: identifier, password: secret);
        // Resolve the ACTUAL role (manager or worker) and let the
        // role gate show the right home.
        await Db.linkWorkerAccount();
      }
    } on AuthException catch (e) {
      final msg = e.message;
      if (_isSignup && msg.toLowerCase().contains('already registered')) {
        setState(() => _error =
            'An account with this email already exists. Please log in instead.');
      } else {
        setState(() => _error = msg);
      }
    } catch (e) {
      setState(() => _error = 'Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgotPassword() async {
    final emailCtrl = TextEditingController(text: _identifier.text.trim());
    final email = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Reset password'),
        content: TextField(
          controller: emailCtrl,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.email),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, emailCtrl.text.trim()),
            child: const Text('Send reset email'),
          ),
        ],
      ),
    );
    if (email == null) return;
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await Supabase.instance.client.auth.resetPasswordForEmail(
        email,
        redirectTo: kIsWeb ? SupabaseConfig.authRedirectUrl : null,
      );
      if (mounted) {
        setState(() => _info =
            'Password reset email sent. Open the link in the email in this same browser, then set your new password.');
      }
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Something went wrong. Please check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toggleMode() {
    setState(() {
      _isSignup = !_isSignup;
      _error = null;
      _info = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = _isMobileLogin && !_isSignup;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.asset('assets/app-icon.png',
                      width: 72, height: 72),
                ),
                const SizedBox(height: 12),
                const Text('Staff Manager',
                    style:
                        TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
                const Text('Attendance + Pay, in one place',
                    style: TextStyle(color: Colors.grey)),
                const SizedBox(height: 20),
                if (_verifyEmail != null) ..._verifyWidgets(),
                if (_verifyEmail == null) ...[
                if (_isSignup) ...[
                  Card(
                    color: Colors.teal.shade50,
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                          'Only managers sign up here. Workers never sign up — your manager adds them, and they log in with their mobile number and joining date.'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Full name',
                      border: OutlineInputBorder(),
                      prefixIcon: Icon(Icons.person),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: _identifier,
                  keyboardType: _isSignup
                      ? TextInputType.emailAddress
                      : TextInputType.text,
                  decoration: const InputDecoration(
                    labelText: 'Email or mobile number',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.person),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _secret,
                  obscureText: isMobile ? false : !_showSecret,
                  keyboardType:
                      isMobile ? TextInputType.number : TextInputType.text,
                  inputFormatters: isMobile
                      ? [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(8),
                        ]
                      : null,
                  decoration: InputDecoration(
                    labelText: isMobile
                        ? 'Joining date (DDMMYYYY)'
                        : 'Password',
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.lock),
                    suffixIcon: isMobile
                        ? null
                        : IconButton(
                            icon: Icon(_showSecret
                                ? Icons.visibility_off
                                : Icons.visibility),
                            onPressed: () => setState(
                                () => _showSecret = !_showSecret),
                          ),
                  ),
                  onSubmitted: (_) => _submit(),
                ),
                if (isMobile)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Workers log in with their mobile number and joining date (for example 01122026).',
                      style: TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                  ),
                if (_isSignup) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _confirm,
                    obscureText: !_showConfirm,
                    decoration: InputDecoration(
                      labelText: 'Confirm password',
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        icon: Icon(_showConfirm
                            ? Icons.visibility_off
                            : Icons.visibility),
                        onPressed: () =>
                            setState(() => _showConfirm = !_showConfirm),
                      ),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.red)),
                ],
                if (_info != null) ...[
                  const SizedBox(height: 12),
                  Text(_info!, style: const TextStyle(color: Colors.green)),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(_isSignup ? 'Create Account' : 'Log In'),
                  ),
                ),
                TextButton(
                  onPressed: _toggleMode,
                  child: Text(_isSignup
                      ? 'Already have an account? Log in'
                      : 'Create a new account'),
                ),
                if (!_isSignup)
                  TextButton(
                    onPressed: _busy ? null : _forgotPassword,
                    child: const Text('Forgot password?'),
                  ),
                if (!_isSignup)
                  TextButton(
                    onPressed: _busy ? null : _showResendDialog,
                    child: const Text(
                        "Didn't receive the confirmation email?"),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// The dedicated "Verify your email" state: replaces the whole form
  /// after a sign-up that needs confirmation.
  List<Widget> _verifyWidgets() {
    final email = _verifyEmail ?? '';
    return [
      const Icon(Icons.mark_email_read, size: 56, color: Colors.teal),
      const SizedBox(height: 12),
      const Text('Verify your email',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      Text(
        'We sent a confirmation link to $email. Open the email and tap the link to confirm your account, then log in.',
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 16),
      TextButton(
        onPressed: () => setState(() => _showResendHelp = !_showResendHelp),
        child: const Text('Email not received?'),
      ),
      if (_showResendHelp) ...[
        const Text(
          'Check your Spam / Junk folder — the email sometimes lands there.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: (_resendBusy || _resendCooldown > 0)
                ? null
                : _sendResendFromVerify,
            child: _resendBusy
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : Text(_resendCooldown > 0
                    ? 'Resend email ($_resendCooldown s)'
                    : 'Resend email'),
          ),
        ),
      ],
      if (_resendMsg != null) ...[
        const SizedBox(height: 12),
        Text(_resendMsg!, textAlign: TextAlign.center),
      ],
      const SizedBox(height: 8),
      TextButton(
        onPressed: () {
          setState(() {
            _verifyEmail = null;
            _isSignup = false;
            _resendMsg = null;
            _showResendHelp = false;
            _secret.clear();
            _confirm.clear();
          });
        },
        child: const Text('Back to log in'),
      ),
    ];
  }
}
