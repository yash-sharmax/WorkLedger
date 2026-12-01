// Login / sign-up screen (Supabase email + password).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data_service.dart';
import '../widgets.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});
  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  bool _isSignup = false;
  bool _busy = false;
  bool _showPass = false;
  bool _showConfirm = false;
  String _selectedRole = 'manager';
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
    _email.dispose();
    _pass.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _signOutQuietly() async {
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (_) {}
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    final email = _email.text.trim();
    final pass = _pass.text;
    if (_isSignup && name.length < 2) {
      setState(() => _error = 'Please enter your full name.');
      return;
    }
    if (email.isEmpty || !email.contains('@')) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    if (pass.length < 6) {
      setState(() => _error = 'The password must be at least 6 characters.');
      return;
    }
    if (_isSignup && pass != _confirm.text) {
      setState(() => _error = 'Passwords do not match. Please try again.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final auth = Supabase.instance.client.auth;
      if (_isSignup) {
        await auth.signUp(
          email: email,
          password: pass,
          data: {'display_name': name, 'role': _selectedRole},
        );
        if (auth.currentUser == null) {
          // Email confirmation is required before the first sign-in.
          if (mounted) {
            setState(() {
              _isSignup = false;
              _info =
                  'Account created! Please check your email to confirm your account, then log in.';
            });
          }
          return;
        }
        // Signed in right away: link the account and enforce the role.
        final role = await Db.linkWorkerAccount(displayName: name);
        if (_selectedRole == 'worker' && role != 'worker') {
          // Set the notice BEFORE signing out: sign-out rebuilds the
          // login screen fresh, so an error set on this state is lost.
          AuthNotice.pending =
              'No worker record found for this email. Ask your manager to add you first.';
          await _signOutQuietly();
          if (mounted) {
            setState(() => _error =
                'No worker record found for this email. Ask your manager to add you first.');
          }
          return;
        }
      } else {
        await auth.signInWithPassword(email: email, password: pass);
        // Resolve the ACTUAL role and enforce the selection.
        final role = await Db.linkWorkerAccount();
        if (_selectedRole == 'worker' && role != 'worker') {
          // Set the notice BEFORE signing out: sign-out rebuilds the
          // login screen fresh, so an error set on this state is lost.
          AuthNotice.pending =
              'This email is not registered as a worker. Ask your manager to add you, or log in as a Manager.';
          await _signOutQuietly();
          if (mounted) {
            setState(() => _error =
                'This email is not registered as a worker. Ask your manager to add you, or log in as a Manager.');
          }
          return;
        }
        if (_selectedRole == 'manager' && role == 'worker') {
          // Set the notice BEFORE signing out: sign-out rebuilds the
          // login screen fresh, so an error set on this state is lost.
          AuthNotice.pending =
              'This account is a worker account. Select Worker to log in.';
          await _signOutQuietly();
          if (mounted) {
            setState(() => _error =
                'This account is a worker account. Select Worker to log in.');
          }
          return;
        }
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
    final emailCtrl = TextEditingController(text: _email.text.trim());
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
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.account_balance_wallet,
                    size: 64, color: Colors.teal),
                const SizedBox(height: 12),
                const Text('Work Ledger',
                    style:
                        TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
                const Text('Attendance + Pay, in one place',
                    style: TextStyle(color: Colors.grey)),
                const SizedBox(height: 20),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('I am a:',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                          value: 'manager', label: Text('Manager')),
                      ButtonSegment(value: 'worker', label: Text('Worker')),
                    ],
                    selected: {_selectedRole},
                    onSelectionChanged: (s) =>
                        setState(() => _selectedRole = s.first),
                  ),
                ),
                const SizedBox(height: 16),
                if (_isSignup) ...[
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
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                    prefixIcon: Icon(Icons.email),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pass,
                  obscureText: !_showPass,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.lock),
                    suffixIcon: IconButton(
                      icon: Icon(
                          _showPass ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _showPass = !_showPass),
                    ),
                  ),
                  onSubmitted: (_) => _submit(),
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
