import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../core/role.dart';
import '../../shell/portal_shell.dart';

AppRole _stringToRole(String role) {
  return AppRole.values.firstWhere(
    (r) => r.name == role,
    orElse: () => AppRole.student,
  );
}

class TwoFactorAuthScreen extends StatefulWidget {
  final String userId;
  final String role;
  const TwoFactorAuthScreen({super.key, required this.userId, required this.role});

  @override
  State<TwoFactorAuthScreen> createState() => _TwoFactorAuthScreenState();
}

class _TwoFactorAuthScreenState extends State<TwoFactorAuthScreen> {
  final List<TextEditingController> controllers = List.generate(6, (_) => TextEditingController());
  final List<FocusNode> nodes = List.generate(6, (_) => FocusNode());
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      nodes[0].requestFocus();
    });
  }

  @override
  void dispose() {
    for (var c in controllers) c.dispose();
    for (var f in nodes) f.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final code = controllers.map((c) => c.text).join();
    if (code.length != 6) {
      setState(() => error = 'Enter the full 6-digit code from your authenticator app.');
      return;
    }
    setState(() => error = null);
    final auth = context.read<AuthState>();
    try {
      await auth.verifyTwoFactor(userId: widget.userId, code: code);
      if (mounted) {
        final appRole = _stringToRole(widget.role);
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => PortalShell(role: appRole)),
          (route) => false,
        );
      }
    } catch (e) {
      setState(() => error = e.toString());
      for (var c in controllers) c.clear();
      nodes[0].requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: const Text('Verification')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.gold100,
                borderRadius: BorderRadius.circular(kRadiusMd),
              ),
              child: Icon(Icons.shield_outlined, color: AppColors.gold600, size: 26),
            ),
            const SizedBox(height: 16),
            Text('Two-Factor Verification', style: AppTheme.display(size: 20)),
            const SizedBox(height: 4),
            Text(
              'Open your authenticator app and enter the 6-digit code for R06 Aerotech.',
              style: AppTheme.body(size: 12.5, color: AppColors.ink500),
            ),
            const SizedBox(height: 28),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(6, (i) {
                return SizedBox(
                  width: 48,
                  height: 56,
                  child: TextField(
                    controller: controllers[i],
                    focusNode: nodes[i],
                    textAlign: TextAlign.center,
                    textAlignVertical: TextAlignVertical.center,
                    keyboardType: TextInputType.number,
                    maxLength: 1,
                    style: AppTheme.display(size: 22).copyWith(height: 1.2),
                    decoration: InputDecoration(
                      counterText: '',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      filled: true,
                      fillColor: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1A2030) : AppColors.surface0,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(kRadiusMd),
                        borderSide: BorderSide(color: AppTheme.adapt(AppColors.surface300)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(kRadiusMd),
                        borderSide: BorderSide(color: AppColors.gold400, width: 1.5),
                      ),
                    ),
                    onChanged: (v) {
                      if (v.isNotEmpty && i < 5) {
                        FocusScope.of(context).requestFocus(nodes[i + 1]);
                      }
                    },
                  ),
                );
              }),
            ),
            const SizedBox(height: 24),
            if (error != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.signalRed.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(kRadiusSm),
                  border: Border.all(color: AppColors.signalRed.withOpacity(0.25)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.error_outline_rounded, size: 16, color: AppColors.signalRed),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(error!, style: AppTheme.body(size: 11.5, color: AppColors.signalRed)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            AppButton(
              label: auth.isLoading ? 'Verifying...' : 'Verify & Continue',
              fullWidth: true,
              onPressed: auth.isLoading ? null : _verify,
            ),
            const SizedBox(height: 14),
            Center(
              child: Text(
                'Codes refresh every 30 seconds — use the latest one.',
                style: AppTheme.body(size: 11, color: AppColors.ink400),
              ),
            ),
          ],
        ),
      ),
    );
  }
}