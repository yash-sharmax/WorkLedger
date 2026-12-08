// Staff Manager — daily-wage attendance + salary app (Flutter + Supabase).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'data_service.dart';
import 'supabase_config.dart';
import 'widgets.dart';
import 'screens/auth_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/hajiri_screen.dart';
import 'screens/pin_lock_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/workers_screen.dart';
import 'screens/payments_screen.dart';
import 'screens/report_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/worker_home_screen.dart';
import 'pin_lock_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.anonKey,
  );
  runApp(const HajiriPagarApp());
}

class HajiriPagarApp extends StatelessWidget {
  const HajiriPagarApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Staff Manager',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<AuthState>(
      stream: Supabase.instance.client.auth.onAuthStateChange,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off,
                        size: 48, color: Colors.grey),
                    const SizedBox(height: 12),
                    const Text(
                      'Could not connect. Please check your internet and reopen the app.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        final session = snapshot.data?.session ??
            Supabase.instance.client.auth.currentSession;
        if (session == null) return const AuthScreen();
        return const RoleGate();
      },
    );
  }
}

/// After sign-in: link the account to its role, then show the right home.
/// Managers get the 5-tab shell; workers get their own profile screen.
class RoleGate extends StatefulWidget {
  const RoleGate({super.key});
  @override
  State<RoleGate> createState() => _RoleGateState();
}

class _RoleGateState extends State<RoleGate> {
  String? _role;
  String? _error;
  bool _done = false;
  // PIN lock (opt-in, per user): when the user turned it on, the app
  // asks for the PIN after login, before showing any home screen.
  bool _pinRequired = false;
  bool _pinUnlocked = false;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  Future<void> _resolve() async {
    setState(() {
      _error = null;
      _done = false;
      _pinRequired = false;
      _pinUnlocked = false;
    });
    try {
      final role = await Db.linkWorkerAccount();
      final uid = Supabase.instance.client.auth.currentUser?.id;
      final pinRequired =
          uid != null && await PinLockService.isEnabled(uid);
      if (mounted) {
        setState(() {
          _role = role;
          _pinRequired = pinRequired;
          _done = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error =
              'Could not load your account. Please check your connection and try again.';
          _done = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_done) {
      return const Scaffold(
          body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null) {
      return Scaffold(
          body: ErrorView(
        message: _error!,
        onRetry: _resolve,
        // The session may be dead (e.g. the account was deleted
        // elsewhere), so retrying can never succeed — offer a way
        // back to the login screen.
        onSignOut: () async {
          try {
            await Supabase.instance.client.auth.signOut();
          } catch (_) {}
        },
      ));
    }
    if (_pinRequired && !_pinUnlocked) {
      final uid = Supabase.instance.client.auth.currentUser!.id;
      return PinLockScreen(
        uid: uid,
        mode: PinLockMode.verify,
        onUnlocked: () {
          if (mounted) setState(() => _pinUnlocked = true);
        },
      );
    }
    if (_role == 'worker') return const WorkerHomeScreen();
    return const HomeShell();
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  // Bumped for a tab whenever it is selected, so the tab reloads its data
  // instead of showing stale data (IndexedStack keeps screens alive, so
  // initState only runs once per screen).
  final List<int> _refreshTokens = [0, 0, 0, 0, 0];

  List<Widget> get _pages => [
        DashboardScreen(refreshToken: _refreshTokens[0]),
        HajiriScreen(refreshToken: _refreshTokens[1]),
        WorkersScreen(refreshToken: _refreshTokens[2]),
        PaymentsScreen(refreshToken: _refreshTokens[3]),
        ReportScreen(refreshToken: _refreshTokens[4]),
      ];

  static const _titles = [
    'Dashboard',
    "Today's Attendance",
    'Workers',
    'Pay / Clear',
    'Monthly Report',
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_index]),
        actions: [
          IconButton(
            icon: const Icon(Icons.person),
            tooltip: 'My Profile',
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ProfileScreen()),
              );
              // The manager may have renamed themself: reload the
              // Dashboard so the greeting shows the new name at once
              // instead of keeping the old one until a full reload.
              if (mounted) {
                setState(() => _refreshTokens[0]++);
              }
            },
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Logout',
            onPressed: () async {
              if (!await confirmLogout(context)) return;
              try {
                await Supabase.instance.client.auth.signOut();
              } catch (_) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                          'Could not log out. Please check your connection and try again.'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              }
            },
          ),
        ],
      ),
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          _index = i;
          // Reload the selected tab's data (also refreshes when the
          // already-selected tab is tapped again).
          _refreshTokens[i]++;
        }),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.dashboard), label: 'Dashboard'),
          NavigationDestination(
              icon: Icon(Icons.access_time), label: 'Attendance'),
          NavigationDestination(icon: Icon(Icons.people), label: 'Workers'),
          NavigationDestination(
              icon: Icon(Icons.payments), label: 'Pay'),
          NavigationDestination(
              icon: Icon(Icons.receipt_long), label: 'Report'),
        ],
      ),
    );
  }
}
