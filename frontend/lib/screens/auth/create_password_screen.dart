import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../core/role.dart';
import '../../shell/portal_shell.dart';
import 'two_factor_auth_screen.dart';
import 'two_factor_setup_screen.dart';

AppRole _stringToRole(String role) {
  return AppRole.values.firstWhere(
    (r) => r.name == role,
    orElse: () => AppRole.student,
  );
}

/// Blocks pasting: rejects any edit that adds more than one character at once.
class _NoPasteFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    if (newValue.text.length - oldValue.text.length > 1) return oldValue;
    return newValue;
  }
}

class CreatePasswordScreen extends StatefulWidget {
  final String userId;
  final String role;
  final String identifier;
  const CreatePasswordScreen({
    super.key,
    required this.userId,
    required this.role,
    required this.identifier,
  });

  @override
  State<CreatePasswordScreen> createState() => _CreatePasswordScreenState();
}

class _CreatePasswordScreenState extends State<CreatePasswordScreen> {
  final TextEditingController pwdCtrl = TextEditingController();
  final TextEditingController pwd2Ctrl = TextEditingController();
  bool obscurePwd = true;
  String? error;
  bool submitted = false;

  bool get hasMinLength => pwdCtrl.text.length >= 8;
  bool get hasUpper => pwdCtrl.text.contains(RegExp(r'[A-Z]'));
  bool get hasLower => pwdCtrl.text.contains(RegExp(r'[a-z]'));
  bool get hasNumber => pwdCtrl.text.contains(RegExp(r'[0-9]'));
  bool get hasSpecial => pwdCtrl.text.contains(RegExp(r'[!@#$%^&*(),.?":{}|<>]'));
  bool get isStrong => hasMinLength && hasUpper && hasLower && hasNumber && hasSpecial;
  bool get passwordsMatch => pwdCtrl.text == pwd2Ctrl.text && pwd2Ctrl.text.isNotEmpty;

  Future<void> _submit() async {
    final pwd = pwdCtrl.text.trim();
    if (!isStrong) {
      setState(() => error = 'Password does not meet strength requirements.');
      return;
    }
    if (!passwordsMatch) {
      setState(() => error = 'Passwords do not match.');
      return;
    }
    setState(() {
      error = null;
      submitted = true;
    });

    final auth = context.read<AuthState>();
    try {
      final result = await auth.resetPassword(
        userId: widget.userId,
        newPassword: pwd,
      );
      if (result['requires2FASetup'] == true) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => TwoFactorSetupScreen(
              userId: widget.userId,
              role: widget.role,
            ),
          ),
        );
      } else if (result['requires2FA'] == true) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => TwoFactorAuthScreen(
              userId: widget.userId,
              role: widget.role,
            ),
          ),
        );
      } else if (result['token'] != null) {
        final appRole = _stringToRole(widget.role);
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => PortalShell(role: appRole)),
          (route) => false,
        );
      } else {
        setState(() => error = 'Unexpected response. Please try again.');
      }
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      setState(() => submitted = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: const Text('Create Password')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: SingleChildScrollView(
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
                  child: Icon(Icons.key_rounded, color: AppColors.gold600, size: 26),
                ),
                const SizedBox(height: 16),
                Text('Create your password', style: AppTheme.display(size: 20)),
                const SizedBox(height: 4),
                Text(
                  'This is the first time you\'re signing in. Set a password to continue.',
                  style: AppTheme.body(size: 12.5, color: AppColors.ink500),
                ),
                const SizedBox(height: 22),

                _field(
                  controller: pwdCtrl,
                  hint: 'New password',
                  icon: Icons.lock_outline_rounded,
                  obscure: obscurePwd,
                  trailing: IconButton(
                    icon: Icon(
                      obscurePwd ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                      size: 19,
                      color: AppColors.ink500,
                    ),
                    onPressed: () => setState(() => obscurePwd = !obscurePwd),
                  ),
                ),
                if (pwdCtrl.text.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _strengthCheck('More than 8 characters', hasMinLength),
                  _strengthCheck('One uppercase letter', hasUpper),
                  _strengthCheck('One lowercase letter', hasLower),
                  _strengthCheck('One number', hasNumber),
                  _strengthCheck('One special character', hasSpecial),
                ],
                const SizedBox(height: 16),

                _field(
                  controller: pwd2Ctrl,
                  hint: 'Confirm password',
                  icon: Icons.lock_outline_rounded,
                  obscure: obscurePwd,
                  noPaste: true,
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
                  label: submitted ? 'Saving...' : 'Create Password & Continue',
                  fullWidth: true,
                  onPressed: (auth.isLoading || submitted) ? null : _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _strengthCheck(String label, bool valid) {
    return Row(
      children: [
        Icon(
          valid ? Icons.check_circle : Icons.circle_outlined,
          size: 14,
          color: valid ? AppColors.signalGreen : AppColors.ink400,
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: AppTheme.body(size: 12, color: valid ? AppColors.signalGreen : AppColors.ink400),
        ),
      ],
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    Widget? trailing,
    bool noPaste = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.adapt(AppColors.surface0),
        borderRadius: BorderRadius.circular(kRadiusMd),
        border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
      ),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        enableInteractiveSelection: !noPaste,
        contextMenuBuilder: noPaste ? (context, editableTextState) => const SizedBox.shrink() : null,
        inputFormatters: noPaste ? [_NoPasteFormatter()] : null,
        style: AppTheme.body(size: 14, color: AppColors.ink900),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: AppTheme.body(size: 13.5, color: AppColors.ink400),
          prefixIcon: Icon(icon, size: 19, color: AppColors.ink500),
          suffixIcon: trailing,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
          filled: false,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }
}