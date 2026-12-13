// Shared UI helpers: responsive centering, error views, SnackBars,
// delete confirmations, and friendly error text. Used by every screen.
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'models.dart';

/// Caps content width on wide screens (tablets / desktops) while letting
/// it use the full width on phones. Passes bounded height through, so it
/// is safe to wrap scrollable lists in it.
class Centered extends StatelessWidget {
  final Widget child;
  const Centered({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final side = width > 800 ? (width - 800) / 2 : 0.0;
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: side),
          child: child,
        );
      },
    );
  }
}

/// Full-screen error state with a retry button, and optionally a
/// "Sign out" button (used where the session itself may be dead and
/// retrying can never succeed, e.g. the role gate after an account
/// was deleted elsewhere).
class ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onSignOut;
  const ErrorView(
      {super.key,
      required this.message,
      required this.onRetry,
      this.onSignOut});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, size: 48, color: Colors.grey),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
                if (onSignOut != null) ...[
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: onSignOut,
                    icon: const Icon(Icons.logout),
                    label: const Text('Sign out'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Holds one message across a sign-out rebuild. Signing out fires the
/// auth-state stream, which rebuilds the login screen fresh — any error
/// set on the old login state is lost. Setting [pending] before signing
/// out and reading it in the new login screen's initState (via [take])
/// makes the message survive. Used for wrong-role rejections and for
/// the "login could not be removed" note after account deletion.
class AuthNotice {
  static String? pending;
  static String? take() {
    final m = pending;
    pending = null;
    return m;
  }

  /// Same idea as [pending], but shown as a green success note
  /// (e.g. "Password updated" after a reset-link sign-out).
  static String? pendingInfo;
  static String? takeInfo() {
    final m = pendingInfo;
    pendingInfo = null;
    return m;
  }
}

/// Friendly SnackBar. Errors are red, success messages are green.
void showMessage(BuildContext context, String message,
    {bool isError = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: isError ? Colors.red.shade700 : Colors.green.shade700,
    ),
  );
}

/// Confirm dialog shown before every delete.
Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
}) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return yes == true;
}

/// Confirm dialog shown before every logout. Returns true when the
/// user confirmed. Use [confirmAndSignOut] to sign out after confirming.
Future<bool> confirmLogout(BuildContext context) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Log out?'),
      content: const Text('You will need to log in again to continue.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Log out'),
        ),
      ],
    ),
  );
  return yes == true;
}

/// Turns an exception into a short user-facing message. Validation
/// errors (ArgumentError) and user-facing errors (StateError, e.g. from
/// the Cloudinary upload) are shown as-is; everything else becomes a
/// generic message so technical details are never shown on screen.
String friendlyError(Object e) {
  if (e is ArgumentError) return e.message.toString();
  if (e is StateError) return e.message.toString();
  return 'Something went wrong. Please check your connection and try again.';
}

/// Opens the system file picker and returns the picked file's name and
/// bytes, or null when the user cancels. [extensions] limits the
/// selectable file types (for example ['jpg', 'jpeg', 'png'] for a photo,
/// or ['jpg', 'jpeg', 'png', 'pdf'] for a document). Works on web and
/// mobile: the bytes are read from the picked file.
Future<(String, Uint8List)?> pickFileBytes({
  required List<String> extensions,
}) async {
  final file = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: extensions,
  );
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  return (file.name, bytes);
}

/// A worker's avatar: their profile photo when one was uploaded, the
/// first letter of their name otherwise (also the fallback when the
/// photo fails to load).
Widget workerAvatar(Worker w, {double radius = 20}) {
  final url = w.photoUrl;
  final initial = w.name.isNotEmpty ? w.name[0].toUpperCase() : '?';
  if (url == null || url.isEmpty) {
    return CircleAvatar(radius: radius, child: Text(initial));
  }
  return ClipOval(
    child: Image.network(
      url,
      width: radius * 2,
      height: radius * 2,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) =>
          CircleAvatar(radius: radius, child: Text(initial)),
    ),
  );
}
