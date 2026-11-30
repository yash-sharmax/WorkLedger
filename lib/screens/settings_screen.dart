// Settings: default shift hours + month start day (saved to app_settings).
import 'package:flutter/material.dart';
import '../data_service.dart';
import '../models.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  AppSettings _settings = const AppSettings();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await Db.getSettings();
    if (mounted) {
      setState(() {
        _settings = s;
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    await Db.saveSettings(_settings);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Settings saved')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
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
                    onPressed: _save,
                    child: const Text('Save'),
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
            ),
    );
  }
}
