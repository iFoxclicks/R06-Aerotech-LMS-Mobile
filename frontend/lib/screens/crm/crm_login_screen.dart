import 'package:flutter/material.dart';
import '../../services/crm_api.dart';
import '../../state/crm_session.dart';
import '../../theme/app_theme.dart';
import 'crm_shell.dart';
import 'crm_ui.dart';

/// Sign-in for CRM staff (marketing executives and CRM admins).
class CrmLoginScreen extends StatefulWidget {
  const CrmLoginScreen({super.key});
  @override
  State<CrmLoginScreen> createState() => _CrmLoginScreenState();
}

class _CrmLoginScreenState extends State<CrmLoginScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool _show = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_email.text.trim().isEmpty || _pass.text.isEmpty) {
      setState(() => _error = 'Enter your email and password');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await CrmSession.instance.loginStaff(_email.text, _pass.text);
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const CrmShell()), (r) => false);
    } on CrmApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CrmC.hero1,
      body: Container(
        decoration: const BoxDecoration(gradient: CrmC.heroGradient),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (_, c) => SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: c.maxHeight),
                child: IntrinsicHeight(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(CrmIcons.chevronLeft, color: Colors.white)),
                    ),
                    const Spacer(),
                    Center(child: Image.asset('assets/images/r06_logo.png', width: 150, fit: BoxFit.contain)),
                    const SizedBox(height: 22),
                    Text('CRM PORTAL', textAlign: TextAlign.center, style: AppTheme.mono(size: 11, weight: FontWeight.w600, color: const Color(0xFFE3BD8B))),
                    const SizedBox(height: 6),
                    Text('Welcome back', textAlign: TextAlign.center, style: AppTheme.display(size: 28, weight: FontWeight.w700, color: Colors.white)),
                    const SizedBox(height: 6),
                    Text('Sign in to manage leads, calls and follow-ups.', textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: Colors.white70)),
                    const SizedBox(height: 26),
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(color: CrmC.card(), borderRadius: BorderRadius.circular(26), boxShadow: CrmC.shadow(.3)),
                      child: Column(children: [
                        TextField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          decoration: crmInput('Work email', icon: CrmIcons.mail),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _pass,
                          obscureText: !_show,
                          onSubmitted: (_) => _go(),
                          decoration: crmInput('Password', icon: CrmIcons.lock).copyWith(
                            suffixIcon: IconButton(
                              icon: Icon(_show ? CrmIcons.lock : CrmIcons.key, size: 18, color: CrmC.muted()),
                              onPressed: () => setState(() => _show = !_show),
                            ),
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Row(children: [
                            const Icon(CrmIcons.alert, size: 15, color: CrmC.rose),
                            const SizedBox(width: 8),
                            Expanded(child: Text(_error!, style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: CrmC.rose))),
                          ]),
                        ],
                        const SizedBox(height: 20),
                        SizedBox(width: double.infinity, child: CrmButton(label: 'Sign in', icon: CrmIcons.chevronRight, loading: _busy, onTap: _go)),
                      ]),
                    ),
                    const SizedBox(height: 16),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Icon(CrmIcons.shield, size: 13, color: Color(0xFFE3BD8B)),
                      const SizedBox(width: 6),
                      Text('Lead data is protected on this device', style: AppTheme.body(size: 11.5, color: Colors.white60)),
                    ]),
                    const Spacer(flex: 2),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
