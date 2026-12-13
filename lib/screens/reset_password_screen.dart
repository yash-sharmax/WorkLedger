// Set-new-password screen shown after the user opens a password
// reset link from their email. Supabase signs them in with a
// short-lived recovery session and fires
// AuthChangeEvent.passwordRecovery; AuthGate (main.dart) shows this
// screen instead of the normal home. On success the user is signed
// out and sent back to the login screen with a confirmation message,
// so they log in once with the new password and know it works.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../widgets.dart';

class SetNewPasswordScreen extends StatefulWidget {
  const SetNewPasswordScreen({super.key});
  @override
  State<SetNewPasswordScreen> createState() => _SetNewPasswordScreenState();
}

class _SetNewPasswordScreenState extends State<SetNewPasswordScreen> {
  final _newPass = TextEditingController();
  final _confirmPass = TextEditingController();
  bool _showNew = false;
  bool _showConfirm = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _newPass.dispose();
    _confirmPass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final np = _newPass.text;
    if (np.length < 6) {
      setState(
          () => _error = 'The new password must be at least 6 characters.');
      return;
    }
    if (np != _confirmPass.text) {
      setState(() => _error = 'Passwords do not match. Please try again.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Supabase.instance.client.auth
          .updateUser(UserAttributes(password: np));
      // Password updated. Sign out of the recovery session and show
      // the login screen with a success note (AuthNotice survives the
      // auth-state rebuild).
      AuthNotice.pendingInfo =
          'Password updated. Log in with your new password.';
      try {
        await Supabase.instance.client.auth.signOut();
      } catch (_) {
        // Even if sign-out fails, AuthGate leaves this screen once the
        // recovery flag clears; the password itself is already set.
      }
    } on AuthException catch (e) {
      if (mounted) {
        setState(() => _error =
            '${e.message} If this link has expired, go back to log in and tap "Forgot password?" to get a fresh reset email.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Could not update the password. Please check your connection and try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _backToLogin() async {
    // Leave the recovery session without changing the password.
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final email = Supabase.instance.client.auth.currentUser?.email;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_reset, size: 56, color: Colors.teal),
                const SizedBox(height: 12),
                const Text('Set new password',
                    style:
                        TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(
                  email == null
                      ? 'Choose a new password for your account.'
                      : 'Choose a new password for $email.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _newPass,
                  obscureText: !_showNew,
                  decoration: InputDecoration(
                    labelText: 'New password',
                    border: const OutlineInputBorder(),
                    prefixIcon: const Icon(Icons.lock),
                    suffixIcon: IconButton(
                      icon: Icon(_showNew
                          ? Icons.visibility_off
                          : Icons.visibility),
                      onPressed: () => setState(() => _showNew = !_showNew),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _confirmPass,
                  obscureText: !_showConfirm,
                  decoration: InputDecoration(
                    labelText: 'Confirm new password',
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
                  onSubmitted: (_) => _busy ? null : _submit(),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!,
                      style: const TextStyle(color: Colors.red),
                      textAlign: TextAlign.center),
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
                            child:
                                CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Set new password'),
                  ),
                ),
                TextButton(
                  onPressed: _busy ? null : _backToLogin,
                  child: const Text('Back to log in'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
