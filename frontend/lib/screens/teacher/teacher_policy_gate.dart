import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/teacher_api.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../auth/landing_screen.dart';
import '../shared/protected_viewers.dart';

/// Mobile equivalent of the web policy-acceptance step (e.g. Daily Reporting
/// Guidelines). Runs after the Code of Ethics gate. Every pending policy must
/// be read and accepted (email OTP) before the portal opens.
/// Fails open if the status call errors, like the web gate.
class TeacherPolicyGate extends StatefulWidget {
  final Widget child;
  const TeacherPolicyGate({super.key, required this.child});

  @override
  State<TeacherPolicyGate> createState() => _TeacherPolicyGateState();
}

class _TeacherPolicyGateState extends State<TeacherPolicyGate> {
  bool _loading = true;
  String _userId = '';
  String _maskedEmail = '';
  List<Map<String, dynamic>> _pending = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final auth = context.read<AuthState>();
    _userId = (auth.user?['id'] ?? auth.user?['_id'] ?? '').toString();
    if (_userId.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final st = await TeacherApi.getPolicyStatus(_userId);
      if (!mounted) return;
      setState(() {
        _maskedEmail = (st['maskedEmail'] ?? '').toString();
        _pending = st['requiresAcceptance'] == true
            ? (st['pending'] as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : [];
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pending = []; // fail open
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (_pending.isEmpty) return widget.child;
    final item = _pending.first;
    return _PolicyAcceptanceScreen(
      key: ValueKey('${item['key']}-${item['currentVersion']}'),
      userId: _userId,
      maskedEmail: _maskedEmail,
      item: item,
      remaining: _pending.length,
      onAccepted: () => setState(() => _pending = _pending.sublist(1)),
    );
  }
}

class _PolicyAcceptanceScreen extends StatefulWidget {
  final String userId;
  final String maskedEmail;
  final Map<String, dynamic> item;
  final int remaining;
  final VoidCallback onAccepted;
  const _PolicyAcceptanceScreen({
    super.key,
    required this.userId,
    required this.maskedEmail,
    required this.item,
    required this.remaining,
    required this.onAccepted,
  });

  @override
  State<_PolicyAcceptanceScreen> createState() => _PolicyAcceptanceScreenState();
}

class _PolicyAcceptanceScreenState extends State<_PolicyAcceptanceScreen> {
  static const _otpLength = 6;
  bool _otpStep = false;
  bool _read = false;
  bool _busy = false;
  String? _error;
  final _code = TextEditingController();

  String get _key => widget.item['key'].toString();
  String get _label => (widget.item['label'] ?? widget.item['title'] ?? 'Policy').toString();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _openDocument() => openProtectedContent(
        context,
        title: (widget.item['title'] ?? _label).toString(),
        isVideo: false,
        url: TeacherApi.policyDocumentUrl(_key),
      );

  Future<void> _sendOtp() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await TeacherApi.sendPolicyOtp(_key, widget.userId);
      if (!mounted) return;
      setState(() {
        _otpStep = true;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _verifyAndAccept() async {
    final code = _code.text.trim();
    if (code.length != _otpLength) {
      setState(() => _error = 'Enter the $_otpLength-digit code sent to your email.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await TeacherApi.verifyPolicyOtp(_key, widget.userId, code);
      await TeacherApi.acceptPolicy(_key, widget.userId);
      if (!mounted) return;
      widget.onAccepted();
    } catch (e) {
      if (!mounted) return;
      _code.clear();
      setState(() {
        _busy = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final reaccept = widget.item['previouslyAccepted'] == true;
    final masked = widget.maskedEmail;

    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(
        title: Text(_label),
        automaticallyImplyLeading: false,
        actions: [
          TextButton(
            onPressed: _busy
                ? null
                : () {
                    context.read<AuthState>().logout();
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(builder: (_) => const LandingScreen()),
                      (route) => false,
                    );
                  },
            child: const Text('Log out'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text((widget.item['title'] ?? _label).toString(), style: AppTheme.display(size: 18)),
            const SizedBox(height: 6),
            Text(
              reaccept
                  ? 'A new version has been published. Please read and accept it to continue.'
                  : 'Please read and accept this before using the teacher portal.',
              style: AppTheme.body(size: 12.5, color: AppColors.ink500),
            ),
            if (widget.remaining > 1) ...[
              const SizedBox(height: 4),
              Text('${widget.remaining} documents need your acceptance.',
                  style: AppTheme.body(size: 11.5, color: AppColors.ink400)),
            ],
            const SizedBox(height: 18),
            if (!_otpStep) ...[
              OutlinedButton.icon(
                onPressed: _busy ? null : _openDocument,
                icon: const Icon(Icons.description_outlined),
                label: const Text('Open document'),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                value: _read,
                onChanged: _busy ? null : (v) => setState(() => _read = v ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                title: Text('I have read and understood the $_label.',
                    style: AppTheme.body(size: 12.5, color: AppColors.ink900)),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: (_read && !_busy) ? _sendOtp : null,
                child: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Continue — verify by email code'),
              ),
            ] else ...[
              Text(
                masked.isEmpty
                    ? 'Enter the $_otpLength-digit code we emailed you.'
                    : 'Enter the $_otpLength-digit code sent to $masked.',
                style: AppTheme.body(size: 12.5, color: AppColors.ink900),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _code,
                keyboardType: TextInputType.number,
                maxLength: _otpLength,
                textAlign: TextAlign.center,
                style: AppTheme.mono(size: 22, color: AppColors.ink900),
                decoration: const InputDecoration(counterText: '', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: _busy ? null : _verifyAndAccept,
                child: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Verify & accept'),
              ),
              TextButton(onPressed: _busy ? null : _sendOtp, child: const Text('Resend code')),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: AppTheme.body(size: 12, color: AppColors.signalRed)),
            ],
          ],
        ),
      ),
    );
  }
}
