// PIN lock screen: 4-digit PIN entry with an on-screen keypad.
//
// Modes:
// - verify: enter the PIN to unlock the app after login. Wrong PIN is
//   rejected with an error. "Forgot PIN?" signs the user out and
//   clears the stored PIN, so they log in again with their password
//   (manager) or joining date (worker) and can set a new PIN.
// - set: enter a new PIN twice (used when turning the lock on).
// - change: enter the current PIN, then a new PIN twice.
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../pin_lock_service.dart';

enum PinLockMode { verify, set, change }

class PinLockScreen extends StatefulWidget {
  const PinLockScreen({
    super.key,
    required this.uid,
    required this.mode,
    this.onUnlocked,
    this.onDone,
  });

  /// Supabase user id — the PIN is stored per user.
  final String uid;

  /// verify = unlock after login; set = first PIN; change = replace PIN.
  final PinLockMode mode;

  /// Called after a correct PIN in verify mode.
  final VoidCallback? onUnlocked;

  /// Called after a PIN was set / changed (set and change modes).
  final VoidCallback? onDone;

  @override
  State<PinLockScreen> createState() => _PinLockScreenState();
}

class _PinLockScreenState extends State<PinLockScreen> {
  // change mode steps: 0 = current PIN, 1 = new PIN, 2 = confirm new.
  // set mode steps: 0 = new PIN, 1 = confirm new.
  // verify mode: only step 0.
  int _step = 0;
  String _entered = '';
  String _firstPin = '';
  String? _error;
  bool _busy = false;

  String get _title {
    if (widget.mode == PinLockMode.verify) return 'Enter your PIN';
    if (widget.mode == PinLockMode.change) {
      return _step == 0
          ? 'Enter your current PIN'
          : _step == 1
              ? 'Enter a new PIN'
              : 'Re-enter your new PIN';
    }
    return _step == 0 ? 'Set a 4-digit PIN' : 'Re-enter your PIN';
  }

  String get _hint {
    if (widget.mode == PinLockMode.verify) {
      return 'Enter the 4-digit PIN to open Staff Manager.';
    }
    if (widget.mode == PinLockMode.change && _step == 0) {
      return 'First confirm it is really you.';
    }
    return 'Choose a 4-digit PIN you will remember.';
  }

  void _onDigit(String d) {
    if (_busy || _entered.length >= 4) return;
    setState(() {
      _entered += d;
      _error = null;
    });
    if (_entered.length == 4) _submitPin(_entered);
  }

  void _onBackspace() {
    if (_busy || _entered.isEmpty) return;
    setState(() {
      _entered = _entered.substring(0, _entered.length - 1);
      _error = null;
    });
  }

  Future<void> _submitPin(String pin) async {
    setState(() => _busy = true);
    try {
      switch (widget.mode) {
        case PinLockMode.verify:
          final ok = await PinLockService.verifyPin(widget.uid, pin);
          if (!mounted) return;
          if (ok) {
            widget.onUnlocked?.call();
          } else {
            setState(() {
              _error = 'Wrong PIN. Try again.';
              _entered = '';
            });
          }
        case PinLockMode.set:
          if (_step == 0) {
            setState(() {
              _firstPin = pin;
              _entered = '';
              _step = 1;
            });
          } else {
            if (pin != _firstPin) {
              setState(() {
                _error = 'PINs do not match. Start again.';
                _entered = '';
                _firstPin = '';
                _step = 0;
              });
            } else {
              await PinLockService.setPin(widget.uid, pin);
              if (!mounted) return;
              widget.onDone?.call();
              if (mounted) Navigator.of(context).pop(true);
            }
          }
        case PinLockMode.change:
          if (_step == 0) {
            final ok = await PinLockService.verifyPin(widget.uid, pin);
            if (!mounted) return;
            if (ok) {
              setState(() {
                _entered = '';
                _step = 1;
              });
            } else {
              setState(() {
                _error = 'Wrong PIN. Try again.';
                _entered = '';
              });
            }
          } else if (_step == 1) {
            setState(() {
              _firstPin = pin;
              _entered = '';
              _step = 2;
            });
          } else {
            if (pin != _firstPin) {
              setState(() {
                _error = 'PINs do not match. Start again.';
                _entered = '';
                _firstPin = '';
                _step = 1;
              });
            } else {
              await PinLockService.setPin(widget.uid, pin);
              if (!mounted) return;
              widget.onDone?.call();
              if (mounted) Navigator.of(context).pop(true);
            }
          }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Forgot PIN: sign out and clear the stored PIN, so the user logs
  /// in again with their password / joining date and can set a new PIN.
  Future<void> _forgotPin() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Forgot your PIN?'),
        content: const Text(
          'You will be signed out and your PIN will be removed. '
          'Log in again with your password (manager) or joining date '
          '(worker), then turn PIN lock on again in Settings to set a new PIN.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Sign out & reset PIN'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await PinLockService.disable(widget.uid);
    } catch (_) {}
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: widget.mode == PinLockMode.verify
          ? null
          : AppBar(
              title: Text(widget.mode == PinLockMode.change
                  ? 'Change PIN'
                  : 'Set PIN'),
            ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock, size: 56, color: Colors.teal),
                const SizedBox(height: 12),
                Text(
                  _title,
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.bold),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  _hint,
                  style: const TextStyle(color: Colors.grey),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(4, (i) {
                    final filled = i < _entered.length;
                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 10),
                      width: 18,
                      height: 18,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: filled ? Colors.teal : Colors.transparent,
                        border: Border.all(
                          color: filled ? Colors.teal : Colors.grey,
                          width: 2,
                        ),
                      ),
                    );
                  }),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    style: const TextStyle(color: Colors.red),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 28),
                _keypad(),
                if (widget.mode == PinLockMode.verify) ...[
                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: _busy ? null : _forgotPin,
                    child: const Text('Forgot PIN?'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _keypad() {
    Widget key(String label, {VoidCallback? onTap, IconData? icon}) {
      return SizedBox(
        width: 76,
        height: 76,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(38),
            onTap: _busy ? null : onTap,
            child: Center(
              child: icon != null
                  ? Icon(icon, size: 28)
                  : Text(
                      label,
                      style: const TextStyle(fontSize: 28),
                    ),
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            key('1', onTap: () => _onDigit('1')),
            key('2', onTap: () => _onDigit('2')),
            key('3', onTap: () => _onDigit('3')),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            key('4', onTap: () => _onDigit('4')),
            key('5', onTap: () => _onDigit('5')),
            key('6', onTap: () => _onDigit('6')),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            key('7', onTap: () => _onDigit('7')),
            key('8', onTap: () => _onDigit('8')),
            key('9', onTap: () => _onDigit('9')),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox(width: 76, height: 76),
            key('0', onTap: () => _onDigit('0')),
            key('', icon: Icons.backspace_outlined, onTap: _onBackspace),
          ],
        ),
      ],
    );
  }
}
