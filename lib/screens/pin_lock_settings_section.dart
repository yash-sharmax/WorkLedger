// PIN lock controls for Settings (manager + worker share this):
// an on/off toggle and a Change PIN row. The PIN is per user, so the
// toggle only ever touches the currently logged-in account.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../pin_lock_service.dart';
import '../widgets.dart';
import 'pin_lock_screen.dart';

class PinLockSettingsSection extends StatefulWidget {
  const PinLockSettingsSection({super.key});
  @override
  State<PinLockSettingsSection> createState() =>
      _PinLockSettingsSectionState();
}

class _PinLockSettingsSectionState extends State<PinLockSettingsSection> {
  bool _enabled = false;
  bool _loading = true;
  bool _busy = false;

  String get _uid => Supabase.instance.client.auth.currentUser!.id;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final enabled = await PinLockService.isEnabled(_uid);
    if (mounted) {
      setState(() {
        _enabled = enabled;
        _loading = false;
      });
    }
  }

  Future<void> _onToggle(bool value) async {
    if (_busy) return;
    if (value) {
      // Turning on: first set a PIN. The toggle only flips if a PIN
      // was actually set (backing out leaves it off).
      final set = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => PinLockScreen(uid: _uid, mode: PinLockMode.set),
        ),
      );
      if (!mounted) return;
      if (set == true) {
        setState(() => _enabled = true);
        showMessage(context, 'PIN lock is on');
      }
      return;
    }
    // Turning off: confirm first, then delete the stored PIN.
    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Turn off PIN lock?'),
        content: const Text(
          'Your PIN will be removed. The app will open straight to '
          'your dashboard after login.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Turn off'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await PinLockService.disable(_uid);
      if (mounted) {
        setState(() => _enabled = false);
        showMessage(context, 'PIN lock is off');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changePin() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PinLockScreen(uid: _uid, mode: PinLockMode.change),
      ),
    );
    if (changed == true && mounted) {
      showMessage(context, 'PIN changed');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: CircularProgressIndicator()),
        ),
      );
    }
    return Card(
      child: Column(
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.lock),
            title: const Text('PIN lock'),
            subtitle: const Text(
              'Ask for a 4-digit PIN after login, before showing your dashboard. Off by default.',
            ),
            value: _enabled,
            onChanged: _busy ? null : _onToggle,
          ),
          if (_enabled)
            ListTile(
              leading: const Icon(Icons.password),
              title: const Text('Change PIN'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _busy ? null : _changePin,
            ),
        ],
      ),
    );
  }
}
