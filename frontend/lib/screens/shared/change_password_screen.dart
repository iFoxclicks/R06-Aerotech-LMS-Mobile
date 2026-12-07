import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final TextEditingController currentPwdCtrl = TextEditingController();
  final TextEditingController newPwdCtrl = TextEditingController();
  final TextEditingController confirmPwdCtrl = TextEditingController();
  bool obscureCurrent = true;
  bool obscureNew = true;
  bool obscureConfirm = true;
  String? error;
  bool _isSubmitting = false;

  @override
  void dispose() {
    currentPwdCtrl.dispose();
    newPwdCtrl.dispose();
    confirmPwdCtrl.dispose();
    super.dispose();
  }

  Future<void> _changePassword() async {
    final current = currentPwdCtrl.text.trim();
    final newPwd = newPwdCtrl.text.trim();
    final confirm = confirmPwdCtrl.text.trim();

    if (current.isEmpty) {
      setState(() => error = 'Please enter your current password.');
      return;
    }
    if (newPwd.length < 8) {
      setState(() => error = 'New password must be at least 8 characters.');
      return;
    }
    if (newPwd != confirm) {
      setState(() => error = 'New passwords do not match.');
      return;
    }

    setState(() => error = null);
    final auth = context.read<AuthState>();

    try {
      setState(() => _isSubmitting = true);
      await auth.changePassword(
        currentPassword: current,
        newPassword: newPwd,
      );
      if (mounted) {
        toast(context, 'Password changed successfully');
        Navigator.pop(context);
      }
    } catch (e) {
      setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: const Text('Change Password')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.gold100,
              borderRadius: BorderRadius.circular(kRadiusMd),
            ),
            child: const Icon(
              Icons.lock_outline_rounded,
              color: AppColors.gold600,
              size: 26,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Change your password',
            style: AppTheme.display(size: 20),
          ),
          const SizedBox(height: 4),
          Text(
            'Enter your current password and choose a new one. Make sure it\'s strong and memorable.',
            style: AppTheme.body(size: 12.5, color: AppColors.ink500),
          ),
          const SizedBox(height: 24),
          _field(
            controller: currentPwdCtrl,
            hint: 'Current password',
            icon: Icons.lock_outline_rounded,
            obscure: obscureCurrent,
            trailing: IconButton(
              icon: Icon(
                obscureCurrent
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 19,
                color: AppColors.ink500,
              ),
              onPressed: () => setState(() => obscureCurrent = !obscureCurrent),
            ),
          ),
          const SizedBox(height: 16),
          _field(
            controller: newPwdCtrl,
            hint: 'New password',
            icon: Icons.lock_outline_rounded,
            obscure: obscureNew,
            trailing: IconButton(
              icon: Icon(
                obscureNew
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 19,
                color: AppColors.ink500,
              ),
              onPressed: () => setState(() => obscureNew = !obscureNew),
            ),
          ),
          const SizedBox(height: 16),
          _field(
            controller: confirmPwdCtrl,
            hint: 'Confirm new password',
            icon: Icons.lock_outline_rounded,
            obscure: obscureConfirm,
            trailing: IconButton(
              icon: Icon(
                obscureConfirm
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                size: 19,
                color: AppColors.ink500,
              ),
              onPressed: () =>
                  setState(() => obscureConfirm = !obscureConfirm),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Password must be at least 8 characters long.',
            style: AppTheme.body(size: 11, color: AppColors.ink400),
          ),
          const SizedBox(height: 20),
          if (error != null) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.signalRed.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(kRadiusSm),
                border: Border.all(color: AppColors.signalRed.withValues(alpha: 0.25)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 16,
                    color: AppColors.signalRed,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      error!,
                      style: AppTheme.body(size: 11.5, color: AppColors.signalRed),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          AppButton(
            label: _isSubmitting ? 'Changing...' : 'Change Password',
            fullWidth: true,
            onPressed: _isSubmitting ? null : _changePassword,
          ),
        ],
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    Widget? trailing,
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
