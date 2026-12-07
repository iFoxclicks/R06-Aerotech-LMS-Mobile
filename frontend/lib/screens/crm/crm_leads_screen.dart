import 'dart:async';
import 'package:flutter/material.dart';
import '../../services/crm_api.dart';
import '../../state/crm_session.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import 'crm_dialer.dart';
import 'crm_lead_detail_screen.dart';
import 'crm_ui.dart';

const crmSources = ['QR Code', 'Website', 'Social Media', 'Walk-in', 'Referral', 'Enquiry Link', 'Excel Import', 'Manual', 'Other'];
const crmCourses = ['B.E / B.Tech', 'Diploma', 'M.E / M.Tech', 'MBA', 'Certification Program', 'Other'];

class CrmLeadsScreen extends StatefulWidget {
  /// Optional pre-filter (e.g. opened from a dashboard tile).
  final String? initialStatus;
  const CrmLeadsScreen({super.key, this.initialStatus});

  @override
  State<CrmLeadsScreen> createState() => _CrmLeadsScreenState();
}

class _CrmLeadsScreenState extends State<CrmLeadsScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;

  List<J> _items = [];
  List<J> _staff = [];
  bool _loading = true;
  bool _more = false;
  bool _hasMore = false;
  String? _error;

  String _q = '';
  String? _status;
  String? _priority;
  String? _source;
  String? _owner; // admin only

  CrmSession get s => CrmSession.instance;
  int get _cap => s.isAdmin ? 1000 : 300;

  @override
  void initState() {
    super.initState();
    _status = widget.initialStatus;
    _load();
    if (s.isAdmin) {
      CrmApi.instance.get('/staff').then((r) {
        if (mounted) setState(() => _staff = asList(r));
      }).catchError((_) {});
    }
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300 && _hasMore && !_more && !_loading) _loadMore();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Map<String, String> _query({int skip = 0}) => {
        if (_q.isNotEmpty) 'q': _q,
        if (_status != null) 'status': _status!,
        if (_priority != null) 'priority': _priority!,
        if (_source != null) 'source': _source!,
        if (_owner != null) 'assignedTo': _owner!,
        if (skip > 0) 'skip': '$skip',
      };

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = asList(await CrmApi.instance.get('/leads', query: _query()));
      if (!mounted) return;
      setState(() {
        _items = r;
        _hasMore = r.length >= _cap;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    setState(() => _more = true);
    try {
      final r = asList(await CrmApi.instance.get('/leads', query: _query(skip: _items.length)));
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...r];
        _hasMore = r.length >= _cap;
        _more = false;
      });
    } catch (_) {
      if (mounted) setState(() => _more = false);
    }
  }

  void _onSearch(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 420), () {
      _q = v.trim();
      _load();
    });
  }

  int get _activeFilters => [_priority, _source, _owner].where((e) => e != null).length;

  Future<void> _openFilters() async {
    String? pr = _priority, so = _source, ow = _owner;
    final applied = await crmSheet<bool>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => CrmSheetBody(
          title: 'Filter leads',
          children: [
            Text('Priority', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink500)),
            const SizedBox(height: 8),
            Wrap(runSpacing: 8, children: [
              for (final p in ['Hot', 'Warm', 'Cold'])
                CrmChip(label: p, color: priorityColor(p), selected: pr == p, onTap: () => set(() => pr = pr == p ? null : p)),
            ]),
            const SizedBox(height: 16),
            Text('Source', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink500)),
            const SizedBox(height: 8),
            Wrap(runSpacing: 8, children: [
              for (final x in crmSources) CrmChip(label: x, selected: so == x, onTap: () => set(() => so = so == x ? null : x)),
            ]),
            if (s.isAdmin) ...[
              const SizedBox(height: 16),
              Text('Assigned to', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink500)),
              const SizedBox(height: 8),
              Wrap(runSpacing: 8, children: [
                CrmChip(label: 'Unassigned', selected: ow == 'none', onTap: () => set(() => ow = ow == 'none' ? null : 'none')),
                for (final st in _staff.where((e) => e['role'] == 'executive'))
                  CrmChip(label: sv(st['name']), selected: ow == sv(st['_id']), onTap: () => set(() => ow = ow == sv(st['_id']) ? null : sv(st['_id']))),
              ]),
            ],
          ],
          footer: Row(children: [
            Expanded(
              child: CrmButton(
                label: 'Clear',
                outlined: true,
                onTap: () {
                  pr = null;
                  so = null;
                  ow = null;
                  Navigator.pop(ctx, true);
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(flex: 2, child: CrmButton(label: 'Apply filters', icon: CrmIcons.check, onTap: () => Navigator.pop(ctx, true))),
          ]),
        ),
      ),
    );
    if (applied == true) {
      _priority = pr;
      _source = so;
      _owner = ow;
      _load();
    }
  }

  Future<void> _open(J lead) async {
    await Navigator.of(context).push(crmRoute(CrmLeadDetailScreen(leadId: sv(lead['_id']))));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final hot = _items.where((e) => e['priority'] == 'Hot').length;
    return Scaffold(
      backgroundColor: CrmC.bg(),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: CrmC.violet,
        foregroundColor: Colors.white,
        elevation: 6,
        onPressed: () async {
          if (await showAddLeadSheet(context) && mounted) _load();
        },
        icon: const Icon(CrmIcons.plus, size: 18),
        label: Text('Add lead', style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: Colors.white)),
      ),
      body: Column(children: [
        CrmHeader(
          eyebrow: 'Leads',
          title: s.isAdmin ? 'All leads' : 'My leads',
          desc: _loading ? 'Loading…' : '${_items.length}${_hasMore ? '+' : ''} leads · $hot hot',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _search,
                onChanged: _onSearch,
                textInputAction: TextInputAction.search,
                decoration: crmInput('Search name, college, course', icon: CrmIcons.search).copyWith(
                  suffixIcon: _search.text.isEmpty
                      ? null
                      : IconButton(
                          icon: Icon(CrmIcons.close, size: 16, color: CrmC.muted()),
                          onPressed: () {
                            _search.clear();
                            _q = '';
                            _load();
                            setState(() {});
                          },
                        ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Stack(clipBehavior: Clip.none, children: [
              Material(
                color: _activeFilters > 0 ? CrmC.violet : CrmC.card(),
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _openFilters,
                  child: Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: CrmC.line())),
                    child: Icon(CrmIcons.filter, size: 19, color: _activeFilters > 0 ? Colors.white : CrmC.body()),
                  ),
                ),
              ),
              if (_activeFilters > 0)
                Positioned(
                  right: -4,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.all(5),
                    decoration: const BoxDecoration(color: CrmC.amber, shape: BoxShape.circle),
                    child: Text('$_activeFilters', style: AppTheme.body(size: 10, weight: FontWeight.w800, color: Colors.black)),
                  ),
                ),
            ]),
          ]),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              CrmChip(label: 'All', selected: _status == null, onTap: () {
                _status = null;
                _load();
              }),
              CrmChip(label: 'Open', selected: _status == 'open', onTap: () {
                _status = _status == 'open' ? null : 'open';
                _load();
              }),
              for (final st in s.stages)
                CrmChip(label: st.name, color: st.color, selected: _status == st.name, onTap: () {
                  _status = _status == st.name ? null : st.name;
                  _load();
                }),
            ],
          ),
        ),
        Expanded(child: _body()),
      ]),
    );
  }

  Widget _body() {
    if (_loading) return const CrmSkeleton();
    if (_error != null) return CrmError(message: _error!, onRetry: _load);
    if (_items.isEmpty) {
      return ListView(children: const [
        CrmEmpty(icon: CrmIcons.leads, title: 'No leads found', sub: 'Try another search or filter, or add a new lead with the button below.'),
      ]);
    }
    return RefreshIndicator(
      color: CrmC.violet,
      onRefresh: _load,
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 96),
        itemCount: _items.length + (_more || _hasMore ? 1 : 0),
        itemBuilder: (_, i) {
          if (i >= _items.length) {
            return const Padding(padding: EdgeInsets.all(16), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))));
          }
          return Padding(padding: const EdgeInsets.only(bottom: 12), child: CrmLeadCard(lead: _items[i], onTap: () => _open(_items[i]), onChanged: _load));
        },
      ),
    );
  }
}

/// A lead row used in lists across the CRM. Numbers are masked; call / WhatsApp go through the dialer.
class CrmLeadCard extends StatelessWidget {
  final J lead;
  final VoidCallback onTap;
  final VoidCallback? onChanged;
  final bool showOwner;
  const CrmLeadCard({super.key, required this.lead, required this.onTap, this.onChanged, this.showOwner = true});

  @override
  Widget build(BuildContext context) {
    final s = CrmSession.instance;
    final status = sv(lead['status']);
    final pr = sv(lead['priority']);
    final sub = [sv(lead['course']), sv(lead['college'])].where((e) => e.isNotEmpty).join(' · ');
    final phones = phonesOf(lead);
    final owner = asMap(lead['assignedTo'])['name'];
    final fu = asList(lead['followUps']).where((f) => f['done'] != true).toList();
    fu.sort((a, b) => sv(a['dueAt']).compareTo(sv(b['dueAt'])));
    final nextFu = fu.isEmpty ? null : fu.first;

    return CrmCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CrmAvatar(sv(lead['name']), size: 46, ring: priorityColor(pr).withOpacity(.85)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(
                  child: Text(sv(lead['name']),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.display(size: 15.5, color: AppColors.ink900)),
                ),
                if (pr == 'Hot') ...[const SizedBox(width: 6), const Icon(CrmIcons.flame, size: 15, color: CrmC.rose)],
              ]),
              if (sub.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12, color: AppColors.ink500)),
              ],
              const SizedBox(height: 6),
              CrmMasked(phones.isEmpty ? '' : phones.first.shown),
            ]),
          ),
          Icon(CrmIcons.chevronRight, size: 18, color: CrmC.muted()),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Flexible(child: CrmPill(status, color: s.stageColor(status))),
          const SizedBox(width: 8),
          Flexible(child: CrmPill(pr.isEmpty ? 'Warm' : pr, color: priorityColor(pr), icon: CrmIcons.flag)),
          const Spacer(),
          CrmRoundAction(icon: CrmIcons.phone, color: CrmC.violet, size: 38, tooltip: 'Call', onTap: () async {
            if (await crmStartCall(context, lead)) onChanged?.call();
          }),
          const SizedBox(width: 8),
          CrmRoundAction(icon: CrmIcons.whatsapp, color: CrmC.green, size: 38, tooltip: 'WhatsApp', onTap: () async {
            await crmStartWhatsApp(context, lead);
            onChanged?.call();
          }),
        ]),
        if (nextFu != null || (showOwner && s.isAdmin) || sv(lead['lastContactedAt']).isNotEmpty) ...[
          const SizedBox(height: 10),
          Divider(height: 1, color: CrmC.line()),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: Text(
                nextFu != null
                    ? '${isOverdue(nextFu['dueAt']) ? 'Overdue' : 'Next'} · ${sv(nextFu['type'])} ${fmtDateTime(nextFu['dueAt'])}'
                    : (sv(lead['lastContactedAt']).isEmpty ? 'Not contacted yet' : 'Last contact ${timeAgo(lead['lastContactedAt'])}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.body(
                  size: 11.5,
                  weight: FontWeight.w600,
                  color: nextFu != null && isOverdue(nextFu['dueAt']) ? CrmC.rose : AppColors.ink500,
                ),
              ),
            ),
            if (showOwner && s.isAdmin) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(owner == null ? 'Unassigned' : sv(owner),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 11.5, weight: FontWeight.w700, color: owner == null ? CrmC.amber : CrmC.violet)),
              ),
            ],
          ]),
        ],
      ]),
    );
  }
}

/// Bottom sheet to capture a lead by hand. Returns true when a lead was created.
Future<bool> showAddLeadSheet(BuildContext context) async {
  final s = CrmSession.instance;
  final name = TextEditingController();
  final mobile = TextEditingController();
  final alt = TextEditingController();
  final email = TextEditingController();
  final college = TextEditingController();
  final city = TextEditingController();
  final enquiry = TextEditingController();
  String course = crmCourses.first;
  String source = 'Manual';
  String priority = 'Warm';
  String? assign;
  bool busy = false;
  String? error;
  List<J> staff = [];
  if (s.isAdmin) {
    try {
      staff = asList(await CrmApi.instance.get('/staff')).where((e) => e['role'] == 'executive' && e['active'] != false).toList();
    } catch (_) {}
  }
  if (!context.mounted) return false;

  final ok = await crmSheet<bool>(
    context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => CrmSheetBody(
        title: 'New lead',
        sub: 'Capture an enquiry in under a minute',
        children: [
          TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: crmInput('Full name *', icon: CrmIcons.profile)),
          const SizedBox(height: 12),
          TextField(controller: mobile, keyboardType: TextInputType.phone, maxLength: 13, decoration: crmInput('Mobile number *', icon: CrmIcons.phone).copyWith(counterText: '')),
          const SizedBox(height: 12),
          TextField(controller: alt, keyboardType: TextInputType.phone, maxLength: 13, decoration: crmInput('Alternate / parent number', icon: CrmIcons.phone).copyWith(counterText: '')),
          const SizedBox(height: 12),
          TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: crmInput('Email', icon: CrmIcons.mail)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: course,
            isExpanded: true,
            decoration: crmInput('Course interested in', icon: CrmIcons.course),
            items: [for (final c in crmCourses) DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => set(() => course = v ?? course),
          ),
          const SizedBox(height: 12),
          TextField(controller: college, textCapitalization: TextCapitalization.words, decoration: crmInput('College / school', icon: CrmIcons.college)),
          const SizedBox(height: 12),
          TextField(controller: city, textCapitalization: TextCapitalization.words, decoration: crmInput('City', icon: CrmIcons.pin)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: source,
            isExpanded: true,
            decoration: crmInput('Source', icon: CrmIcons.layers),
            items: [for (final c in crmSources) DropdownMenuItem(value: c, child: Text(c, overflow: TextOverflow.ellipsis))],
            onChanged: (v) => set(() => source = v ?? source),
          ),
          if (s.isAdmin) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              value: assign,
              isExpanded: true,
              decoration: crmInput('Assign to', icon: CrmIcons.addUser),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Auto / unassigned')),
                for (final e in staff) DropdownMenuItem<String?>(value: sv(e['_id']), child: Text(sv(e['name']), overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => set(() => assign = v),
            ),
          ],
          const SizedBox(height: 14),
          Text('Priority', style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink500)),
          const SizedBox(height: 8),
          Row(children: [
            for (final p in ['Hot', 'Warm', 'Cold']) CrmChip(label: p, color: priorityColor(p), selected: priority == p, onTap: () => set(() => priority = p)),
          ]),
          const SizedBox(height: 14),
          TextField(controller: enquiry, minLines: 2, maxLines: 4, textCapitalization: TextCapitalization.sentences, decoration: crmInput('Enquiry notes')),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(error!, style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: CrmC.rose)),
          ],
        ],
        footer: CrmButton(
          label: 'Save lead',
          icon: CrmIcons.check,
          loading: busy,
          onTap: () async {
            if (name.text.trim().isEmpty || mobile.text.replaceAll(RegExp(r'\D'), '').length < 10) {
              set(() => error = 'Enter the name and a valid 10-digit mobile number');
              return;
            }
            set(() {
              busy = true;
              error = null;
            });
            try {
              await CrmApi.instance.post('/leads', body: {
                'name': name.text.trim(),
                'mobile': mobile.text,
                'mobile2': alt.text,
                'email': email.text.trim(),
                'course': course,
                'college': college.text.trim(),
                'city': city.text.trim(),
                'source': source,
                'priority': priority,
                'enquiry': enquiry.text.trim(),
                'assignedTo': assign,
                'status': s.stages.isEmpty ? 'New' : s.stages.first.name,
              });
              if (ctx.mounted) Navigator.pop(ctx, true);
            } on CrmApiException catch (e) {
              set(() {
                busy = false;
                error = e.message;
              });
            }
          },
        ),
      ),
    ),
  );
  if (ok == true && context.mounted) crmToast(context, 'Lead added');
  return ok == true;
}
