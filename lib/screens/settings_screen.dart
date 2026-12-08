// Settings: my profile, default shift hours + month start day
// (saved to app_settings). Account actions live behind one
// "Manage Account" row — see manage_account_screen.dart.
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';
import '../widgets.dart';
import 'manage_account_screen.dart';
import 'pin_lock_settings_section.dart';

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

  @override
  void initState() {
    super.initState();
    _load();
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
                  child: ListTile(
                    leading: const Icon(Icons.manage_accounts),
                    title: const Text('Manage Account'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            const ManageAccountScreen(isManager: true),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const PinLockSettingsSection(),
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
                  'Staff Manager v3.1.0\n'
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
