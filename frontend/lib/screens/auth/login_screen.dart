import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../core/role.dart';
import '../../shell/portal_shell.dart';
import 'choose_portal_screen.dart';
import 'two_factor_auth_screen.dart';
import 'two_factor_setup_screen.dart';
import 'forgot_password_screen.dart';
import 'create_password_screen.dart';

AppRole _stringToRole(String role) {
  return AppRole.values.firstWhere(
    (r) => r.name == role,
    orElse: () => AppRole.student,
  );
}

class LoginScreen extends StatefulWidget {
  final String? initialRole;
  const LoginScreen({super.key, this.initialRole});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController identifierCtrl = TextEditingController();
  final TextEditingController passwordCtrl = TextEditingController();

  bool obscurePassword = true;
  String? error;
  bool isLoading = false;

  String? detectedRole;
  List<String> detectedRoles = [];
  String? detectedName;
  bool? hasPassword;
  String? detectedUserId;
  bool detecting = false;
  bool identifierTouched = false;
  String? _lastDetectedIdentifier;
  Timer? _detectDebounce;
  final FocusNode identifierFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.initialRole != null) {
      detectedRole = widget.initialRole;
      hasPassword = true;
    }
    identifierCtrl.addListener(_onIdentifierChanged);
    passwordCtrl.addListener(_onFieldChanged);
    // Detect as soon as the identifier field loses focus (tapping the password
    // field, keyboard "next", etc.).
    identifierFocus.addListener(() {
      if (!identifierFocus.hasFocus) _onIdentifierBlur();
    });
  }

  void _onFieldChanged() => setState(() {});

  // --- FIX: Automatically lowercase identifier as user types ---
  void _onIdentifierChanged() {
    final text = identifierCtrl.text;
    final lower = text.toLowerCase();
    // Only update if the text has actually changed (prevents infinite loop)
    if (text != lower) {
      // Temporarily remove listener to avoid re-entrancy
      identifierCtrl.removeListener(_onIdentifierChanged);
      // Update the controller with the lowercased text, preserving cursor position
      identifierCtrl.value = TextEditingValue(
        text: lower,
        selection: TextSelection.collapsed(offset: lower.length),
      );
      // Re-add the listener
      identifierCtrl.addListener(_onIdentifierChanged);
    }

    // Force rebuild to update canSubmit state
    setState(() {});

    // Clear stale detection state while the user is still typing.
    // Actual detection only runs on real blur (onTapOutside -> _onIdentifierBlur),
    // not on a timer, so nothing gets shown mid-typing.
    _detectDebounce?.cancel();
    final id = lower.trim(); // use lowercased value
    if (id != _lastDetectedIdentifier) {
      setState(() {
        detectedRole = null;
        detectedRoles = [];
        detectedName = null;
        hasPassword = null;
        detectedUserId = null;
      });
    }

    // Auto-detect shortly after the user stops typing, so a first-time account
    // (no password yet) hides Password / Forgot password / Sign In right away.
    if (id.isNotEmpty && id != _lastDetectedIdentifier) {
      _detectDebounce = Timer(const Duration(milliseconds: 700), () {
        if (mounted) _onIdentifierBlur(silent: true);
      });
    }
  }

  @override
  void dispose() {
    _detectDebounce?.cancel();
    identifierCtrl.removeListener(_onIdentifierChanged);
    passwordCtrl.removeListener(_onFieldChanged);
    identifierCtrl.dispose();
    identifierFocus.dispose();
    passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _onIdentifierBlur({bool silent = false}) async {
    _detectDebounce?.cancel();
    final id = identifierCtrl.text.trim().toLowerCase(); // ensure lowercased
    if (id.isEmpty) return;
    if (id == _lastDetectedIdentifier && detectedRole != null) return;
    setState(() {
      identifierTouched = true;
      detecting = true;
    });
    try {
      final auth = context.read<AuthState>();
      final result = await auth.detectRole(id);
      // Ignore stale results if the user kept typing meanwhile.
      if (!mounted || identifierCtrl.text.trim().toLowerCase() != id) return;
      setState(() {
        detectedRole = result['role'];
        detectedRoles = ((result['roles'] as List?) ?? const []).map((e) => e.toString()).toList();
        detectedName = result['name'] as String?;
        hasPassword = result['hasPassword'];
        detectedUserId = result['userId'];
        error = null;
        _lastDetectedIdentifier = id;
      });
    } catch (e) {
      print('DETECT ROLE ERROR: $e');
      if (!mounted) return;
      setState(() {
        detectedRole = null;
        hasPassword = null;
        detectedUserId = null;
        if (!silent) error = 'Detect role failed: $e';
        _lastDetectedIdentifier = null;
      });
    } finally {
      if (mounted) setState(() => detecting = false);
    }
  }

  // Forgot password: detection normally runs on blur, but autofill / paste /
  // tapping this button straight away can skip it, so detect on demand here.
  Future<void> _onForgotPassword() async {
    final id = identifierCtrl.text.trim().toLowerCase(); // lowercased
    if (id.isEmpty) {
      setState(() => error = 'Please enter your email/phone first.');
      return;
    }

    if (detectedRole == null) {
      await _onIdentifierBlur();
      if (!mounted) return;
    }

    if (detectedRole == null) {
      // Keep the more specific "Detect role failed" message if detection errored.
      if (error == null) {
        setState(() => error = 'We couldn\'t match this email to a portal. Please check and try again.');
      }
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ForgotPasswordScreen(
          initialIdentifier: id,
          role: detectedRole!,
        ),
      ),
    );
  }

  Future<void> _submitLogin() async {
    final identifier = identifierCtrl.text.trim().toLowerCase(); // lowercased
    final password = passwordCtrl.text.trim();
    if (identifier.isEmpty || password.isEmpty) {
      setState(() => error = 'Please fill in all fields.');
      return;
    }

    setState(() {
      error = null;
      isLoading = true;
    });

    try {
      final auth = context.read<AuthState>();

      var role = detectedRole;
      // Re-detect when roles aren't known yet (e.g. detection ran before this build,
      // or the identifier was never blurred) so a Master + Teacher account is never skipped.
      if (role == null || detectedRoles.isEmpty) {
        try {
          final detected = await auth.detectRole(identifier);
          role = detected['role'] as String?;
          detectedRoles = ((detected['roles'] as List?) ?? const []).map((e) => e.toString()).toList();
          detectedName = detected['name'] as String?;
          detectedUserId = detected['userId'] as String?;
          hasPassword = detected['hasPassword'] as bool?;
        } catch (_) {
          // fall through
        }
      }

      if (role == null) {
        setState(() => error = 'Incorrect email/phone or password.');
        return;
      }
      detectedRole = role;

      // Same email/phone + password holds more than one portal (e.g. Master + Teacher):
      // ask which one to open before signing in, like the web "Which portal today?" page.
      if (detectedRoles.length > 1 && widget.initialRole == null) {
        final picked = await Navigator.of(context).push<String>(
          MaterialPageRoute(
            builder: (_) => ChoosePortalScreen(name: detectedName, roles: detectedRoles),
          ),
        );
        if (picked == null) return; // backed out
        role = picked;
      }

      print('LOGIN REQUEST');
      print('Identifier: $identifier');
      print('Role: $role');

      final result = await auth.login(
        identifier: identifier,
        password: password,
        role: role,
      );

      print('LOGIN RESPONSE: $result');

      if (result['requires2FASetup'] == true) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => TwoFactorSetupScreen(
              userId: result['userId'],
              role: role!,
            ),
          ),
        );
      } else if (result['requires2FA'] == true) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => TwoFactorAuthScreen(
              userId: result['userId'],
              role: role!,
            ),
          ),
        );
      } else {
        final appRole = _stringToRole(role);
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => PortalShell(role: appRole)),
          (route) => false,
        );
      }
    } catch (e) {
      print('LOGIN ERROR: $e');
      setState(() => error = e.toString());
    } finally {
      setState(() => isLoading = false);
    }
  }

  void _navigateToCreatePassword() {
    if (detectedUserId == null) {
      setState(() => error = 'Something went wrong. Please try again.');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CreatePasswordScreen(
          userId: detectedUserId!,
          role: detectedRole!,
          identifier: identifierCtrl.text.trim().toLowerCase(), // lowercased
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthState>();
    final idValid = identifierCtrl.text.trim().isNotEmpty;
    final passValid = passwordCtrl.text.trim().isNotEmpty;
    final canSubmit = !auth.isLoading && !isLoading && idValid && passValid;

    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 8),
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                gradient: AppColors.goldSweep,
                borderRadius: BorderRadius.circular(kRadiusLg),
              ),
              child: Icon(Icons.flight_takeoff_rounded, color: Colors.white, size: 28),
            ),
            const SizedBox(height: 18),
            Text('R06 Aerotech LMS', style: AppTheme.display(size: 22)),
            const SizedBox(height: 4),
            Text(
              'Sign in to continue to your dashboard.',
              style: AppTheme.body(size: 12.5, color: AppColors.ink500),
            ),
            const SizedBox(height: 26),

            _label('Email or Phone Number'),
            const SizedBox(height: 6),
            _field(
              controller: identifierCtrl,
              hint: 'Enter your registered email or phone number',
              icon: Icons.mail_outline_rounded,
              focusNode: identifierFocus,
              onBlur: _onIdentifierBlur,
              keyboardType: TextInputType.text,
            ),
            if (error != null) ...[
              const SizedBox(height: 8),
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
            ],

            if (hasPassword != false) ...[
            const SizedBox(height: 16),
            _label('Password'),
            const SizedBox(height: 6),
            _field(
              controller: passwordCtrl,
              hint: 'Enter your password',
              icon: Icons.lock_outline_rounded,
              obscure: obscurePassword,
              trailing: IconButton(
                icon: Icon(
                  obscurePassword ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  size: 19,
                  color: AppColors.ink500,
                ),
                onPressed: () => setState(() => obscurePassword = !obscurePassword),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: detecting ? null : _onForgotPassword,
                child: Text(
                  'Forgot password?',
                  style: AppTheme.body(size: 12, weight: FontWeight.w600, color: AppColors.gold600),
                ),
              ),
            ),
            ],

            if (hasPassword == false) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.gold50,
                  borderRadius: BorderRadius.circular(kRadiusMd),
                  border: Border.all(color: AppColors.gold200),
                ),
                child: Text(
                  'This account doesn\'t have a password yet. Create one to continue.',
                  style: AppTheme.body(size: 12, color: AppColors.ink600),
                ),
              ),
              const SizedBox(height: 16),
              AppButton(
                label: 'Create Password',
                fullWidth: true,
                variant: AppBtnVariant.primary,
                onPressed: _navigateToCreatePassword,
              ),
            ],

            if (hasPassword != false) ...[
              const SizedBox(height: 8),
              AppButton(
                label: auth.isLoading ? 'Signing in...' : 'Sign In',
                fullWidth: true,
                onPressed: canSubmit ? _submitLogin : null,
              ),
            ],

            const SizedBox(height: 24),

            if (detectedRole != null &&
                (detectedRole == 'master' || detectedRole == 'director')) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.gold50,
                  borderRadius: BorderRadius.circular(kRadiusMd),
                  border: Border.all(color: AppColors.gold200),
                ),
                child: Row(
                  children: [
                    Icon(Icons.shield_outlined, size: 16, color: AppColors.gold600),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'This portal requires two-factor authentication.',
                        style: AppTheme.body(size: 11.5, color: AppColors.ink600),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _label(String t) =>
      Text(t, style: AppTheme.body(size: 12, weight: FontWeight.w600, color: AppColors.ink700));

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    Widget? trailing,
    TextInputType? keyboardType,
    VoidCallback? onBlur,
    FocusNode? focusNode,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.adapt(AppColors.surface0),
        borderRadius: BorderRadius.circular(kRadiusMd),
        border: Border.all(color: AppTheme.adapt(AppColors.surface300)),
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        obscureText: obscure,
        keyboardType: keyboardType,
        style: AppTheme.body(size: 14, color: AppColors.ink900),
        onTapOutside: (_) => onBlur?.call(),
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