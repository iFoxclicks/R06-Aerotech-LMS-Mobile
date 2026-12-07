import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../auth/landing_screen.dart';
import '../shared/protected_viewers.dart';
import 'teacher_policy_gate.dart';

/// Mobile equivalent of the web `TeacherEthicsGate`: blocks the teacher
/// portal until the current Code of Ethics version is accepted.
/// Fails open if the status call errors (the backend is the real gate on
/// sensitive writes), exactly like the web app.
class TeacherEthicsGate extends StatefulWidget {
  final Widget child;
  const TeacherEthicsGate({super.key, required this.child});

  @override
  State<TeacherEthicsGate> createState() => _TeacherEthicsGateState();
}

class _TeacherEthicsGateState extends State<TeacherEthicsGate> {
  bool _loading = true;
  Map<String, dynamic>? _status; // null => don't block
  String _userId = '';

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
      final st = await ApiService.getEthicsStatus(_userId);
      if (!mounted) return;
      setState(() {
        _status = st['requiresAcceptance'] == true ? st : null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _status = null; // fail open
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    // Ethics accepted -> next the policy documents (Daily Reporting Guidelines etc.)
    if (_status == null) return TeacherPolicyGate(child: widget.child);
    return _EthicsAcceptanceScreen(
      userId: _userId,
      status: _status!,
      onAccepted: () => setState(() => _status = null),
    );
  }
}

class _EthicsAcceptanceScreen extends StatefulWidget {
  final String userId;
  final Map<String, dynamic> status;
  final VoidCallback onAccepted;
  const _EthicsAcceptanceScreen({
    required this.userId,
    required this.status,
    required this.onAccepted,
  });

  @override
  State<_EthicsAcceptanceScreen> createState() => _EthicsAcceptanceScreenState();
}

class _EthicsAcceptanceScreenState extends State<_EthicsAcceptanceScreen> {
  static const _otpLength = 6;
  bool _otpStep = false;
  bool _read = false;
  bool _busy = false;
  String? _error;
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _openDocument() {
    final title = (widget.status['documentTitle'] ?? 'Code of Ethics').toString();
    return openProtectedContent(
      context,
      title: title,
      isVideo: false,
      url: ApiService.ethicsDocumentUrl(widget.userId),
    );
  }

  Future<void> _sendOtp() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ApiService.sendEthicsOtp(widget.userId);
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
      await ApiService.verifyEthicsOtp(widget.userId, code);
      await ApiService.acceptEthics(widget.userId);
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
    final title = (widget.status['documentTitle'] ?? 'Code of Ethics').toString();
    final masked = (widget.status['maskedEmail'] ?? '').toString();
    final reaccept = widget.status['previouslyAccepted'] == true;

    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(
        title: const Text('Code of Ethics'),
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
            Text(title, style: AppTheme.display(size: 18)),
            const SizedBox(height: 6),
            Text(
              reaccept
                  ? 'A new version has been published. Please read and accept it to continue.'
                  : 'Please read and accept this document before using the teacher portal.',
              style: AppTheme.body(size: 12.5, color: AppColors.ink500),
            ),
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
                title: Text('I have read and understood the Code of Ethics.',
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
              TextButton(
                onPressed: _busy ? null : _sendOtp,
                child: const Text('Resend code'),
              ),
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
