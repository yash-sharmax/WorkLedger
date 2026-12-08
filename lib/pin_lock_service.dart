// PIN lock: optional 4-digit app lock, per logged-in user.
//
// - Stored ONLY on this device, never in Supabase: the PIN itself is
//   never saved — only a salted SHA-256 hash of it, inside encrypted
//   secure storage (Keychain / Keystore, localStorage on web).
// - Each user (manager or worker) has their own setting, keyed by
//   their Supabase user id, so two accounts on one device do not
//   share a PIN.
// - Default OFF. Turning it on asks for a PIN the first time.
// - Forgot PIN: the lock screen signs the user out and clears the
//   stored PIN, so logging in again with the account password /
//   joining date lets them turn the lock on again with a new PIN.
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PinLockService {
  static const _storage = FlutterSecureStorage();

  static String _enabledKey(String uid) => 'pin_enabled_$uid';
  static String _saltKey(String uid) => 'pin_salt_$uid';
  static String _hashKey(String uid) => 'pin_hash_$uid';

  /// True when this user turned the lock on AND a PIN is stored.
  static Future<bool> isEnabled(String uid) async {
    final enabled = await _storage.read(key: _enabledKey(uid));
    if (enabled != '1') return false;
    final hash = await _storage.read(key: _hashKey(uid));
    return hash != null && hash.isNotEmpty;
  }

  /// True when the typed PIN matches the stored hash.
  static Future<bool> verifyPin(String uid, String pin) async {
    final salt = await _storage.read(key: _saltKey(uid));
    final storedHash = await _storage.read(key: _hashKey(uid));
    if (salt == null || storedHash == null) return false;
    return _hash(pin, salt) == storedHash;
  }

  /// Stores a new PIN (salted hash) and turns the lock on.
  static Future<void> setPin(String uid, String pin) async {
    final salt = _newSalt();
    await _storage.write(key: _saltKey(uid), value: salt);
    await _storage.write(key: _hashKey(uid), value: _hash(pin, salt));
    await _storage.write(key: _enabledKey(uid), value: '1');
  }

  /// Turns the lock off and deletes the stored PIN completely.
  static Future<void> disable(String uid) async {
    await _storage.delete(key: _enabledKey(uid));
    await _storage.delete(key: _saltKey(uid));
    await _storage.delete(key: _hashKey(uid));
  }

  static String _hash(String pin, String salt) =>
      sha256.convert(utf8.encode('$salt:$pin')).toString();

  static String _newSalt() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    return base64Url.encode(bytes);
  }
}
