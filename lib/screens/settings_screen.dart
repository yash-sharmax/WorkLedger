// Settings: my profile, change password, delete account, default shift
// hours + month start day (saved to app_settings).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppSettings _settings = const AppSettings();
  UserProfile? _profile;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  final _currentPass = TextEditingController();
  final _newPass = TextEditingController();
  final _confirmPass = TextEditingController();
  bool _showCurrent = false;
  bool _showNew = false;
  bool _showConfirm = false;
  bool _changing = false;
  bool _deleting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _currentPass.dispose();
    _newPass.dispose();
    _confirmPass.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final s = await Db.getSettings();
      final p = await Db.getMyProfile();
      if (mounted) {
        setState(() {
          _settings = s;
          _profile = p;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error =
              'Could not load settings. Please check your connection and try again.';
        });
      }
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await Db.saveSettings(_settings);
      if (mounted) showMessage(context, 'Settings saved');
    } catch (e) {
      if (mounted) showMessage(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
          'This permanently deletes all your workers, attendance, advances, payments and settings. This cannot be undone.',
    );
    if (!yes) return;
    setState(() => _deleting = true);
    try {
      await Db.deleteManagerAccount();
      // All data is deleted. The login itself cannot be removed from
      // the app (this project's GoTrue refuses self-delete), so the
      // note survives the sign-out rebuild and shows on the login
      // screen — an admin must remove the login in the dashboard.
      AuthNotice.pending =
          'All your data was deleted. Your login can only be removed by an admin — please ask them to delete it from the Supabase dashboard.';
      try {
        await Supabase.instance.client.auth.signOut();
      } catch (_) {}
      if (mounted) {
        // Back to the login screen at once (AuthGate is the first
        // route; it rebuilds to the login screen and picks up the
        // notice). NOTE: do NOT pushAndRemoveUntil a bare AuthScreen
        // here — that would pop the AuthGate home route, and all
        // post-sign-in navigation depends on it.
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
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
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? ErrorView(message: _error!, onRetry: _load)
              : Centered(
                  child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('My Profile',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 8),
                        _line('Name', _profile?.name ?? '—'),
                        _line('Email', _profile?.email ?? '—'),
                        _line(
                            'Role',
                            _profile == null
                                ? '—'
                                : (_profile!.role == 'worker'
                                    ? 'Worker'
                                    : 'Manager')),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Change Password',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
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
                              onPressed: () => setState(
                                  () => _showCurrent = !_showCurrent),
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
                          'This permanently deletes all your workers, attendance, advances, payments and settings. This cannot be undone.',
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
                const SizedBox(height: 24),
                const Text('Default shift (hours)',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const Text(
                    'This shift length will be pre-filled when you add a new worker.'),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: _settings.defaultShiftHours,
                  decoration: const InputDecoration(
                      border: OutlineInputBorder()),
                  items: [6, 8, 10, 12]
                      .map((h) => DropdownMenuItem(
                          value: h, child: Text('$h hours')))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _settings = AppSettings(
                          defaultShiftHours: v,
                          monthStartDay: _settings.monthStartDay));
                    }
                  },
                ),
                const SizedBox(height: 24),
                const Text('Which date does the month start on?',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const Text(
                    'For example, if your month starts the day after Amavasya, choose that date.'),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: _settings.monthStartDay,
                  decoration: const InputDecoration(
                      border: OutlineInputBorder()),
                  items: List.generate(28, (i) => i + 1)
                      .map((d) => DropdownMenuItem(
                          value: d, child: Text('Day $d of every month')))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() => _settings = AppSettings(
                          defaultShiftHours: _settings.defaultShiftHours,
                          monthStartDay: v));
                    }
                  },
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Save'),
                  ),
                ),
                const SizedBox(height: 24),
                const Divider(),
                const Text(
                  'Work Ledger v1.0.0\n'
                  "Your data stays safe in your own account only (Supabase — every user's data is separate).",
                  style: TextStyle(color: Colors.grey),
                ),
              ],
            )),
    );
  }

  Widget _line(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(k),
            Text(v, style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
      );
}
