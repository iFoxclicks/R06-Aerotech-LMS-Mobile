import 'package:flutter/material.dart';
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

enum ForgotStep { identify, otp, reset, done }

class ForgotPasswordScreen extends StatefulWidget {
  final String initialIdentifier;
  final String role;
  const ForgotPasswordScreen({
    super.key,
    required this.initialIdentifier,
    required this.role,
  });

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  ForgotStep step = ForgotStep.identify;
  final TextEditingController identifierCtrl = TextEditingController();
  String? channel;
  String? error;

  final List<TextEditingController> otpControllers = List.generate(6, (_) => TextEditingController());
  final List<FocusNode> otpNodes = List.generate(6, (_) => FocusNode());

  final TextEditingController pwdCtrl = TextEditingController();
  final TextEditingController pwd2Ctrl = TextEditingController();
  bool obscurePwd = true;

  String? resetUserId;

  @override
  void initState() {
    super.initState();
    identifierCtrl.text = widget.initialIdentifier;
  }

  @override
  void dispose() {
    identifierCtrl.dispose();
    for (var c in otpControllers) c.dispose();
    for (var f in otpNodes) f.dispose();
    pwdCtrl.dispose();
    pwd2Ctrl.dispose();
    super.dispose();
  }

  Future<void> _sendOtp() async {
    final identifier = identifierCtrl.text.trim();
    if (identifier.isEmpty) {
      setState(() => error = 'Please enter your email or phone number.');
      return;
    }
    setState(() => error = null);
    final auth = context.read<AuthState>();
    try {
      final result = await auth.sendOtp(identifier: identifier);
      setState(() {
        channel = result['channel'];
        step = ForgotStep.otp;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          otpNodes[0].requestFocus();
        });
      });
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  Future<void> _verifyOtp() async {
    final identifier = identifierCtrl.text.trim();
    final code = otpControllers.map((c) => c.text).join();
    if (code.length != 6) {
      setState(() => error = 'Enter the full 6-digit OTP.');
      return;
    }
    setState(() => error = null);
    final auth = context.read<AuthState>();
    try {
      final result = await auth.verifyOtp(
        identifier: identifier,
        code: code,
      );
      setState(() {
        resetUserId = result['userId'];
        step = ForgotStep.reset;
        pwdCtrl.clear();
        pwd2Ctrl.clear();
      });
    } catch (e) {
      setState(() {
        error = e.toString();
        for (var c in otpControllers) c.clear();
        otpNodes[0].requestFocus();
      });
    }
  }

  Future<void> _resetPassword() async {
    final pwd = pwdCtrl.text.trim();
    final pwd2 = pwd2Ctrl.text.trim();
    if (pwd.length < 8) {
      setState(() => error = 'Password must be at least 8 characters.');
      return;
    }
    if (pwd != pwd2) {
      setState(() => error = 'Passwords do not match.');
      return;
    }
    setState(() => error = null);
    final auth = context.read<AuthState>();
    try {
      final result = await auth.resetPassword(
        userId: resetUserId!,
        newPassword: pwd,
      );
      if (result['requires2FASetup'] == true) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => TwoFactorSetupScreen(
              userId: resetUserId!,
              role: widget.role,
            ),
          ),
        );
      } else if (result['requires2FA'] == true) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => TwoFactorAuthScreen(
              userId: resetUserId!,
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
        setState(() => step = ForgotStep.done);
      }
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: const Text('Reset Password')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: step == ForgotStep.identify
            ? _buildIdentifyStep(auth)
            : step == ForgotStep.otp
                ? _buildOtpStep(auth)
                : step == ForgotStep.reset
                    ? _buildResetStep(auth)
                    : _buildDoneStep(),
      ),
    );
  }

  Widget _buildIdentifyStep(AuthState auth) {
    return Column(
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
        Text('Reset your password', style: AppTheme.display(size: 20)),
        const SizedBox(height: 4),
        Text(
          'Enter the email or phone number linked to your account. We\'ll send a one-time code to verify it\'s you.',
          style: AppTheme.body(size: 12.5, color: AppColors.ink500),
        ),
        const SizedBox(height: 22),
        _field(
          controller: identifierCtrl,
          hint: 'Email or phone number',
          icon: Icons.mail_outline_rounded,
          keyboardType: TextInputType.text,
        ),
        const SizedBox(height: 20),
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
          label: auth.isLoading ? 'Sending...' : 'Send OTP',
          fullWidth: true,
          onPressed: auth.isLoading ? null : _sendOtp,
        ),
      ],
    );
  }

  Widget _buildOtpStep(AuthState auth) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: AppColors.navy950,
            borderRadius: BorderRadius.circular(kRadiusMd),
          ),
          child: Icon(Icons.key_rounded, color: Colors.white, size: 26),
        ),
        const SizedBox(height: 16),
        Text('Enter verification code', style: AppTheme.display(size: 20)),
        const SizedBox(height: 4),
        Text(
          'We sent a 6-digit OTP ${channel == 'sms' ? 'via SMS to' : 'to'} ${identifierCtrl.text}',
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
                controller: otpControllers[i],
                focusNode: otpNodes[i],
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
                    FocusScope.of(context).requestFocus(otpNodes[i + 1]);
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
          label: auth.isLoading ? 'Verifying...' : 'Verify Code',
          fullWidth: true,
          onPressed: auth.isLoading ? null : _verifyOtp,
        ),
        const SizedBox(height: 12),
        Center(
          child: TextButton(
            onPressed: () {
              setState(() {
                step = ForgotStep.identify;
                error = null;
                for (var c in otpControllers) c.clear();
              });
            },
            child: Text(
              'Use a different email or phone',
              style: AppTheme.body(size: 12, color: AppColors.gold600),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildResetStep(AuthState auth) {
    return Column(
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
        Text('Set a new password', style: AppTheme.display(size: 20)),
        const SizedBox(height: 4),
        Text(
          'Choose a strong password you haven\'t used before.',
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
        const SizedBox(height: 16),
        _field(
          controller: pwd2Ctrl,
          hint: 'Confirm new password',
          icon: Icons.lock_outline_rounded,
          obscure: obscurePwd,
        ),
        const SizedBox(height: 8),
        Text(
          'Please type this field manually — pasting is disabled.',
          style: AppTheme.body(size: 11, color: AppColors.ink400),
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
          label: auth.isLoading ? 'Resetting...' : 'Reset Password',
          fullWidth: true,
          onPressed: auth.isLoading ? null : _resetPassword,
        ),
      ],
    );
  }

  Widget _buildDoneStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(Icons.check_circle_outline, size: 56, color: AppColors.signalGreen),
        const SizedBox(height: 16),
        Text('Password updated', style: AppTheme.display(size: 20)),
        const SizedBox(height: 4),
        Text(
          'You can now sign in with your new password.',
          style: AppTheme.body(size: 12.5, color: AppColors.ink500),
        ),
        const SizedBox(height: 24),
        AppButton(
          label: 'Back to Sign In',
          fullWidth: true,
          onPressed: () => Navigator.pop(context),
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
    TextInputType? keyboardType,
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
        keyboardType: keyboardType,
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