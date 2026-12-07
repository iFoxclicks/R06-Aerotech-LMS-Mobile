import 'package:flutter/material.dart';
import '../../services/crm_api.dart';
import '../../state/crm_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import 'crm_dialer.dart';
import 'crm_ui.dart';

class CrmLeadDetailScreen extends StatefulWidget {
  final String leadId;
  const CrmLeadDetailScreen({super.key, required this.leadId});

  @override
  State<CrmLeadDetailScreen> createState() => _CrmLeadDetailScreenState();
}

class _CrmLeadDetailScreenState extends State<CrmLeadDetailScreen> {
  J? _lead;
  List<J> _staff = [];
  String? _error;
  bool _loading = true;
  int _tab = 0;
  String _logType = 'note';
  final _logCtl = TextEditingController();
  bool _busy = false;

  CrmSession get s => CrmSession.instance;
  String get _id => widget.leadId;

  @override
  void initState() {
    super.initState();
    _load();
    if (s.isAdmin) {
      CrmApi.instance.get('/staff').then((r) {
        if (mounted) setState(() => _staff = asList(r).where((e) => e['role'] == 'executive' && e['active'] != false).toList());
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _logCtl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final r = asMap(await CrmApi.instance.get('/leads/$_id'));
      if (!mounted) return;
      setState(() {
        _lead = r;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  /// Runs an update, shows a toast, then refreshes the lead.
  Future<void> _run(Future<dynamic> Function() fn, String ok) async {
    setState(() => _busy = true);
    try {
      await fn();
      if (mounted) crmToast(context, ok);
      await _load(silent: true);
    } on CrmApiException catch (e) {
      if (mounted) crmToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete this lead?'),
        content: const Text('The lead, its notes and follow-ups will be removed permanently.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete', style: TextStyle(color: CrmC.rose))),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await CrmApi.instance.delete('/leads/$_id');
      if (mounted) Navigator.pop(context);
    } on CrmApiException catch (e) {
      if (mounted) crmToast(context, e.message, error: true);
    }
  }

  Future<void> _assign() async {
    final cur = sv(asMap(_lead!['assignedTo'])['_id']);
    final pick = await crmSheet<String>(
      context,
      builder: (ctx) => CrmSheetBody(title: 'Assign lead', sub: 'Pick the executive who owns this lead', children: [
        CrmCard(
          onTap: () => Navigator.pop(ctx, ''),
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            const CrmRoundAction(icon: CrmIcons.close, color: CrmC.amber, size: 38),
            const SizedBox(width: 12),
            Expanded(child: Text('Unassigned', style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900))),
            if (cur.isEmpty) const Icon(CrmIcons.check, size: 18, color: CrmC.violet),
          ]),
        ),
        for (final e in _staff)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: CrmCard(
              onTap: () => Navigator.pop(ctx, sv(e['_id'])),
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                CrmAvatar(sv(e['name']), size: 38),
                const SizedBox(width: 12),
                Expanded(child: Text(sv(e['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900))),
                if (cur == sv(e['_id'])) const Icon(CrmIcons.check, size: 18, color: CrmC.violet),
              ]),
            ),
          ),
      ]),
    );
    if (pick == null) return;
    _run(() => CrmApi.instance.patch('/leads/$_id', body: {'assignedTo': pick.isEmpty ? null : pick}), 'Assignment updated');
  }

  Future<void> _addFollowUp() async {
    DateTime? when;
    String type = 'Call';
    final note = TextEditingController();
    final ok = await crmSheet<bool>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => CrmSheetBody(
          title: 'Schedule follow-up',
          children: [
            CrmCard(
              padding: const EdgeInsets.all(14),
              onTap: () async {
                final now = DateTime.now();
                final d = await showDatePicker(context: ctx, initialDate: when ?? now, firstDate: now, lastDate: now.add(const Duration(days: 365)));
                if (d == null || !ctx.mounted) return;
                final t = await showTimePicker(context: ctx, initialTime: TimeOfDay.fromDateTime(when ?? now.add(const Duration(hours: 2))));
                if (t == null) return;
                set(() => when = DateTime(d.year, d.month, d.day, t.hour, t.minute));
              },
              child: Row(children: [
                const CrmRoundAction(icon: CrmIcons.calendar, color: CrmC.amber, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(when == null ? 'Pick date & time' : fmtDateTime(when!.toIso8601String()),
                      style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
                ),
                Icon(CrmIcons.chevronRight, size: 18, color: CrmC.muted()),
              ]),
            ),
            const SizedBox(height: 14),
            Wrap(runSpacing: 8, children: [
              for (final t in ['Call', 'WhatsApp', 'Email', 'Visit', 'Meeting']) CrmChip(label: t, selected: type == t, onTap: () => set(() => type = t)),
            ]),
            const SizedBox(height: 14),
            TextField(controller: note, minLines: 2, maxLines: 4, decoration: crmInput('Note (optional)')),
          ],
          footer: CrmButton(
            label: 'Schedule',
            icon: CrmIcons.check,
            onTap: when == null ? null : () => Navigator.pop(ctx, true),
          ),
        ),
      ),
    );
    if (ok == true && when != null) {
      _run(() => CrmApi.instance.post('/leads/$_id/followups', body: {'dueAt': when!.toUtc().toIso8601String(), 'type': type, 'note': note.text.trim()}), 'Follow-up scheduled');
    }
  }

  Future<void> _log() async {
    final text = _logCtl.text.trim();
    if (text.isEmpty) return;
    await _run(() => CrmApi.instance.post('/leads/$_id/notes', body: {'type': _logType, 'text': text}), 'Logged');
    _logCtl.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CrmC.bg(),
      appBar: AppBar(
        backgroundColor: CrmC.bg(),
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(icon: const Icon(CrmIcons.chevronLeft), onPressed: () => Navigator.pop(context)),
        title: Text('Lead', style: AppTheme.display(size: 17, color: AppColors.ink900)),
        actions: [
          if (s.isAdmin && _lead != null)
            PopupMenuButton<String>(
              icon: const Icon(CrmIcons.more),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              onSelected: (v) {
                if (v == 'assign') _assign();
                if (v == 'delete') _delete();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'assign', child: Text('Assign to executive')),
                PopupMenuItem(value: 'delete', child: Text('Delete lead', style: TextStyle(color: CrmC.rose))),
              ],
            ),
        ],
      ),
      body: _loading
          ? const CrmSkeleton()
          : _error != null
              ? CrmError(message: _error!, onRetry: _load)
              : RefreshIndicator(color: CrmC.violet, onRefresh: () => _load(silent: true), child: _content()),
    );
  }

  Widget _content() {
    final l = _lead!;
    final status = sv(l['status']);
    final pr = sv(l['priority']);
    final phones = phonesOf(l);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 40),
      children: [
        // ---- hero ----
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(gradient: CrmC.heroGradient, borderRadius: BorderRadius.circular(24), boxShadow: CrmC.shadow(.18)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CrmAvatar(sv(l['name']), size: 58, ring: priorityColor(pr)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(sv(l['name']), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.display(size: 20, weight: FontWeight.w700, color: Colors.white)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    _heroPill(status, s.stageColor(status)),
                    _heroPill(pr, priorityColor(pr), icon: CrmIcons.flag),
                  ]),
                ]),
              ),
            ]),
            const SizedBox(height: 16),
            if (phones.isEmpty)
              Text('No phone number saved', style: AppTheme.body(size: 13, color: Colors.white70))
            else
              for (final p in phones)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(.09), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white.withOpacity(.12))),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.label, style: AppTheme.body(size: 11, weight: FontWeight.w600, color: Colors.white60)),
                        const SizedBox(height: 3),
                        Row(children: [
                          const Icon(CrmIcons.lock, size: 12, color: Color(0xFFC4B5FD)),
                          const SizedBox(width: 6),
                          Flexible(child: Text(p.shown, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.mono(size: 13.5, weight: FontWeight.w600, color: Colors.white))),
                        ]),
                      ]),
                    ),
                    CrmRoundAction(icon: CrmIcons.whatsapp, color: CrmC.green, size: 40, onTap: () => crmWhatsAppPhone(context, l, p).then((_) => _load(silent: true))),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () async {
                        if (await crmCallPhone(context, l, p)) _load(silent: true);
                      },
                      child: Container(
                        width: 48,
                        height: 40,
                        decoration: BoxDecoration(color: CrmC.green, borderRadius: BorderRadius.circular(14), boxShadow: [BoxShadow(color: CrmC.green.withOpacity(.4), blurRadius: 12)]),
                        child: const Icon(CrmIcons.phoneCall, size: 18, color: Colors.white),
                      ),
                    ),
                  ]),
                ),
            const SizedBox(height: 4),
            Row(children: [
              const Icon(CrmIcons.shield, size: 13, color: Color(0xFFE3BD8B)),
              const SizedBox(width: 6),
              Expanded(child: Text('Numbers are protected. Calls and chats are logged automatically.', style: AppTheme.body(size: 11, color: Colors.white54, height: 1.3))),
            ]),
          ]),
        ),
        const SizedBox(height: 18),

        // ---- stage mover ----
        Text('Stage', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink500)),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final st in s.stages)
              CrmChip(
                label: st.name,
                color: st.color,
                selected: status == st.name,
                onTap: _busy || status == st.name ? () {} : () => _run(() => CrmApi.instance.patch('/leads/$_id', body: {'status': st.name}), 'Moved to ${st.name}'),
              ),
          ]),
        ),
        const SizedBox(height: 18),

        // ---- tabs ----
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: CrmC.soft(), borderRadius: BorderRadius.circular(16)),
          child: Row(children: [
            for (final e in [(0, 'Overview'), (1, 'Timeline'), (2, 'Follow-ups')])
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _tab = e.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _tab == e.$1 ? CrmC.card() : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: _tab == e.$1 ? CrmC.shadow(.08) : null,
                    ),
                    child: Text(e.$2, style: AppTheme.body(size: 12.5, weight: FontWeight.w700, color: _tab == e.$1 ? CrmC.violet : AppColors.ink500)),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 16),
        if (_tab == 0) _overview(l),
        if (_tab == 1) _timeline(l),
        if (_tab == 2) _followUps(l),
      ],
    );
  }

  Widget _heroPill(String text, Color c, {IconData? icon}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: c.withOpacity(.25), borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 11, color: Colors.white), const SizedBox(width: 5)] else ...[CrmDot(c, size: 7), const SizedBox(width: 6)],
          Text(text, style: AppTheme.body(size: 11.5, weight: FontWeight.w700, color: Colors.white)),
        ]),
      );

  Widget _row(IconData icon, String label, String value, {Widget? trailing}) {
    if (value.isEmpty && trailing == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(color: CrmC.violetSoft(), borderRadius: BorderRadius.circular(11)),
          child: Icon(icon, size: 16, color: CrmC.violet),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: AppTheme.body(size: 11, weight: FontWeight.w600, color: AppColors.ink500)),
            const SizedBox(height: 2),
            Text(value, style: AppTheme.body(size: 13.5, weight: FontWeight.w600, color: AppColors.ink900, height: 1.35)),
          ]),
        ),
        if (trailing != null) trailing,
      ]),
    );
  }

  Widget _overview(J l) {
    final owner = asMap(l['assignedTo']);
    return Column(children: [
      CrmCard(
        child: Column(children: [
          _row(CrmIcons.mail, 'Email', sv(l['email'])),
          _row(CrmIcons.course, 'Course', sv(l['course'])),
          _row(CrmIcons.college, 'College', sv(l['college'])),
          _row(CrmIcons.pin, 'City', sv(l['city'])),
          _row(CrmIcons.layers, 'Source', sv(l['source']) + (sv(l['branch']).isEmpty ? '' : ' · ${sv(l['branch'])}')),
          if (sv(l['consultantName']).isNotEmpty) _row(CrmIcons.profile, 'Consultant', sv(l['consultantName'])),
          _row(CrmIcons.addUser, 'Owner', owner.isEmpty ? 'Unassigned' : sv(owner['name']),
              trailing: s.isAdmin ? TextButton(onPressed: _assign, child: const Text('Change')) : null),
          _row(CrmIcons.clock, 'Created', fmtDateTime(l['createdAt'])),
          _row(CrmIcons.phone, 'Last contacted', sv(l['lastContactedAt']).isEmpty ? 'Not yet' : timeAgo(l['lastContactedAt'])),
        ]),
      ),
      if (sv(l['enquiry']).isNotEmpty) ...[
        const SizedBox(height: 12),
        CrmCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ENQUIRY', style: AppTheme.mono(size: 10.5, weight: FontWeight.w600, color: CrmC.violet)),
            const SizedBox(height: 8),
            Text(sv(l['enquiry']), style: AppTheme.body(size: 13.5, color: AppColors.ink800, height: 1.5)),
          ]),
        ),
      ],
      const SizedBox(height: 12),
      CrmCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('PRIORITY', style: AppTheme.mono(size: 10.5, weight: FontWeight.w600, color: CrmC.violet)),
          const SizedBox(height: 10),
          Row(children: [
            for (final p in ['Hot', 'Warm', 'Cold'])
              CrmChip(
                label: p,
                color: priorityColor(p),
                selected: sv(l['priority']) == p,
                onTap: _busy || sv(l['priority']) == p ? () {} : () => _run(() => CrmApi.instance.patch('/leads/$_id', body: {'priority': p}), 'Priority updated'),
              ),
          ]),
        ]),
      ),
    ]);
  }

  Widget _timeline(J l) {
    final hist = asList(l['history']).reversed.toList();
    return Column(children: [
      CrmCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('LOG AN ACTIVITY', style: AppTheme.mono(size: 10.5, weight: FontWeight.w600, color: CrmC.violet)),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final t in [('note', 'Note'), ('call', 'Call'), ('whatsapp', 'WhatsApp'), ('email', 'Email'), ('visit', 'Visit')])
                CrmChip(label: t.$2, icon: CrmIcons.forLog(t.$1), selected: _logType == t.$1, color: CrmIcons.forLogColor(t.$1), onTap: () => setState(() => _logType = t.$1)),
            ]),
          ),
          const SizedBox(height: 10),
          TextField(controller: _logCtl, minLines: 2, maxLines: 4, textCapitalization: TextCapitalization.sentences, decoration: crmInput('What happened?')),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerRight, child: CrmButton(label: 'Add to timeline', icon: CrmIcons.send, compact: true, loading: _busy, onTap: _log)),
        ]),
      ),
      const SizedBox(height: 16),
      if (hist.isEmpty)
        const CrmEmpty(icon: CrmIcons.activity, title: 'No activity yet', sub: 'Calls, notes and stage changes will appear here.')
      else
        for (int i = 0; i < hist.length; i++) _timelineItem(hist[i], last: i == hist.length - 1),
    ]);
  }

  Widget _timelineItem(J h, {required bool last}) {
    final t = sv(h['type']);
    final c = CrmIcons.forLogColor(t);
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 40,
          child: Column(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: c.withOpacity(.14), shape: BoxShape.circle),
              child: Icon(CrmIcons.forLog(t), size: 15, color: c),
            ),
            if (!last) Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 4), color: CrmC.line())),
          ]),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16, left: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(sv(h['text']), style: AppTheme.body(size: 13.5, weight: FontWeight.w600, color: AppColors.ink900, height: 1.4)),
              const SizedBox(height: 4),
              Text('${sv(h['by'])} · ${timeAgo(h['at'])}', style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _followUps(J l) {
    final list = asList(l['followUps']);
    list.sort((a, b) {
      final ad = a['done'] == true ? 1 : 0, bd = b['done'] == true ? 1 : 0;
      if (ad != bd) return ad - bd;
      return sv(a['dueAt']).compareTo(sv(b['dueAt']));
    });
    return Column(children: [
      Align(alignment: Alignment.centerRight, child: CrmButton(label: 'Schedule follow-up', icon: CrmIcons.plus, compact: true, onTap: _addFollowUp)),
      const SizedBox(height: 14),
      if (list.isEmpty)
        const CrmEmpty(icon: CrmIcons.followups, title: 'No follow-ups', sub: 'Schedule the next touchpoint so this lead never goes cold.')
      else
        for (final f in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: CrmCard(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                CrmRoundAction(icon: CrmIcons.forLog(sv(f['type']).toLowerCase()), color: f['done'] == true ? CrmC.green : (isOverdue(f['dueAt']) ? CrmC.rose : CrmC.violet), size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${sv(f['type'])} · ${fmtDateTime(f['dueAt'])}',
                        style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900, height: 1.3)),
                    if (sv(f['note']).isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(sv(f['note']), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12, color: AppColors.ink500)),
                    ],
                    const SizedBox(height: 6),
                    if (f['done'] == true)
                      const CrmPill('Done', color: CrmC.green, icon: CrmIcons.check)
                    else if (isOverdue(f['dueAt']))
                      const CrmPill('Overdue', color: CrmC.rose, icon: CrmIcons.alert),
                  ]),
                ),
                if (f['done'] != true)
                  IconButton(
                    tooltip: 'Mark done',
                    onPressed: _busy ? null : () => _run(() => CrmApi.instance.patch('/leads/$_id/followups/${sv(f['_id'])}', body: {'done': true}), 'Follow-up completed'),
                    icon: const Icon(CrmIcons.checkCircle, color: CrmC.green),
                  ),
              ]),
            ),
          ),
    ]);
  }
}
