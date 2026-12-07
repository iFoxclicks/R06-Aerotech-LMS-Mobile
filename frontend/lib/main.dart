import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'theme/app_theme.dart';
import 'state/auth_state.dart';
import 'state/theme_provider.dart';
import 'screens/auth/landing_screen.dart';
import 'core/role.dart';
import 'services/api_client.dart';
import 'shell/portal_shell.dart';
import 'services/push_service.dart';
import 'state/crm_session.dart';
import 'screens/crm/crm_shell.dart';

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dark = await ThemeProvider.readSaved();
  // Starts Firebase (when configured) and the local notification channel. Never throws.
  await PushService.bootstrap();
  runApp(R06LmsApp(initialDark: dark));
}

class R06LmsApp extends StatelessWidget {
  final bool initialDark;
  const R06LmsApp({super.key, this.initialDark = false});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) {
          final auth = AuthState();
          // Server says the session is invalid/expired -> clear it and go back to the landing screen.
          bool handling = false;
          ApiClient.instance.onUnauthorized = () async {
            if (handling || !auth.isLoggedIn) return;
            handling = true;
            await auth.logout();
            navigatorKey.currentState?.pushAndRemoveUntil(
              MaterialPageRoute(builder: (_) => const LandingScreen()),
              (route) => false,
            );
            handling = false;
          };
          return auth;
        }),
        ChangeNotifierProvider(create: (_) => ThemeProvider(initialDark: initialDark)),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, child) {
          // Keep the static flag used by AppTheme.adapt()/adaptText() in lock-step with the active ThemeMode.
          AppTheme.isDark = themeProvider.isDarkMode;
          return MaterialApp(
            title: 'R06 Aerotech LMS',
            navigatorKey: navigatorKey,
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: themeProvider.isDarkMode ? ThemeMode.dark : ThemeMode.light,
            home: const SessionGate(),
          );
        },
      ),
    );
  }
}

/// Restores the saved session on launch: logged in -> straight to the portal, otherwise landing.
class SessionGate extends StatelessWidget {
  const SessionGate({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthState>();
    return FutureBuilder<void>(
      future: auth.ready,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final role = appRoleFromString(auth.role);
        if (auth.isLoggedIn && role != null) return PortalShell(role: role);
        // CRM staff who signed in with the CRM login (separate from the LMS session)
        return FutureBuilder<void>(
          future: CrmSession.instance.restore(),
          builder: (context, crm) {
            if (crm.connectionState != ConnectionState.done) {
              return const Scaffold(body: Center(child: CircularProgressIndicator()));
            }
            return CrmSession.instance.active ? const CrmShell() : const LandingScreen();
          },
        );
      },
    );
  }
}