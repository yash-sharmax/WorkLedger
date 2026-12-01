// Shared UI helpers: responsive centering, error views, SnackBars,
// delete confirmations, and friendly error text. Used by every screen.
import 'package:flutter/material.dart';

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

/// Turns an exception into a short user-facing message. Validation errors
/// (ArgumentError) are shown as-is; everything else becomes a generic
/// message so technical details are never shown on screen.
String friendlyError(Object e) {
  if (e is ArgumentError) return e.message.toString();
  return 'Something went wrong. Please check your connection and try again.';
}
