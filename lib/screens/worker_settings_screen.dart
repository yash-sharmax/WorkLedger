// Worker settings: change password (current password is verified
// first) and delete account. Reached from the gear icon on My Profile.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data_service.dart';
import '../widgets.dart';

class WorkerSettingsScreen extends StatefulWidget {
  const WorkerSettingsScreen({super.key});
  @override
  State<WorkerSettingsScreen> createState() => _WorkerSettingsScreenState();
}

class _WorkerSettingsScreenState extends State<WorkerSettingsScreen> {
  final _currentPass = TextEditingController();
  final _newPass = TextEditingController();
  final _confirmPass = TextEditingController();
  bool _showCurrent = false;
  bool _showNew = false;
  bool _showConfirm = false;
  bool _changing = false;
  bool _deleting = false;

  @override
  void dispose() {
    _currentPass.dispose();
    _newPass.dispose();
    _confirmPass.dispose();
    super.dispose();
  }

  Future<void> _changePassword() async {
    if (_currentPass.text.isEmpty) {
      showMessage(context, 'Enter your current password.', isError: true);
      return;
    }
    final np = _newPass.text;
    if (np.length < 6) {
      showMessage(context, 'The new password must be at least 6 characters.',
          isError: true);
      return;
    }
    if (np != _confirmPass.text) {
      showMessage(context, 'Passwords do not match. Please try again.',
          isError: true);
      return;
    }
    setState(() => _changing = true);
    try {
      await Db.changePasswordVerified(
        currentPassword: _currentPass.text,
        newPassword: np,
      );
      _currentPass.clear();
      _newPass.clear();
      _confirmPass.clear();
      if (mounted) showMessage(context, 'Password changed');
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _changing = false);
    }
  }

  Future<void> _deleteAccount() async {
    final yes = await confirmDelete(
      context,
      title: 'Delete account?',
      message:
          'Your login will be deleted. Your work records stay with your manager.',
    );
    if (!yes) return;
    setState(() => _deleting = true);
    try {
      final ok = await Db.deleteWorkerAccount();
      if (!ok) {
        if (mounted) {
          showMessage(context,
              'Your login could not be removed. Please try again.',
              isError: true);
        }
        return;
      }
      // Login removed — sign out; the auth gate shows the login screen.
      try {
        await Supabase.instance.client.auth.signOut();
      } catch (_) {}
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Centered(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Change Password',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    const Text(
                      'Your first password is your joining date (DDMMYYYY). You can change it here.',
                      style: TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _currentPass,
                      obscureText: !_showCurrent,
                      decoration: InputDecoration(
                        labelText: 'Current password',
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.lock),
                        suffixIcon: IconButton(
                          icon: Icon(_showCurrent
                              ? Icons.visibility_off
                              : Icons.visibility),
                          onPressed: () =>
                              setState(() => _showCurrent = !_showCurrent),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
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
                          onPressed: () =>
                              setState(() => _showNew = !_showNew),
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
                          onPressed: () => setState(
                              () => _showConfirm = !_showConfirm),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _changing ? null : _changePassword,
                        child: _changing
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2))
                            : const Text('Change Password'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: Colors.red.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Delete Account',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.red)),
                    const SizedBox(height: 4),
                    const Text(
                      'Your login will be deleted. Your work records stay with your manager.',
                      style: TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: Colors.red),
                        onPressed: _deleting ? null : _deleteAccount,
                        child: _deleting
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2))
                            : const Text('Delete My Account'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
