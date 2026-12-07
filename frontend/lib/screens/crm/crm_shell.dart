import 'package:flutter/material.dart';
import '../../state/crm_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../auth/landing_screen.dart';
import 'crm_dashboard_screen.dart';
import 'crm_leads_screen.dart';
import 'crm_more_screens.dart';
import 'crm_ui.dart';
import 'crm_work_screens.dart';

/// Opens the CRM for an LMS Master (CRM admin rights) from inside the LMS app.
Future<void> openCrmFromLms(BuildContext context, {required String displayName}) async {
  try {
    await CrmSession.instance.enterFromLms(displayName: displayName);
    if (!context.mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CrmShell()));
  } catch (e) {
    if (context.mounted) crmToast(context, e.toString(), error: true);
  }
}

class CrmShell extends StatefulWidget {
  const CrmShell({super.key});
  @override
  State<CrmShell> createState() => _CrmShellState();
}

class _CrmShellState extends State<CrmShell> {
  int _tab = 0;
  final _session = CrmSession.instance;

  @override
  void initState() {
    super.initState();
    _session.addListener(_onSession);
    if (_session.stages.isEmpty) _session.loadStages().then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    super.dispose();
  }

  void _onSession() {
    if (_session.active || !mounted) return;
    // session ended (expired token or sign-out)
    if (_session.viaLms) {
      Navigator.of(context).maybePop();
    } else {
      Navigator.of(context).pushAndRemoveUntil(MaterialPageRoute(builder: (_) => const LandingScreen()), (r) => false);
    }
  }

  // logout() notifies the listener above, which does the navigation (back to LMS or to the landing screen)
  Future<void> _exit() => _session.logout();

  void _push(String title, Widget page) {
    Navigator.of(context).push(crmRoute(Scaffold(
      backgroundColor: CrmC.bg(),
      appBar: AppBar(
        backgroundColor: CrmC.bg(),
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(icon: const Icon(CrmIcons.chevronLeft), onPressed: () => Navigator.of(context).pop()),
        title: Text(title, style: AppTheme.display(size: 17, color: AppColors.ink900)),
      ),
      body: page,
    )));
  }

  @override
  Widget build(BuildContext context) {
    final admin = _session.isAdmin;
    final titles = ['Home', 'Leads', 'Pipeline', 'Follow-ups', 'More'];
    final pages = <Widget>[
      CrmDashboardScreen(onJump: (i) => setState(() => _tab = i)),
      const CrmLeadsScreen(),
      const CrmPipelineScreen(),
      const CrmFollowUpsScreen(),
      _more(admin),
    ];
    const icons = [CrmIcons.dashboard, CrmIcons.leads, CrmIcons.pipeline, CrmIcons.followups, CrmIcons.menu];

    return CrmSecure(
      child: PopScope(
        canPop: _session.viaLms,
        child: Scaffold(
          backgroundColor: CrmC.bg(),
          appBar: AppBar(
            backgroundColor: CrmC.bg(),
            elevation: 0,
            scrolledUnderElevation: 0,
            automaticallyImplyLeading: false,
            titleSpacing: 16,
            title: Row(children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(gradient: CrmC.primaryGradient, borderRadius: BorderRadius.circular(11)),
                child: const Icon(CrmIcons.sparkles, size: 17, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('R06 CRM', style: AppTheme.display(size: 16, weight: FontWeight.w700, color: AppColors.ink900)),
                  Text(admin ? 'Admin console' : 'Marketing workspace', style: AppTheme.body(size: 11, color: AppColors.ink500)),
                ]),
              ),
            ]),
            actions: [
              IconButton(
                tooltip: 'Alerts',
                icon: const Icon(CrmIcons.bell),
                onPressed: () => _push('Alerts', const CrmAlertsScreen()),
              ),
              if (_session.viaLms)
                IconButton(tooltip: 'Back to LMS', icon: const Icon(CrmIcons.logout), onPressed: _exit),
              const SizedBox(width: 4),
            ],
          ),
          body: AnimatedSwitcher(duration: const Duration(milliseconds: 220), child: KeyedSubtree(key: ValueKey(_tab), child: pages[_tab])),
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              color: CrmC.card(),
              border: Border(top: BorderSide(color: CrmC.line())),
              boxShadow: CrmC.shadow(.08),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: 64,
                child: Row(children: [
                  for (int i = 0; i < 5; i++)
                    Expanded(
                      child: InkWell(
                        onTap: () => setState(() => _tab = i),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                            decoration: BoxDecoration(color: _tab == i ? CrmC.violetSoft() : Colors.transparent, borderRadius: BorderRadius.circular(999)),
                            child: Icon(icons[i], size: 20, color: _tab == i ? CrmC.violet : CrmC.muted()),
                          ),
                          const SizedBox(height: 2),
                          Text(titles[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 10.5, weight: _tab == i ? FontWeight.w700 : FontWeight.w500, color: _tab == i ? CrmC.violet : AppColors.ink500)),
                        ]),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _more(bool admin) {
    final items = <(IconData, String, String, Color, Widget Function())>[
      (CrmIcons.tasks, 'Tasks', 'Your to-do list', CrmC.amber, () => const CrmTasksScreen()),
      (CrmIcons.performance, 'Performance', 'Targets & productivity', CrmC.teal, () => const CrmPerformanceScreen()),
      (CrmIcons.bell, 'Alerts', 'Needs attention', CrmC.rose, () => const CrmAlertsScreen()),
      if (admin) (CrmIcons.team, 'Team', 'Staff & access', CrmC.violet, () => const CrmTeamScreen()),
      if (admin) (CrmIcons.activity, 'Activity log', 'What staff are doing', CrmC.indigo, () => const CrmActivityScreen()),
      if (admin) (CrmIcons.reports, 'Reports', 'Conversion insights', CrmC.green, () => const CrmReportsScreen()),
      if (admin) (CrmIcons.automation, 'Automation', 'Smart rules', CrmC.amber, () => const CrmAutomationScreen()),
      if (admin) (CrmIcons.capture, 'Lead capture', 'QR & enquiry link', CrmC.violet, () => const CrmCaptureScreen()),
      (CrmIcons.profile, 'My profile', 'Account & security', CrmC.indigo, () => CrmProfileScreen(onExit: _exit)),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        const CrmHeader(eyebrow: 'Everything else', title: 'More'),
        CrmGrid(children: [
          for (final it in items)
            CrmCard(
              onTap: () => _push(it.$2, it.$5()),
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CrmRoundAction(icon: it.$1, color: it.$4, size: 44),
                const SizedBox(height: 14),
                Text(it.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.display(size: 15, color: AppColors.ink900)),
                const SizedBox(height: 3),
                Text(it.$3, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 11.5, color: AppColors.ink500, height: 1.3)),
              ]),
            ),
        ]),
      ],
    );
  }
}


/// Drawer entry for the LMS Master: opens the CRM (admin rights) and replaces itself with it.
class CrmLauncher extends StatefulWidget {
  final String displayName;
  const CrmLauncher({super.key, required this.displayName});
  @override
  State<CrmLauncher> createState() => _CrmLauncherState();
}

class _CrmLauncherState extends State<CrmLauncher> {
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    try {
      await CrmSession.instance.enterFromLms(displayName: widget.displayName);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const CrmShell()));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return CrmError(message: _error!, onRetry: () {
      setState(() => _error = null);
      _open();
    });
    return const Center(child: CircularProgressIndicator(color: CrmC.violet));
  }
}
