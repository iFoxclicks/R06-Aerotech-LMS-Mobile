import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

class TwoFactorSetupScreen extends StatefulWidget {
  final String userId;
  final String role;
  const TwoFactorSetupScreen({super.key, required this.userId, required this.role});

  @override
  State<TwoFactorSetupScreen> createState() => _TwoFactorSetupScreenState();
}

class _TwoFactorSetupScreenState extends State<TwoFactorSetupScreen> {
  String? qrCode;
  String? secret;
  bool loading = true;
  String? error;

  final List<TextEditingController> controllers = List.generate(6, (_) => TextEditingController());
  final List<FocusNode> nodes = List.generate(6, (_) => FocusNode());

  @override
  void initState() {
    super.initState();
    _generateSetup();
  }

  @override
  void dispose() {
    for (var c in controllers) c.dispose();
    for (var f in nodes) f.dispose();
    super.dispose();
  }

  Future<void> _generateSetup() async {
    final auth = context.read<AuthState>();
    try {
      final result = await auth.generate2FASetup(userId: widget.userId);
      setState(() {
        qrCode = result['qrCode'];
        secret = result['secret'];
        loading = false;
      });
    } catch (e) {
      setState(() {
        error = 'Could not start 2FA setup. Please try signing in again.';
        loading = false;
      });
    }
  }

  Future<void> _verifySetup() async {
    final code = controllers.map((c) => c.text).join();
    if (code.length != 6) {
      setState(() => error = 'Enter the full 6-digit code from your authenticator app.');
      return;
    }
    setState(() => error = null);
    final auth = context.read<AuthState>();
    try {
      await auth.verifyTwoFactorSetup(
        userId: widget.userId,
        code: code,
        secret: secret!,
      );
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

  void _copySecret() {
    if (secret != null) {
      Clipboard.setData(ClipboardData(text: secret!));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Secret key copied to clipboard')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: const Text('Set Up 2FA')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: AppColors.navy950,
                    borderRadius: BorderRadius.circular(kRadiusMd),
                  ),
                  child: Icon(Icons.shield_outlined, color: Colors.white, size: 26),
                ),
                const SizedBox(height: 16),
                Text('Scan with authenticator app', style: AppTheme.display(size: 20)),
                const SizedBox(height: 4),
                Text(
                  'Install Google Authenticator, Authy, or any TOTP app, then scan this QR code.',
                  style: AppTheme.body(size: 12.5, color: AppColors.ink500),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),

                if (loading) ...[
                  const CircularProgressIndicator(),
                ] else if (error != null) ...[
                  Text(error!, style: AppTheme.body(color: AppColors.signalRed)),
                ] else if (qrCode != null) ...[
                  // NOTE: backend already returns a rendered PNG data URL
                  // (data:image/png;base64,...) via QRCode.toDataURL(), so
                  // we just decode + display it as an image. Do NOT pass
                  // this string into QrImageView — it will try to
                  // re-encode the whole data URL as QR data and throw
                  // QrInputTooLongException.
                  ClipRRect(
                    borderRadius: BorderRadius.circular(kRadiusMd),
                    child: Image.memory(
                      base64Decode(qrCode!.split(',').last),
                      width: 200,
                      height: 200,
                      gaplessPlayback: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextButton.icon(
                    onPressed: _copySecret,
                    icon: const Icon(Icons.copy, size: 16),
                    label: Text(
                      'Can\'t scan? Copy the setup key',
                      style: AppTheme.body(size: 12, color: AppColors.gold600),
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Divider(),
                  const SizedBox(height: 16),
                  Text(
                    'Enter the code from your app to confirm',
                    style: AppTheme.body(size: 14, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 16),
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
                          keyboardType: TextInputType.number,
                          maxLength: 1,
                          style: AppTheme.display(size: 22),
                          decoration: InputDecoration(
                            counterText: '',
                            filled: true,
                            fillColor: AppTheme.adapt(AppColors.surface0),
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
                  const SizedBox(height: 16),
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
                    label: auth.isLoading ? 'Confirming...' : 'Confirm & Activate',
                    fullWidth: true,
                    onPressed: auth.isLoading ? null : _verifySetup,
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Icon(Icons.smartphone, size: 16, color: AppTheme.adaptText(AppColors.ink400)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'This only happens once. After this, every sign-in will ask for a fresh code.',
                          style: AppTheme.body(size: 11, color: AppColors.ink400),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}