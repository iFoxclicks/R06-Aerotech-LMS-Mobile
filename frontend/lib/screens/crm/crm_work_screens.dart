import 'package:flutter/material.dart';
import '../../services/crm_api.dart';
import '../../state/crm_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import 'crm_dialer.dart';
import 'crm_lead_detail_screen.dart';
import 'crm_ui.dart';

CrmSession get _s => CrmSession.instance;
void _openLead(BuildContext c, String id) => Navigator.of(c).push(crmRoute(CrmLeadDetailScreen(leadId: id)));

// =====================================================================================
// PIPELINE: one swipeable column per stage, move a lead with one tap
// =====================================================================================
class CrmPipelineScreen extends StatelessWidget {
  const CrmPipelineScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return CrmAsync<List<J>>(
      loader: () async => asList(await CrmApi.instance.get('/leads')),
      builder: (ctx, leads, refresh) => _Board(leads: leads, refresh: refresh),
    );
  }
}

class _Board extends StatefulWidget {
  final List<J> leads;
  final Future<void> Function() refresh;
  const _Board({required this.leads, required this.refresh});
  @override
  State<_Board> createState() => _BoardState();
}

class _BoardState extends State<_Board> {
  final _pc = PageController(viewportFraction: .88);
  int _page = 0;

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  Future<void> _move(J lead) async {
    final cur = sv(lead['status']);
    final to = await crmSheet<String>(
      context,
      builder: (ctx) => CrmSheetBody(title: 'Move ${sv(lead['name'])}', sub: 'Choose the new stage', children: [
        for (final st in _s.stages)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: CrmCard(
              onTap: () => Navigator.pop(ctx, st.name),
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                CrmDot(st.color, size: 12),
                const SizedBox(width: 12),
                Expanded(child: Text(st.name, style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900))),
                if (st.name == cur) const Icon(CrmIcons.check, size: 18, color: CrmC.violet),
              ]),
            ),
          ),
      ]),
    );
    if (to == null || to == cur) return;
    try {
      await CrmApi.instance.patch('/leads/${sv(lead['_id'])}', body: {'status': to});
      if (mounted) crmToast(context, '${sv(lead['name'])} moved to $to');
      await widget.refresh();
    } on CrmApiException catch (e) {
      if (mounted) crmToast(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stages = _s.stages;
    if (stages.isEmpty) return const CrmEmpty(icon: CrmIcons.pipeline, title: 'Pipeline not set up');
    return Column(children: [
      const CrmHeader(eyebrow: 'Pipeline', title: 'Stage board', desc: 'Swipe across stages. Tap Move to progress a lead.'),
      SizedBox(
        height: 40,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            for (int i = 0; i < stages.length; i++)
              CrmChip(
                label: '${stages[i].name} ${widget.leads.where((l) => l['status'] == stages[i].name).length}',
                color: stages[i].color,
                selected: _page == i,
                onTap: () => _pc.animateToPage(i, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic),
              ),
          ],
        ),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: PageView.builder(
          controller: _pc,
          itemCount: stages.length,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (_, i) {
            final st = stages[i];
            final items = widget.leads.where((l) => l['status'] == st.name).toList();
            return Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 12),
              child: Container(
                decoration: BoxDecoration(color: st.color.withOpacity(.07), borderRadius: BorderRadius.circular(22), border: Border.all(color: st.color.withOpacity(.25))),
                child: Column(children: [
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      CrmDot(st.color, size: 11),
                      const SizedBox(width: 10),
                      Expanded(child: Text(st.name, style: AppTheme.display(size: 16, color: AppColors.ink900))),
                      CrmPill('${items.length}', color: st.color),
                    ]),
                  ),
                  Expanded(
                    child: items.isEmpty
                        ? const Center(child: Text('No leads here'))
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
                            itemCount: items.length,
                            itemBuilder: (_, k) {
                              final l = items[k];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: CrmCard(
                                  onTap: () => _openLead(context, sv(l['_id'])),
                                  padding: const EdgeInsets.all(12),
                                  child: Row(children: [
                                    CrmAvatar(sv(l['name']), size: 38, ring: priorityColor(sv(l['priority']))),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                        Text(sv(l['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900)),
                                        const SizedBox(height: 3),
                                        Text(sv(l['course']).isEmpty ? sv(l['source']) : sv(l['course']), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                                      ]),
                                    ),
                                    TextButton(onPressed: () => _move(l), child: const Text('Move')),
                                  ]),
                                ),
                              );
                            },
                          ),
                  ),
                ]),
              ),
            );
          },
        ),
      ),
    ]);
  }
}

// =====================================================================================
// FOLLOW-UPS (+ calendar)
// =====================================================================================
class CrmFollowUpsScreen extends StatefulWidget {
  const CrmFollowUpsScreen({super.key});
  @override
  State<CrmFollowUpsScreen> createState() => _FollowUpsState();
}

class _FUData {
  final List<J> fu, tasks;
  _FUData(this.fu, this.tasks);
}

class _FollowUpsState extends State<CrmFollowUpsScreen> {
  String _f = 'today';
  bool _cal = false;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime _day = DateTime.now();

  Future<_FUData> _load() async {
    final r = await Future.wait([CrmApi.instance.get('/followups'), CrmApi.instance.get('/tasks')]);
    return _FUData(asList(r[0]), asList(r[1]));
  }

  bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> _done(J f, Future<void> Function() refresh) async {
    try {
      await CrmApi.instance.patch('/leads/${sv(f['leadId'])}/followups/${sv(f['_id'])}', body: {'done': true});
      if (mounted) crmToast(context, 'Marked as done');
      await refresh();
    } on CrmApiException catch (e) {
      if (mounted) crmToast(context, e.message, error: true);
    }
  }

  Widget _tile(J f, Future<void> Function() refresh) {
    final done = f['done'] == true;
    final over = !done && isOverdue(f['dueAt']);
    final c = done ? CrmC.green : (over ? CrmC.rose : CrmC.violet);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CrmCard(
        onTap: () => _openLead(context, sv(f['leadId'])),
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          CrmRoundAction(icon: CrmIcons.forLog(sv(f['type']).toLowerCase()), color: c, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(sv(f['leadName']), maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 14.5, weight: FontWeight.w700, color: AppColors.ink900)),
              const SizedBox(height: 3),
              Text('${sv(f['type'])} · ${fmtDateTime(f['dueAt'])}', style: AppTheme.body(size: 12, weight: FontWeight.w600, color: over ? CrmC.rose : AppColors.ink500)),
              if (sv(f['note']).isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(sv(f['note']), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
              ],
              if (_s.isAdmin) ...[
                const SizedBox(height: 4),
                Text(sv(f['owner']), style: AppTheme.body(size: 11, weight: FontWeight.w700, color: CrmC.violet)),
              ],
            ]),
          ),
          if (!done) IconButton(tooltip: 'Done', onPressed: () => _done(f, refresh), icon: const Icon(CrmIcons.checkCircle, color: CrmC.green)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CrmAsync<_FUData>(
      loader: _load,
      poll: const Duration(seconds: 60),
      builder: (ctx, d, refresh) {
        final all = d.fu;
        final pending = all.where((f) => f['done'] != true).toList();
        final lists = {
          'overdue': pending.where((f) => isOverdue(f['dueAt'])).toList(),
          'today': pending.where((f) => isToday(f['dueAt'])).toList(),
          'upcoming': pending.where((f) => !isOverdue(f['dueAt']) && !isToday(f['dueAt'])).toList(),
          'done': all.where((f) => f['done'] == true).toList().reversed.toList(),
        };
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
          children: [
            CrmHeader(
              eyebrow: 'Follow-ups',
              title: _cal ? 'Calendar' : 'Follow-ups',
              desc: '${lists['overdue']!.length} overdue · ${lists['today']!.length} today',
              action: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: CrmC.soft(), borderRadius: BorderRadius.circular(12)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (final e in [(false, CrmIcons.followups), (true, CrmIcons.calendar)])
                    GestureDetector(
                      onTap: () => setState(() => _cal = e.$1),
                      child: Container(
                        width: 38,
                        height: 34,
                        decoration: BoxDecoration(color: _cal == e.$1 ? CrmC.violet : Colors.transparent, borderRadius: BorderRadius.circular(10)),
                        child: Icon(e.$2, size: 17, color: _cal == e.$1 ? Colors.white : CrmC.muted()),
                      ),
                    ),
                ]),
              ),
            ),
            if (!_cal) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final k in [('overdue', 'Overdue', CrmC.rose), ('today', 'Today', CrmC.violet), ('upcoming', 'Upcoming', CrmC.teal), ('done', 'Done', CrmC.green)])
                    CrmChip(label: '${k.$2} ${lists[k.$1]!.length}', color: k.$3, selected: _f == k.$1, onTap: () => setState(() => _f = k.$1)),
                ]),
              ),
              const SizedBox(height: 14),
              if (lists[_f]!.isEmpty)
                const CrmEmpty(icon: CrmIcons.followups, title: 'Nothing here', sub: 'Follow-ups you schedule from a lead will show up in this list.')
              else
                for (final f in lists[_f]!) _tile(f, refresh),
            ] else
              ..._calendar(d, refresh),
          ],
        );
      },
    );
  }

  List<Widget> _calendar(_FUData d, Future<void> Function() refresh) {
    final first = DateTime(_month.year, _month.month, 1);
    final days = DateTime(_month.year, _month.month + 1, 0).day;
    final lead = first.weekday % 7; // Sunday first
    const names = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    int count(DateTime dt) =>
        d.fu.where((f) => f['done'] != true && pd(f['dueAt']) != null && _sameDay(pd(f['dueAt'])!, dt)).length +
        d.tasks.where((t) => t['status'] != 'Done' && pd(t['dueAt']) != null && _sameDay(pd(t['dueAt'])!, dt)).length;
    final dayFu = d.fu.where((f) => pd(f['dueAt']) != null && _sameDay(pd(f['dueAt'])!, _day)).toList();
    final dayTasks = d.tasks.where((t) => pd(t['dueAt']) != null && _sameDay(pd(t['dueAt'])!, _day)).toList();
    return [
      CrmCard(
        child: Column(children: [
          Row(children: [
            IconButton(onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)), icon: const Icon(CrmIcons.chevronLeft)),
            Expanded(child: Text('${names[_month.month - 1]} ${_month.year}', textAlign: TextAlign.center, style: AppTheme.display(size: 16, color: AppColors.ink900))),
            IconButton(onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1)), icon: const Icon(CrmIcons.chevronRight)),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            for (final w in ['S', 'M', 'T', 'W', 'T', 'F', 'S'])
              Expanded(child: Center(child: Text(w, style: AppTheme.body(size: 11, weight: FontWeight.w700, color: AppColors.ink500)))),
          ]),
          const SizedBox(height: 6),
          for (int r = 0; r < ((lead + days + 6) ~/ 7); r++)
            Row(children: [
              for (int c = 0; c < 7; c++)
                Expanded(
                  child: Builder(builder: (_) {
                    final n = r * 7 + c - lead + 1;
                    if (n < 1 || n > days) return const SizedBox(height: 46);
                    final dt = DateTime(_month.year, _month.month, n);
                    final sel = _sameDay(dt, _day);
                    final today = _sameDay(dt, DateTime.now());
                    final k = count(dt);
                    return GestureDetector(
                      onTap: () => setState(() => _day = dt),
                      child: Container(
                        height: 42,
                        margin: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: sel ? CrmC.violet : (today ? CrmC.violetSoft() : Colors.transparent),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text('$n', style: AppTheme.body(size: 13, weight: FontWeight.w700, color: sel ? Colors.white : AppColors.ink800)),
                          const SizedBox(height: 3),
                          if (k > 0) CrmDot(sel ? Colors.white : CrmC.amber, size: 5) else const SizedBox(height: 5),
                        ]),
                      ),
                    );
                  }),
                ),
            ]),
        ]),
      ),
      const SizedBox(height: 16),
      Text('${fmtDate(_day.toIso8601String())}', style: AppTheme.display(size: 15, color: AppColors.ink900)),
      const SizedBox(height: 10),
      if (dayFu.isEmpty && dayTasks.isEmpty)
        const CrmEmpty(icon: CrmIcons.calendar, title: 'A free day', sub: 'No follow-ups or tasks on this date.')
      else ...[
        for (final f in dayFu) _tile(f, refresh),
        for (final t in dayTasks)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: CrmCard(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                const CrmRoundAction(icon: CrmIcons.tasks, color: CrmC.amber, size: 42),
                const SizedBox(width: 12),
                Expanded(child: Text(sv(t['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900))),
                CrmPill(sv(t['status']), color: t['status'] == 'Done' ? CrmC.green : CrmC.amber),
              ]),
            ),
          ),
      ],
    ];
  }
}

// =====================================================================================
// TASKS
// =====================================================================================
class CrmTasksScreen extends StatefulWidget {
  const CrmTasksScreen({super.key});
  @override
  State<CrmTasksScreen> createState() => _TasksState();
}

class _TasksState extends State<CrmTasksScreen> {
  String _f = 'Todo';
  int _gen = 0;

  Future<void> _set(J t, String status, Future<void> Function() refresh) async {
    try {
      await CrmApi.instance.patch('/tasks/${sv(t['_id'])}', body: {'status': status});
      await refresh();
    } on CrmApiException catch (e) {
      if (mounted) crmToast(context, e.message, error: true);
    }
  }

  Future<void> _add() async {
    final title = TextEditingController();
    final desc = TextEditingController();
    DateTime? due;
    String pr = 'Medium';
    String? assign;
    List<J> staff = [];
    if (_s.isAdmin) {
      try {
        staff = asList(await CrmApi.instance.get('/staff')).where((e) => e['role'] == 'executive' && e['active'] != false).toList();
      } catch (_) {}
    }
    if (!mounted) return;
    String? err;
    final ok = await crmSheet<bool>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => CrmSheetBody(
          title: 'New task',
          children: [
            TextField(controller: title, textCapitalization: TextCapitalization.sentences, decoration: crmInput('Task title *', icon: CrmIcons.tasks)),
            const SizedBox(height: 12),
            TextField(controller: desc, minLines: 2, maxLines: 4, decoration: crmInput('Details')),
            const SizedBox(height: 12),
            CrmCard(
              padding: const EdgeInsets.all(14),
              onTap: () async {
                final now = DateTime.now();
                final d = await showDatePicker(context: ctx, initialDate: due ?? now, firstDate: now.subtract(const Duration(days: 1)), lastDate: now.add(const Duration(days: 365)));
                if (d == null || !ctx.mounted) return;
                final t = await showTimePicker(context: ctx, initialTime: const TimeOfDay(hour: 17, minute: 0));
                set(() => due = DateTime(d.year, d.month, d.day, t?.hour ?? 17, t?.minute ?? 0));
              },
              child: Row(children: [
                const CrmRoundAction(icon: CrmIcons.calendar, color: CrmC.amber, size: 38),
                const SizedBox(width: 12),
                Expanded(child: Text(due == null ? 'Due date & time' : fmtDateTime(due!.toIso8601String()), style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900))),
              ]),
            ),
            const SizedBox(height: 12),
            Row(children: [
              for (final p in ['High', 'Medium', 'Low'])
                CrmChip(label: p, color: p == 'High' ? CrmC.rose : (p == 'Low' ? CrmC.teal : CrmC.amber), selected: pr == p, onTap: () => set(() => pr = p)),
            ]),
            if (_s.isAdmin) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                value: assign,
                isExpanded: true,
                decoration: crmInput('Assign to', icon: CrmIcons.addUser),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Myself')),
                  for (final e in staff) DropdownMenuItem<String?>(value: sv(e['_id']), child: Text(sv(e['name']), overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => set(() => assign = v),
              ),
            ],
            if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: CrmC.rose))),
          ],
          footer: CrmButton(
            label: 'Create task',
            icon: CrmIcons.check,
            onTap: () async {
              if (title.text.trim().isEmpty) {
                set(() => err = 'Give the task a title');
                return;
              }
              try {
                await CrmApi.instance.post('/tasks', body: {
                  'title': title.text.trim(),
                  'description': desc.text.trim(),
                  'dueAt': (due ?? DateTime.now().add(const Duration(days: 1))).toUtc().toIso8601String(),
                  'priority': pr,
                  'assignedTo': assign,
                });
                if (ctx.mounted) Navigator.pop(ctx, true);
              } on CrmApiException catch (e) {
                set(() => err = e.message);
              }
            },
          ),
        ),
      ),
    );
    if (ok == true && mounted) {
      crmToast(context, 'Task created');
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
        icon: const Icon(CrmIcons.plus, size: 18),
        label: Text('Task', style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: Colors.white)),
      ),
      body: CrmAsync<List<J>>(
        key: ValueKey(_gen),
        loader: () async => asList(await CrmApi.instance.get('/tasks')),
        builder: (ctx, tasks, refresh) {
          final list = tasks.where((t) => t['status'] == _f).toList();
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
            children: [
              CrmHeader(eyebrow: 'Tasks', title: _s.isAdmin ? 'Team tasks' : 'My tasks', desc: '${tasks.where((t) => t['status'] != 'Done').length} open'),
              Row(children: [
                for (final k in ['Todo', 'In Progress', 'Done'])
                  CrmChip(label: '$k ${tasks.where((t) => t['status'] == k).length}', selected: _f == k, onTap: () => setState(() => _f = k)),
              ]),
              const SizedBox(height: 14),
              if (list.isEmpty)
                const CrmEmpty(icon: CrmIcons.tasks, title: 'No tasks here', sub: 'Create a task to keep track of your to-dos.')
              else
                for (final t in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: CrmCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(sv(t['title']), style: AppTheme.body(size: 14.5, weight: FontWeight.w700, color: AppColors.ink900, height: 1.3))),
                          CrmPill(sv(t['priority']), color: t['priority'] == 'High' ? CrmC.rose : (t['priority'] == 'Low' ? CrmC.teal : CrmC.amber)),
                        ]),
                        if (sv(t['description']).isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(sv(t['description']), maxLines: 3, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12.5, color: AppColors.ink500, height: 1.4)),
                        ],
                        const SizedBox(height: 10),
                        Row(children: [
                          Icon(CrmIcons.clock, size: 13, color: isOverdue(t['dueAt']) && t['status'] != 'Done' ? CrmC.rose : CrmC.muted()),
                          const SizedBox(width: 6),
                          Expanded(child: Text(fmtDateTime(t['dueAt']), style: AppTheme.body(size: 12, weight: FontWeight.w600, color: isOverdue(t['dueAt']) && t['status'] != 'Done' ? CrmC.rose : AppColors.ink500))),
                          if (t['status'] == 'Todo') TextButton(onPressed: () => _set(t, 'In Progress', refresh), child: const Text('Start')),
                          if (t['status'] != 'Done') TextButton(onPressed: () => _set(t, 'Done', refresh), child: const Text('Complete')),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () async {
                              await CrmApi.instance.delete('/tasks/${sv(t['_id'])}');
                              await refresh();
                            },
                            icon: Icon(CrmIcons.trash, size: 17, color: CrmC.muted()),
                          ),
                        ]),
                      ]),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}
