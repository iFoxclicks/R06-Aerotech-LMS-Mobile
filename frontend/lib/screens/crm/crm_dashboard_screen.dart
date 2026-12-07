import 'package:flutter/material.dart';
import '../../services/crm_api.dart';
import '../../state/crm_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import 'crm_dialer.dart';
import 'crm_lead_detail_screen.dart';
import 'crm_ui.dart';

class _Dash {
  final J dash, plus, live;
  _Dash(this.dash, this.plus, this.live);
}

class CrmDashboardScreen extends StatelessWidget {
  /// Lets quick tiles jump to another tab of the shell.
  final void Function(int tab)? onJump;
  const CrmDashboardScreen({super.key, this.onJump});

  Future<_Dash> _load() async {
    final r = await Future.wait([
      CrmApi.instance.get('/dashboard'),
      CrmApi.instance.get('/dashboard/plus'),
      CrmApi.instance.get('/live'),
    ]);
    return _Dash(asMap(r[0]), asMap(r[1]), asMap(r[2]));
  }

  @override
  Widget build(BuildContext context) {
    return CrmAsync<_Dash>(
      loader: _load,
      poll: const Duration(seconds: 20),
      builder: (ctx, d, refresh) => _View(d: d),
    );
  }
}

class _View extends StatelessWidget {
  final _Dash d;
  const _View({required this.d});

  CrmSession get s => CrmSession.instance;

  void _open(BuildContext c, String id) => Navigator.of(c).push(crmRoute(CrmLeadDetailScreen(leadId: id)));

  @override
  Widget build(BuildContext context) {
    final t = asMap(d.dash['totals']);
    final goals = asMap(d.plus['goals']);
    final calls = asMap(goals['calls']);
    final adm = asMap(goals['admissions']);
    final trend = asList(d.dash['trend']).map((e) => nv(e['leads'])).toList();
    final funnel = asList(d.dash['funnel']);
    final sources = asList(d.dash['sources']);
    final upcoming = asList(d.dash['upcoming']);
    final hot = asList(d.plus['hotLeads']);
    final staff = asList(d.live['staff']);
    final feed = asList(d.live['feed']);
    final maxF = funnel.fold<num>(1, (a, b) => nv(b['count']) > a ? nv(b['count']) : a);
    const palette = [CrmC.violet, CrmC.teal, CrmC.green, CrmC.amber, CrmC.rose, CrmC.indigo, Color(0xFFEC4899), Color(0xFF14B8A6)];

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        // ---- hero ----
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(gradient: CrmC.heroGradient, borderRadius: BorderRadius.circular(26), boxShadow: CrmC.shadow(.2)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(greeting().toUpperCase(), style: AppTheme.mono(size: 10.5, weight: FontWeight.w600, color: const Color(0xFFE3BD8B))),
            const SizedBox(height: 4),
            Text(s.name.isEmpty ? 'Welcome' : s.name.split(' ').first,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.display(size: 26, weight: FontWeight.w700, color: Colors.white)),
            const SizedBox(height: 4),
            Text(s.isAdmin ? 'Here is how the whole team is doing right now.' : 'Here is your day at a glance.',
                style: AppTheme.body(size: 12.5, color: Colors.white70)),
            const SizedBox(height: 18),
            Row(children: [
              Expanded(child: _goal('Touchpoints today', nv(calls['done']), nv(calls['target']), const Color(0xFFA78BFA))),
              const SizedBox(width: 12),
              Expanded(child: _goal('Admissions this month', nv(adm['done']), nv(adm['target']), const Color(0xFFE3BD8B))),
            ]),
          ]),
        ),
        const SizedBox(height: 16),

        // ---- KPIs ----
        CrmGrid(children: [
          CrmKpi(label: s.isAdmin ? 'Total leads' : 'My leads', value: nv(t['total']), icon: CrmIcons.leads, sub: '${nv(t['open'])} open'),
          CrmKpi(label: 'New today', value: nv(t['newToday']), icon: CrmIcons.sparkles, colors: const [CrmC.teal, Color(0xFF0369A1)], sub: 'yesterday ${nv(d.plus['newYesterday'])}'),
          CrmKpi(label: 'Admitted', value: nv(t['won']), icon: CrmIcons.trophy, colors: const [CrmC.green, Color(0xFF047857)], sub: '${nv(t['conversion'])}% conversion'),
          CrmKpi(label: 'Due today', value: nv(t['dueToday']), icon: CrmIcons.followups, colors: const [CrmC.amber, Color(0xFFB45309)], sub: '${nv(t['overdue'])} overdue'),
        ]),
        if (s.isAdmin && nv(d.plus['unassigned']) > 0) ...[
          const SizedBox(height: 12),
          CrmCard(
            borderColor: CrmC.amber.withOpacity(.5),
            child: Row(children: [
              const CrmRoundAction(icon: CrmIcons.alert, color: CrmC.amber, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Text('${nv(d.plus['unassigned'])} open leads have no owner yet',
                    style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900)),
              ),
            ]),
          ),
        ],
        const SizedBox(height: 18),

        // ---- trend ----
        CrmCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CrmSectionTitle('Lead flow', sub: 'New leads, last 14 days', trailing: CrmPill('${trend.fold<num>(0, (a, b) => a + b)} total', color: CrmC.violet)),
            CrmSparkline(trend),
          ]),
        ),
        const SizedBox(height: 16),

        // ---- live team (admin) ----
        if (s.isAdmin && staff.isNotEmpty) ...[
          CrmCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CrmSectionTitle('Team live', sub: 'Presence and today\'s activity', trailing: const CrmPill('LIVE', color: CrmC.green)),
              for (final m in staff) _staffRow(m),
            ]),
          ),
          const SizedBox(height: 16),
        ],

        // ---- funnel ----
        CrmCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const CrmSectionTitle('Pipeline funnel', sub: 'Leads by stage'),
            for (final f in funnel)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(children: [
                  Row(children: [
                    CrmDot(s.stageColor(sv(f['name']))),
                    const SizedBox(width: 8),
                    Expanded(child: Text(sv(f['name']), style: AppTheme.body(size: 13, weight: FontWeight.w600, color: AppColors.ink800))),
                    Text('${nv(f['count'])}', style: AppTheme.display(size: 14, color: AppColors.ink900)),
                  ]),
                  const SizedBox(height: 6),
                  CrmBar(nv(f['count']) / maxF, color: s.stageColor(sv(f['name']))),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 16),

        // ---- sources ----
        if (sources.isNotEmpty)
          CrmCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const CrmSectionTitle('Where leads come from', sub: 'By source'),
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                CrmDonut(
                  size: 120,
                  parts: [for (int i = 0; i < sources.length; i++) MapEntry(palette[i % palette.length], nv(sources[i]['value']).toDouble())],
                  center: Text('${nv(t['total'])}', style: AppTheme.display(size: 20, color: AppColors.ink900)),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(children: [
                    for (int i = 0; i < sources.length && i < 6; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(children: [
                          CrmDot(palette[i % palette.length]),
                          const SizedBox(width: 8),
                          Expanded(child: Text(sv(sources[i]['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12, color: AppColors.ink700))),
                          Text('${nv(sources[i]['value'])}', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink900)),
                        ]),
                      ),
                  ]),
                ),
              ]),
            ]),
          ),
        const SizedBox(height: 16),

        // ---- hot leads ----
        CrmCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const CrmSectionTitle('Hot leads', sub: 'Most likely to convert'),
            if (hot.isEmpty)
              Text('No hot leads right now.', style: AppTheme.body(size: 13, color: AppColors.ink500))
            else
              for (final h in hot)
                InkWell(
                  onTap: () => _open(context, sv(h['_id'])),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      CrmAvatar(sv(h['name']), size: 40, ring: CrmC.rose),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(sv(h['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
                          const SizedBox(height: 2),
                          Text('${sv(h['status'])}${s.isAdmin ? ' · ${sv(h['owner'])}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                        ]),
                      ),
                      CrmRoundAction(
                        icon: CrmIcons.phone,
                        color: CrmC.violet,
                        size: 38,
                        onTap: () => crmStartCall(context, h),
                      ),
                    ]),
                  ),
                ),
          ]),
        ),
        const SizedBox(height: 16),

        // ---- upcoming ----
        CrmCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const CrmSectionTitle('Next follow-ups', sub: 'Coming up'),
            if (upcoming.isEmpty)
              Text('You are all caught up.', style: AppTheme.body(size: 13, color: AppColors.ink500))
            else
              for (final u in upcoming)
                InkWell(
                  onTap: () => _open(context, sv(u['leadId'])),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      CrmRoundAction(icon: CrmIcons.forLog(sv(u['type']).toLowerCase()), color: isOverdue(u['dueAt']) ? CrmC.rose : CrmC.violet, size: 38),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(sv(u['leadName']), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
                          const SizedBox(height: 2),
                          Text('${sv(u['type'])} · ${fmtDateTime(u['dueAt'])}', maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: AppTheme.body(size: 11.5, weight: FontWeight.w600, color: isOverdue(u['dueAt']) ? CrmC.rose : AppColors.ink500)),
                        ]),
                      ),
                      Icon(CrmIcons.chevronRight, size: 16, color: CrmC.muted()),
                    ]),
                  ),
                ),
          ]),
        ),

        // ---- feed ----
        if (feed.isNotEmpty) ...[
          const SizedBox(height: 16),
          CrmCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CrmSectionTitle(s.isAdmin ? 'Live activity' : 'My recent activity', sub: 'Updates every few seconds'),
              for (final f in feed.take(8))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    CrmRoundAction(icon: CrmIcons.forLog(sv(f['type'])), color: CrmIcons.forLogColor(sv(f['type'])), size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${sv(f['by'])} · ${sv(f['leadName'])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12.5, weight: FontWeight.w700, color: AppColors.ink900)),
                        const SizedBox(height: 2),
                        Text(sv(f['text']), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12, color: AppColors.ink600, height: 1.35)),
                      ]),
                    ),
                    const SizedBox(width: 6),
                    Text(timeAgo(f['at']), style: AppTheme.body(size: 10.5, color: AppColors.ink500)),
                  ]),
                ),
            ]),
          ),
        ],
      ],
    );
  }

  Widget _goal(String label, num done, num target, Color c) {
    final v = target > 0 ? (done / target).toDouble() : 0.0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white.withOpacity(.08), borderRadius: BorderRadius.circular(18), border: Border.all(color: Colors.white.withOpacity(.1))),
      child: Row(children: [
        CrmRing(
          value: v,
          size: 54,
          stroke: 6,
          color: c,
          center: Text('${(v * 100).round()}%', style: AppTheme.body(size: 11, weight: FontWeight.w800, color: Colors.white)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$done / $target', style: AppTheme.display(size: 16, weight: FontWeight.w700, color: Colors.white)),
            const SizedBox(height: 2),
            Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 10.5, color: Colors.white60, height: 1.25)),
          ]),
        ),
      ]),
    );
  }

  Widget _staffRow(J m) {
    final today = asMap(m['today']);
    final target = nv(m['target']);
    final touches = nv(today['touches']);
    final last = asMap(m['last']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CrmAvatar(sv(m['name']), size: 42, presence: sv(m['presence'])),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(sv(m['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900))),
              Text('$touches / $target', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: CrmC.violet)),
            ]),
            const SizedBox(height: 6),
            CrmBar(target > 0 ? (touches / target).toDouble() : 0, color: CrmC.violet, height: 6),
            const SizedBox(height: 6),
            Text(
              last.isEmpty ? 'No activity yet' : '${sv(last['leadName'])} · ${sv(last['text'])}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.body(size: 11.5, color: AppColors.ink500),
            ),
          ]),
        ),
      ]),
    );
  }
}
