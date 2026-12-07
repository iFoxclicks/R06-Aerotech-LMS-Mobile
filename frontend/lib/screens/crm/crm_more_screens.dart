import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import '../../services/api_constants.dart';
import '../../services/crm_api.dart';
import '../../state/crm_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import 'crm_lead_detail_screen.dart';
import 'crm_ui.dart';

CrmSession get _s => CrmSession.instance;
void _openLead(BuildContext c, String id) => Navigator.of(c).push(crmRoute(CrmLeadDetailScreen(leadId: id)));

// ===================================== ALERTS =====================================
class CrmAlertsScreen extends StatelessWidget {
  const CrmAlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return CrmAsync<List<J>>(
      loader: () async => asList(await CrmApi.instance.get('/alerts')),
      poll: const Duration(seconds: 30),
      builder: (ctx, items, refresh) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          CrmHeader(eyebrow: 'Notifications', title: 'Alerts', desc: '${items.length} things need attention'),
          if (items.isEmpty)
            const CrmEmpty(icon: CrmIcons.checkCircle, title: 'All clear', sub: 'No overdue follow-ups or waiting hot leads.')
          else
            for (final a in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: CrmCard(
                  onTap: sv(a['leadId']).isEmpty ? null : () => _openLead(context, sv(a['leadId'])),
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    CrmRoundAction(
                      icon: a['kind'] == 'hot' ? CrmIcons.flame : (a['kind'] == 'new' ? CrmIcons.sparkles : (a['kind'] == 'task' ? CrmIcons.tasks : CrmIcons.alert)),
                      color: a['severity'] == 'high' ? CrmC.rose : (a['severity'] == 'medium' ? CrmC.amber : CrmC.teal),
                      size: 42,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(sv(a['title']), style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
                        const SizedBox(height: 3),
                        Text(sv(a['text']), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12.5, color: AppColors.ink500, height: 1.35)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Text(timeAgo(a['at']), style: AppTheme.body(size: 10.5, color: AppColors.ink500)),
                  ]),
                ),
              ),
        ],
      ),
    );
  }
}

// ===================================== TEAM =====================================
class CrmTeamScreen extends StatefulWidget {
  const CrmTeamScreen({super.key});
  @override
  State<CrmTeamScreen> createState() => _TeamState();
}

class _TeamState extends State<CrmTeamScreen> {
  int _gen = 0;

  Future<void> _add() async {
    final name = TextEditingController(), email = TextEditingController(), pass = TextEditingController(), phone = TextEditingController(), branch = TextEditingController();
    String role = 'executive';
    String? err;
    bool busy = false;
    final ok = await crmSheet<bool>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => CrmSheetBody(
          title: 'Add team member',
          sub: 'They sign in to the CRM with these details',
          children: [
            TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: crmInput('Full name *', icon: CrmIcons.profile)),
            const SizedBox(height: 12),
            TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: crmInput('Email *', icon: CrmIcons.mail)),
            const SizedBox(height: 12),
            TextField(controller: pass, obscureText: true, decoration: crmInput('Password *', icon: CrmIcons.key)),
            const SizedBox(height: 12),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: crmInput('Phone', icon: CrmIcons.phone)),
            const SizedBox(height: 12),
            TextField(controller: branch, decoration: crmInput('Branch / location', icon: CrmIcons.pin)),
            const SizedBox(height: 14),
            Row(children: [
              for (final r in [('executive', 'Executive'), ('admin', 'CRM admin')]) CrmChip(label: r.$2, selected: role == r.$1, onTap: () => set(() => role = r.$1)),
            ]),
            if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: CrmC.rose))),
          ],
          footer: CrmButton(
            label: 'Add member',
            icon: CrmIcons.check,
            loading: busy,
            onTap: () async {
              set(() {
                busy = true;
                err = null;
              });
              try {
                await CrmApi.instance.post('/staff', body: {'name': name.text.trim(), 'email': email.text.trim(), 'password': pass.text, 'phone': phone.text.trim(), 'branch': branch.text.trim(), 'role': role});
                if (ctx.mounted) Navigator.pop(ctx, true);
              } on CrmApiException catch (e) {
                set(() {
                  busy = false;
                  err = e.message;
                });
              }
            },
          ),
        ),
      ),
    );
    if (ok == true && mounted) {
      crmToast(context, 'Team member added');
      setState(() => _gen++);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CrmC.bg(),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: CrmC.violet,
        foregroundColor: Colors.white,
        onPressed: _add,
        icon: const Icon(CrmIcons.addUser, size: 18),
        label: Text('Add member', style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: Colors.white)),
      ),
      body: CrmAsync<List<J>>(
        key: ValueKey(_gen),
        loader: () async => asList(await CrmApi.instance.get('/staff')),
        builder: (ctx, staff, refresh) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
          children: [
            CrmHeader(eyebrow: 'Team', title: 'Team & access', desc: '${staff.length} members'),
            for (final m in staff)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: CrmCard(
                  child: Column(children: [
                    Row(children: [
                      CrmAvatar(sv(m['name']), size: 46),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(sv(m['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 15, weight: FontWeight.w700, color: AppColors.ink900)),
                          const SizedBox(height: 3),
                          Text('${sv(m['role']) == 'admin' ? 'CRM admin' : 'Executive'} · ${sv(m['branch'])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12, color: AppColors.ink500)),
                        ]),
                      ),
                      Switch(
                        value: m['active'] != false,
                        activeColor: CrmC.violet,
                        onChanged: (v) async {
                          try {
                            await CrmApi.instance.patch('/staff/${sv(m['_id'])}', body: {'active': v});
                            await refresh();
                          } on CrmApiException catch (e) {
                            if (context.mounted) crmToast(context, e.message, error: true);
                          }
                        },
                      ),
                    ]),
                    const SizedBox(height: 12),
                    Row(children: [
                      for (final k in [('Leads', asMap(m['stats'])['total']), ('Open', asMap(m['stats'])['open']), ('Admitted', asMap(m['stats'])['won'])])
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            decoration: BoxDecoration(color: CrmC.violetSoft(), borderRadius: BorderRadius.circular(14)),
                            child: Column(children: [
                              Text('${nv(k.$2)}', style: AppTheme.display(size: 18, color: AppColors.ink900)),
                              Text(k.$1, style: AppTheme.body(size: 11, color: AppColors.ink500)),
                            ]),
                          ),
                        ),
                    ]),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ===================================== PERFORMANCE =====================================
class _Perf {
  final J live, plus, reports;
  _Perf(this.live, this.plus, this.reports);
}

class CrmPerformanceScreen extends StatelessWidget {
  const CrmPerformanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return CrmAsync<_Perf>(
      loader: () async {
        final r = await Future.wait([
          CrmApi.instance.get('/live'),
          CrmApi.instance.get('/dashboard/plus'),
          if (_s.isAdmin) CrmApi.instance.get('/reports'),
        ]);
        return _Perf(asMap(r[0]), asMap(r[1]), r.length > 2 ? asMap(r[2]) : {});
      },
      poll: const Duration(seconds: 20),
      builder: (ctx, p, refresh) {
        final goals = asMap(p.plus['goals']);
        final calls = asMap(goals['calls']);
        final adm = asMap(goals['admissions']);
        final hours = asList(p.plus['hours']);
        final maxH = hours.fold<num>(1, (a, b) => nv(b['n']) > a ? nv(b['n']) : a);
        final staff = asList(p.live['staff']);
        final conv = {for (final r in asList(p.reports['byStaff'])) sv(r['name']): r};
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            CrmHeader(eyebrow: 'Performance', title: _s.isAdmin ? 'Team performance' : 'My performance', desc: 'Targets, productivity and conversion'),
            CrmGrid(children: [
              CrmKpi(label: 'Touchpoints today', value: nv(calls['done']), icon: CrmIcons.phone, sub: 'target ${nv(calls['target'])}'),
              CrmKpi(label: 'Admissions · month', value: nv(adm['done']), icon: CrmIcons.trophy, colors: const [CrmC.amber, Color(0xFFB45309)], sub: 'target ${nv(adm['target'])}'),
            ]),
            const SizedBox(height: 16),
            CrmCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const CrmSectionTitle('Activity by hour', sub: 'Today'),
                SizedBox(
                  height: 90,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (final h in hours)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1),
                          child: FractionallySizedBox(
                            heightFactor: (nv(h['n']) / maxH).clamp(.04, 1).toDouble(),
                            child: Container(decoration: BoxDecoration(color: nv(h['n']) > 0 ? CrmC.violet : CrmC.soft(), borderRadius: BorderRadius.circular(3))),
                          ),
                        ),
                      ),
                  ]),
                ),
                const SizedBox(height: 6),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  for (final t in ['12a', '6a', '12p', '6p', '11p']) Text(t, style: AppTheme.body(size: 10, color: AppColors.ink500)),
                ]),
              ]),
            ),
            if (_s.isAdmin) ...[
              const SizedBox(height: 16),
              CrmCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const CrmSectionTitle('Leaderboard', sub: 'Admissions this month'),
                  for (int i = 0; i < staff.length; i++) ...[
                    Row(children: [
                      SizedBox(width: 24, child: Text('${i + 1}', style: AppTheme.display(size: 15, color: i == 0 ? CrmC.amber : AppColors.ink500))),
                      CrmAvatar(sv(staff[i]['name']), size: 36, presence: sv(staff[i]['presence'])),
                      const SizedBox(width: 10),
                      Expanded(child: Text(sv(staff[i]['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900))),
                      Text('${nv(staff[i]['monthWon'])}/${nv(staff[i]['monthTarget'])}', style: AppTheme.body(size: 12.5, weight: FontWeight.w700, color: CrmC.violet)),
                    ]),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(left: 24, bottom: 8),
                      child: Text(
                        'Today: ${nv(asMap(staff[i]['today'])['calls'])} calls · ${nv(asMap(staff[i]['today'])['chats'])} chats · conversion ${nv(asMap(conv[sv(staff[i]['name'])])['rate'])}%',
                        style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                      ),
                    ),
                    if (i != staff.length - 1) Divider(height: 14, color: CrmC.line()),
                  ],
                ]),
              ),
              const SizedBox(height: 16),
              CrmCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const CrmSectionTitle('Targets', sub: 'Daily touchpoints and monthly admissions'),
                  for (final m in staff)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(children: [
                        Expanded(child: Text(sv(m['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 13.5, weight: FontWeight.w600, color: AppColors.ink900))),
                        TextButton(onPressed: () => _editTargets(context, m, refresh), child: Text('${nv(m['target'])} · ${nv(m['monthTarget'])}  Edit')),
                      ]),
                    ),
                ]),
              ),
            ],
          ],
        );
      },
    );
  }

  Future<void> _editTargets(BuildContext context, J m, Future<void> Function() refresh) async {
    final t = TextEditingController(text: '${nv(m['target'])}');
    final a = TextEditingController(text: '${nv(m['monthTarget'])}');
    final ok = await crmSheet<bool>(
      context,
      builder: (ctx) => CrmSheetBody(
        title: sv(m['name']),
        sub: 'Update targets',
        children: [
          TextField(controller: t, keyboardType: TextInputType.number, decoration: crmInput('Daily touchpoint target', icon: CrmIcons.target)),
          const SizedBox(height: 12),
          TextField(controller: a, keyboardType: TextInputType.number, decoration: crmInput('Monthly admission target', icon: CrmIcons.trophy)),
        ],
        footer: CrmButton(label: 'Save targets', icon: CrmIcons.check, onTap: () => Navigator.pop(ctx, true)),
      ),
    );
    if (ok != true) return;
    try {
      await CrmApi.instance.patch('/staff/${sv(m['_id'])}', body: {'dailyCallTarget': int.tryParse(t.text) ?? 0, 'monthlyAdmissionTarget': int.tryParse(a.text) ?? 0});
      if (context.mounted) crmToast(context, 'Targets updated');
      await refresh();
    } on CrmApiException catch (e) {
      if (context.mounted) crmToast(context, e.message, error: true);
    }
  }
}

// ===================================== REPORTS =====================================
class CrmReportsScreen extends StatelessWidget {
  const CrmReportsScreen({super.key});

  Widget _section(String title, List<J> rows) {
    final max = rows.fold<num>(1, (a, b) => nv(b['total']) > a ? nv(b['total']) : a);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: CrmCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CrmSectionTitle(title),
          if (rows.isEmpty) Text('No data yet', style: AppTheme.body(size: 13, color: AppColors.ink500)),
          for (final r in rows.take(10))
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(children: [
                Row(children: [
                  Expanded(child: Text(sv(r['name']).isEmpty ? '—' : sv(r['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 13, weight: FontWeight.w600, color: AppColors.ink800))),
                  Text('${nv(r['total'])} leads · ${nv(r['won'])} admitted · ${nv(r['rate'])}%', style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                ]),
                const SizedBox(height: 6),
                CrmBar(nv(r['total']) / max, color: CrmC.violet, height: 7),
              ]),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CrmAsync<J>(
      loader: () async => asMap(await CrmApi.instance.get('/reports')),
      builder: (ctx, d, refresh) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          const CrmHeader(eyebrow: 'Reports', title: 'Insights', desc: 'View-only on mobile. Lead data cannot be exported from the app.'),
          _section('By executive', asList(d['byStaff'])),
          _section('By source', asList(d['bySource'])),
          _section('By college', asList(d['byCollege'])),
          _section('By branch', asList(d['byBranch'])),
          _section('By month', asList(d['byMonth'])),
        ],
      ),
    );
  }
}

// ===================================== ACTIVITY LOG =====================================
class CrmActivityScreen extends StatefulWidget {
  const CrmActivityScreen({super.key});
  @override
  State<CrmActivityScreen> createState() => _ActivityState();
}

class _ActivityState extends State<CrmActivityScreen> {
  String? _type;

  @override
  Widget build(BuildContext context) {
    return CrmAsync<List<J>>(
      key: ValueKey(_type),
      loader: () async => asList(await CrmApi.instance.get('/activity', query: {if (_type != null) 'type': _type!})),
      poll: const Duration(seconds: 10),
      builder: (ctx, items, refresh) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          const CrmHeader(eyebrow: 'Monitoring', title: 'Activity log', desc: 'Everything staff do on leads, live'),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              CrmChip(label: 'All', selected: _type == null, onTap: () => setState(() => _type = null)),
              for (final t in ['call', 'whatsapp', 'email', 'visit', 'status', 'note', 'followup'])
                CrmChip(label: t[0].toUpperCase() + t.substring(1), icon: CrmIcons.forLog(t), color: CrmIcons.forLogColor(t), selected: _type == t, onTap: () => setState(() => _type = t)),
            ]),
          ),
          const SizedBox(height: 14),
          if (items.isEmpty)
            const CrmEmpty(icon: CrmIcons.activity, title: 'No activity found')
          else
            for (final a in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: CrmCard(
                  onTap: () => _openLead(context, sv(a['leadId'])),
                  padding: const EdgeInsets.all(12),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    CrmRoundAction(icon: CrmIcons.forLog(sv(a['type'])), color: CrmIcons.forLogColor(sv(a['type'])), size: 36),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${sv(a['by'])} · ${sv(a['leadName'])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 13, weight: FontWeight.w700, color: AppColors.ink900)),
                        const SizedBox(height: 3),
                        Text(sv(a['text']), maxLines: 3, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12.5, color: AppColors.ink600, height: 1.35)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Text(timeAgo(a['at']), style: AppTheme.body(size: 10.5, color: AppColors.ink500)),
                  ]),
                ),
              ),
        ],
      ),
    );
  }
}

// ===================================== AUTOMATION =====================================
class CrmAutomationScreen extends StatefulWidget {
  const CrmAutomationScreen({super.key});
  @override
  State<CrmAutomationScreen> createState() => _AutomationState();
}

class _AutomationState extends State<CrmAutomationScreen> {
  int _gen = 0;

  Future<void> _add() async {
    final name = TextEditingController(), desc = TextEditingController(), hrs = TextEditingController(text: '24');
    String kind = 'assignment';
    final ok = await crmSheet<bool>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => CrmSheetBody(
          title: 'New automation',
          children: [
            Wrap(runSpacing: 8, children: [
              for (final k in [('assignment', 'Auto-assign'), ('followup', 'Auto follow-up'), ('status', 'On status change')]) CrmChip(label: k.$2, selected: kind == k.$1, onTap: () => set(() => kind = k.$1)),
            ]),
            const SizedBox(height: 14),
            TextField(controller: name, decoration: crmInput('Rule name', icon: CrmIcons.automation)),
            const SizedBox(height: 12),
            TextField(controller: desc, minLines: 2, maxLines: 3, decoration: crmInput('Description')),
            if (kind == 'followup') ...[
              const SizedBox(height: 12),
              TextField(controller: hrs, keyboardType: TextInputType.number, decoration: crmInput('Schedule after (hours)', icon: CrmIcons.clock)),
            ],
          ],
          footer: CrmButton(label: 'Create rule', icon: CrmIcons.check, onTap: () => Navigator.pop(ctx, true)),
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    try {
      await CrmApi.instance.post('/rules', body: {
        'name': name.text.trim(),
        'kind': kind,
        'description': desc.text.trim(),
        'config': kind == 'followup' ? {'afterHours': int.tryParse(hrs.text) ?? 24} : (kind == 'status' ? {'whenStatus': 'Interested'} : {}),
      });
      if (mounted) setState(() => _gen++);
    } on CrmApiException catch (e) {
      if (mounted) crmToast(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CrmC.bg(),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: CrmC.violet,
        foregroundColor: Colors.white,
        onPressed: _add,
        icon: const Icon(CrmIcons.plus, size: 18),
        label: Text('Rule', style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: Colors.white)),
      ),
      body: CrmAsync<List<J>>(
        key: ValueKey(_gen),
        loader: () async => asList(await CrmApi.instance.get('/rules')),
        builder: (ctx, rules, refresh) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
          children: [
            const CrmHeader(eyebrow: 'Automation', title: 'Smart rules', desc: 'Let the CRM assign and follow up for you'),
            if (rules.isEmpty) const CrmEmpty(icon: CrmIcons.automation, title: 'No rules yet'),
            for (final r in rules)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: CrmCard(
                  child: Row(children: [
                    const CrmRoundAction(icon: CrmIcons.automation, color: CrmC.amber, size: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(sv(r['name']), style: AppTheme.body(size: 14.5, weight: FontWeight.w700, color: AppColors.ink900)),
                        const SizedBox(height: 3),
                        Text('${sv(r['kind'])} · ran ${nv(r['runs'])} times', style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                        if (sv(r['description']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(sv(r['description']), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12, color: AppColors.ink600))),
                      ]),
                    ),
                    Column(children: [
                      Switch(
                        value: r['enabled'] == true,
                        activeColor: CrmC.violet,
                        onChanged: (v) async {
                          await CrmApi.instance.patch('/rules/${sv(r['_id'])}', body: {'enabled': v});
                          await refresh();
                        },
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(CrmIcons.trash, size: 17, color: CrmC.muted()),
                        onPressed: () async {
                          await CrmApi.instance.delete('/rules/${sv(r['_id'])}');
                          await refresh();
                        },
                      ),
                    ]),
                  ]),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ===================================== LEAD CAPTURE (QR) =====================================
class CrmCaptureScreen extends StatefulWidget {
  const CrmCaptureScreen({super.key});
  @override
  State<CrmCaptureScreen> createState() => _CaptureState();
}

class _CaptureState extends State<CrmCaptureScreen> {
  String _ch = 'qr';
  final _origin = TextEditingController(text: ApiConstants.fileBaseUrl);

  String get _url => '${_origin.text.trim().replaceAll(RegExp(r'/+$'), '')}/#/enquire?src=$_ch';

  @override
  void dispose() {
    _origin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        const CrmHeader(eyebrow: 'Lead capture', title: 'QR & enquiry link', desc: 'Anyone who scans it lands in the CRM as a new lead'),
        Row(children: [
          for (final c in [('qr', 'QR poster'), ('social', 'Social media'), ('referral', 'Referral')]) CrmChip(label: c.$2, selected: _ch == c.$1, onTap: () => setState(() => _ch = c.$1)),
        ]),
        const SizedBox(height: 14),
        CrmCard(
          child: Column(children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: CrmC.hero2, width: 3)),
              child: QrImageView(data: _url, size: 210, backgroundColor: Colors.white),
            ),
            const SizedBox(height: 14),
            Text('Scan to enquire', style: AppTheme.display(size: 16, color: AppColors.ink900)),
            const SizedBox(height: 14),
            TextField(controller: _origin, onChanged: (_) => setState(() {}), decoration: crmInput('Public site address', icon: CrmIcons.layers)),
            const SizedBox(height: 10),
            Text(_url, textAlign: TextAlign.center, style: AppTheme.mono(size: 11, color: AppColors.ink500)),
            const SizedBox(height: 14),
            CrmButton(label: 'Share link', icon: CrmIcons.send, onTap: () => Share.share(_url, subject: 'R06 Aerotech admission enquiry')),
          ]),
        ),
      ],
    );
  }
}

// ===================================== PROFILE =====================================
class CrmProfileScreen extends StatelessWidget {
  final VoidCallback onExit;
  const CrmProfileScreen({super.key, required this.onExit});

  Future<void> _password(BuildContext context) async {
    final cur = TextEditingController(), nw = TextEditingController(), again = TextEditingController();
    String? err;
    final ok = await crmSheet<bool>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => CrmSheetBody(
          title: 'Change password',
          children: [
            TextField(controller: cur, obscureText: true, decoration: crmInput('Current password', icon: CrmIcons.lock)),
            const SizedBox(height: 12),
            TextField(controller: nw, obscureText: true, decoration: crmInput('New password', icon: CrmIcons.key)),
            const SizedBox(height: 12),
            TextField(controller: again, obscureText: true, decoration: crmInput('Repeat new password', icon: CrmIcons.key)),
            if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: CrmC.rose))),
          ],
          footer: CrmButton(
            label: 'Update password',
            icon: CrmIcons.check,
            onTap: () async {
              if (nw.text.length < 6) return set(() => err = 'Use at least 6 characters');
              if (nw.text != again.text) return set(() => err = 'The two passwords do not match');
              try {
                await CrmApi.instance.patch('/me/password', body: {'current': cur.text, 'next': nw.text});
                if (ctx.mounted) Navigator.pop(ctx, true);
              } on CrmApiException catch (e) {
                set(() => err = e.message);
              }
            },
          ),
        ),
      ),
    );
    if (ok == true && context.mounted) crmToast(context, 'Password updated');
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        const CrmHeader(eyebrow: 'Account', title: 'My profile'),
        CrmCard(
          gradient: CrmC.heroGradient,
          child: Row(children: [
            CrmAvatar(s.name, size: 62),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.display(size: 19, weight: FontWeight.w700, color: Colors.white)),
                const SizedBox(height: 4),
                Text(s.isAdmin ? 'CRM admin' : 'Marketing executive', style: AppTheme.body(size: 12.5, color: Colors.white70)),
                if (s.email.isNotEmpty) Text(s.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12, color: Colors.white60)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        CrmCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const CrmRoundAction(icon: CrmIcons.shield, color: CrmC.green, size: 40),
              const SizedBox(width: 12),
              Expanded(child: Text('Data protection is on', style: AppTheme.body(size: 14.5, weight: FontWeight.w700, color: AppColors.ink900))),
            ]),
            const SizedBox(height: 12),
            for (final t in [
              if (!s.isAdmin) 'Lead phone numbers and e-mails are hidden from you',
              'Screenshots and screen recording are blocked',
              'Leads cannot be exported or downloaded from the app',
              'Every call and WhatsApp chat is logged to the lead',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(CrmIcons.check, size: 15, color: CrmC.green),
                  const SizedBox(width: 10),
                  Expanded(child: Text(t, style: AppTheme.body(size: 12.5, color: AppColors.ink700, height: 1.35))),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 14),
        if (!s.viaLms) CrmButton(label: 'Change password', icon: CrmIcons.key, outlined: true, onTap: () => _password(context)),
        if (!s.viaLms) const SizedBox(height: 12),
        CrmButton(label: s.viaLms ? 'Back to LMS' : 'Sign out', icon: CrmIcons.logout, color: CrmC.rose, onTap: onExit),
      ],
    );
  }
}
