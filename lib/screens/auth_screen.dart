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
// them, and they log in with mobile number + joining date. After
// sign-up the screen branches on the ACTUAL signup response: if no
// session was returned, email confirmation is required and the manager
// is told to check their inbox; if a session was returned, the account
// is ready right away.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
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

  @override
  void initState() {
    super.initState();
    // A message set before a sign-out (e.g. a wrong-role rejection, or
    // the account-deletion note) survives the auth-state rebuild here.
    _error = AuthNotice.take();
  }

  @override
  void dispose() {
    _name.dispose();
    _identifier.dispose();
    _secret.dispose();
    _confirm.dispose();
    super.dispose();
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
          data: {'display_name': name, 'role': 'manager'},
        );
        if (res.session == null) {
          if (mounted) {
            setState(() {
              _isSignup = false;
              _info =
                  'Account created! A confirmation email has been sent — please check your inbox and confirm, then log in.';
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
      await Supabase.instance.client.auth.resetPasswordForEmail(email);
      if (mounted) {
        setState(() => _info =
            'Password reset email sent. Click the link in the email, then set a new password from Change Password after signing in.');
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
                const Text('Work Ledger',
                    style:
                        TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
                const Text('Attendance + Pay, in one place',
                    style: TextStyle(color: Colors.grey)),
                const SizedBox(height: 20),
                if (_isSignup) ...[
                  Card(
                    color: Colors.teal.shade50,
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('How signing up works',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                          SizedBox(height: 6),
                          Text(
                              '1. Only managers can sign up here. Workers never sign up — your manager adds them, and they log in with their mobile number and joining date.'),
                          SizedBox(height: 4),
                          Text(
                              '2. Enter your name, email and a password (at least 6 characters).'),
                          SizedBox(height: 4),
                          Text(
                              '3. If email confirmation is on, a confirmation email will be sent — open it and confirm, then log in.'),
                          SizedBox(height: 4),
                          Text(
                              '4. If no confirmation is needed, your account is ready right away.'),
                        ],
                      ),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}
