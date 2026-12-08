// Worker settings: account actions live behind one "Manage
// Account" row — see manage_account_screen.dart. Reached from the
// gear icon on My Profile.
import 'package:flutter/material.dart';
import '../widgets.dart';
import 'manage_account_screen.dart';
import 'pin_lock_settings_section.dart';

class WorkerSettingsScreen extends StatelessWidget {
  const WorkerSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Centered(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.manage_accounts),
                title: const Text('Manage Account'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        const ManageAccountScreen(isManager: false),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const PinLockSettingsSection(),
          ],
        ),
      ),
    );
  }
}
