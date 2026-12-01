// Manage Account: one "Manage Account" entry in Settings opens this
// screen with two options — Change Password and Delete Account — and
// each option opens its own screen. Nothing account-related is shown
// open on the Settings screen itself. Shared by manager and worker
// Settings (isManager picks the role-specific delete flow/text).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../data_service.dart';
import '../widgets.dart';

class ManageAccountScreen extends StatelessWidget {
  final bool isManager;
  const ManageAccountScreen({super.key, required this.isManager});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Manage Account')),
      body: Centered(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.lock),
                title: const Text('Change Password'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        ChangePasswordScreen(isManager: isManager),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              color: Colors.red.shade50,
              child: ListTile(
                leading: const Icon(Icons.delete_forever, color: Colors.red),
                title: const Text('Delete Account',
                    style: TextStyle(color: Colors.red)),
                trailing:
                    const Icon(Icons.chevron_right, color: Colors.red),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        DeleteAccountScreen(isManager: isManager),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Change Password on its own screen. Same form and behaviour as
/// before: current password is verified first via
/// Db.changePasswordVerified, same validation and messages.
class ChangePasswordScreen extends StatefulWidget {
  final bool isManager;
  const ChangePasswordScreen({super.key, required this.isManager});
  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _currentPass = TextEditingController();
  final _newPass = TextEditingController();
  final _confirmPass = TextEditingController();
  bool _showCurrent = false;
  bool _showNew = false;
  bool _showConfirm = false;
  bool _changing = false;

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Change Password')),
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
                    if (!widget.isManager) ...[
                      const Text(
                        'Your first password is your joining date (DDMMYYYY). You can change it here.',
                        style: TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                      const SizedBox(height: 12),
                    ],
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
                          icon: Icon(
                              _showNew ? Icons.visibility_off : Icons.visibility),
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
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : const Text('Change Password'),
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

/// Delete Account on its own screen. Role-specific warning text and
/// flow (unchanged from before): manager deletes all owned data via
/// Db.deleteManagerAccount (refuses first when workers still have
/// linked logins); worker only signs out, since the login itself can
/// only be removed by a manager/admin. Both set the AuthNotice note,
/// sign out, and pop back to the first route so AuthGate shows the
/// login screen with the notice at once.
class DeleteAccountScreen extends StatefulWidget {
  final bool isManager;
  const DeleteAccountScreen({super.key, required this.isManager});
  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  bool _deleting = false;
  // Shown after the linked-logins refusal: the manager gets a warned
  // second path that deletes the worker records too (see below).
  bool _showForceOption = false;

  String get _warning => widget.isManager
      ? 'This permanently deletes all your workers, attendance, advances, payments and settings. This cannot be undone.'
      : 'Your login can only be removed by your manager or an admin. Your work records stay with your manager.';

  String get _forceWarning =>
      'Some workers still have login accounts linked to them. Deleting anyway removes their worker records too, and their logins will be left with no data. Ask an admin to remove those logins from the Supabase dashboard afterwards. This cannot be undone.';

  Future<void> _deleteAccount({bool force = false}) async {
    final yes = await confirmDelete(
      context,
      title: force ? 'Delete everything anyway?' : 'Delete account?',
      message: force ? _forceWarning : _warning,
    );
    if (!yes) return;
    setState(() => _deleting = true);
    try {
      if (widget.isManager) {
        // force=true skips the linked-logins refusal (the escape hatch
        // for stale links: a worker whose login was already removed in
        // the dashboard still leaves auth_user_id on their row, and
        // the client cannot tell the login is gone). The manager has
        // already confirmed twice with the warning above.
        await Db.deleteManagerAccount(force: force);
        // All data is deleted. The login itself cannot be removed
        // from the app (this project's GoTrue refuses self-delete),
        // so the note survives the sign-out rebuild and shows on the
        // login screen — an admin must remove the login in the
        // dashboard.
        AuthNotice.pending =
            'All your data was deleted. Your login can only be removed by an admin — please ask them to delete it from the Supabase dashboard.';
      } else {
        // Self-delete is not supported by this project's GoTrue
        // (DELETE /auth/v1/user answers 405), so the login cannot be
        // removed from the app. Sign out and show the note on the
        // login screen; the work record stays with the manager.
        AuthNotice.pending =
            'Your login can only be removed by your manager or an admin. Your work records stay with your manager.';
      }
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
      if (mounted) {
        // Linked-logins refusal: keep the message, and offer the
        // warned "delete anyway" path below instead of leaving the
        // manager stuck (the refusal cannot tell a live login from a
        // stale one left by a dashboard deletion).
        if (widget.isManager &&
            e is ArgumentError &&
            e.message == Db.linkedLoginsRefusal) {
          setState(() => _showForceOption = true);
        }
        showMessage(context, friendlyError(e), isError: true);
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Delete Account')),
      body: Centered(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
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
                    Text(
                      _warning,
                      style:
                          const TextStyle(color: Colors.grey, fontSize: 12),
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
            if (widget.isManager && _showForceOption) ...[
              const SizedBox(height: 12),
              Card(
                color: Colors.red.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Still blocked by linked logins?',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.red)),
                      const SizedBox(height: 4),
                      Text(
                        _forceWarning,
                        style:
                            const TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                              backgroundColor: Colors.red),
                          onPressed: _deleting
                              ? null
                              : () => _deleteAccount(force: true),
                          child: _deleting
                              ? const SizedBox(
                                  height: 18,
                                  width: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2))
                              : const Text(
                                  'Delete workers and my account anyway'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
