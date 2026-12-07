import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/role.dart';
import '../../services/api_client.dart';
import '../../shell/portal_shell.dart';
import '../../state/auth_state.dart';
import '../auth/landing_screen.dart';

/// Bottom sheet listing the portals this person holds. Same rules as the web RoleSwitcher:
/// master/director need a 6-digit authenticator code unless this session already passed 2FA.
Future<void> showRoleSwitcher(BuildContext context) async {
  final auth = context.read<AuthState>();
  final picked = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final r in auth.roles)
            Builder(builder: (_) {
              final appRole = appRoleFromString(r);
              final active = r == auth.role;
              final needsCode = (r == 'master' || r == 'director') && !auth.hasMfa;
              return ListTile(
                leading: Icon(appRole?.icon ?? Icons.person, color: appRole?.color),
                title: Text(appRole?.label ?? r),
                subtitle: needsCode && !active ? const Text('Asks for 2FA code') : null,
                trailing: active ? const Icon(Icons.check_rounded) : null,
                enabled: !active,
                onTap: active ? null : () => Navigator.pop(ctx, r),
              );
            }),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  await _switchTo(context, picked);
}

Future<void> _switchTo(BuildContext context, String role, {String? code}) async {
  final auth = context.read<AuthState>();
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);

  try {
    await auth.switchRole(role, code: code);
    final appRole = appRoleFromString(role);
    if (appRole == null) return;
    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => PortalShell(role: appRole)),
      (route) => false,
    );
  } on ApiException catch (e) {
    final needs2FA = e.data?['requires2FA'] == true;
    if (needs2FA && (e.status == 403 || e.status == 401)) {
      if (!context.mounted) return;
      final entered = await _askCode(
        context,
        appRoleFromString(role)?.label ?? role,
        error: e.status == 401 ? 'Invalid or expired code. Try again.' : null,
      );
      if (entered != null && context.mounted) {
        await _switchTo(context, role, code: entered);
      }
    } else if (e.status == 409 && e.data?['requires2FASetup'] == true) {
      // Same as web: that portal needs 2FA set up first, which happens at sign-in.
      await auth.logout();
      navigator.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LandingScreen()),
        (route) => false,
      );
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } else {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.toString())));
  }
}

Future<String?> _askCode(BuildContext context, String portal, {String? error}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text("Confirm it's you"),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Enter the 6-digit code from your authenticator app to open $portal.'),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 6,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 24, letterSpacing: 8),
            decoration: InputDecoration(hintText: '000000', counterText: '', errorText: error),
            onSubmitted: (v) {
              if (v.length == 6) Navigator.pop(ctx, v);
            },
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final v = controller.text.trim();
            if (v.length == 6) Navigator.pop(ctx, v);
          },
          child: const Text('Open portal'),
        ),
      ],
    ),
  );
}