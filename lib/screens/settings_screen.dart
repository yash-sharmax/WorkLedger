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
          const SnackBar(content: Text('Settings save ho gayi')));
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
                const Text('Default shift (ghante)',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const Text(
                    'Naya worker add karte time yahi shift hours pehle se bhara hoga.'),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: _settings.defaultShiftHours,
                  decoration: const InputDecoration(
                      border: OutlineInputBorder()),
                  items: [6, 8, 10, 12]
                      .map((h) => DropdownMenuItem(
                          value: h, child: Text('$h ghante')))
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
                const Text('Mahina kis date se shuru hota hai',
                    style:
                        TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const Text(
                    'Jaise Amavasya ke agle din se mahina shuru hota hai to wahi date chuno.'),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: _settings.monthStartDay,
                  decoration: const InputDecoration(
                      border: OutlineInputBorder()),
                  items: List.generate(28, (i) => i + 1)
                      .map((d) => DropdownMenuItem(
                          value: d, child: Text('Har mahine ki $d tareekh')))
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
                    child: const Text('Save Karo'),
                  ),
                ),
                const SizedBox(height: 24),
                const Divider(),
                const Text(
                  'Work Ledger v1.0.0\n'
                  'Data sirf aapke account me safe hai (Supabase, har user ka data alag).',
                  style: TextStyle(color: Colors.grey),
                ),
              ],
            ),
    );
  }
}
