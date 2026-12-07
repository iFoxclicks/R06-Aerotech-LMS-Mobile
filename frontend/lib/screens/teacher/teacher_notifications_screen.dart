import 'dart:async';
import 'package:flutter/material.dart';
import '../../services/teacher_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../shared/notifications_screen.dart';

/// Teacher Notifications — same feed as the web page, plus mobile's leave events.
///  - Assessments : GET /api/student-progress/my-alerts (malpractice,
///                  auto-submitted, completed, written assignments)
///  - Leave & other : GET /api/notifications (leave requested/approved/...)
class TeacherNotificationsScreen extends StatelessWidget {
  const TeacherNotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Material(
            color: AppTheme.adapt(AppColors.surface0),
            child: const TabBar(
              tabs: [Tab(text: 'Assessments'), Tab(text: 'Leave & other')],
            ),
          ),
          const Expanded(
            child: TabBarView(
              children: [
                _AssessmentAlerts(),
                UserNotificationsScreen(role: 'teacher'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AlertMeta {
  final String key, label;
  final IconData icon;
  final Color color;
  const _AlertMeta(this.key, this.label, this.icon, this.color);
}

// Same rules as the web classifyAlert()
_AlertMeta _classify(String message) {
  final m = message.toLowerCase();
  if (m.contains('removed from') || m.contains('integrity')) {
    return const _AlertMeta('malpractice', 'Malpractice', Icons.gpp_maybe_rounded, AppColors.signalRed);
  }
  if (m.contains('inactivity')) {
    return const _AlertMeta('idle', 'Inactive', Icons.person_off_rounded, AppColors.signalAmber);
  }
  if (m.contains('time limit')) {
    return const _AlertMeta('timeup', 'Time up', Icons.timer_rounded, AppColors.signalAmber);
  }
  if (m.contains('written assignment')) {
    return const _AlertMeta('assignment', 'Assignment', Icons.description_rounded, AppColors.signalBlue);
  }
  if (m.contains('completed')) {
    return const _AlertMeta('completed', 'Completed', Icons.fact_check_rounded, AppColors.signalGreen);
  }
  return const _AlertMeta('other', 'Update', Icons.notifications_rounded, AppColors.gold600);
}

class _AssessmentAlerts extends StatefulWidget {
  const _AssessmentAlerts();

  @override
  State<_AssessmentAlerts> createState() => _AssessmentAlertsState();
}

class _AssessmentAlertsState extends State<_AssessmentAlerts> {
  List<Map<String, dynamic>> _alerts = [];
  bool _loading = true;
  String? _error;
  String _filter = 'all';
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final a = await TeacherApi.getMyAlerts();
      if (!mounted) return;
      setState(() {
        _alerts = a;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (!silent) _error = e.toString();
        _loading = false;
      });
    }
  }

  DateTime _at(Map<String, dynamic> a) =>
      DateTime.tryParse('${a['createdAt'] ?? ''}')?.toLocal() ?? DateTime.fromMillisecondsSinceEpoch(0);

  bool _isNew(Map<String, dynamic> a) => DateTime.now().difference(_at(a)).inHours < 24;

  String _ago(DateTime d) {
    final diff = DateTime.now().difference(d);
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours < 24) return '${diff.inHours} hr ago';
    if (diff.inHours < 48) return 'Yesterday';
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${m[d.month - 1]}';
  }

  Widget _chip(String id, String label, int count) {
    final active = _filter == id;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => setState(() => _filter = id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            color: active ? AppColors.navy900 : AppTheme.adapt(AppColors.surface0),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: active ? AppColors.navy900 : AppTheme.adapt(AppColors.surface300)),
          ),
          child: Text('$label  $count',
              style: AppTheme.body(size: 12, weight: FontWeight.w600, color: active ? Colors.white : AppColors.ink600)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(_error!, textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: AppColors.signalRed)),
          ),
          AppButton(label: 'Retry', small: true, onPressed: _load),
        ]),
      );
    }

    final items = [
      for (final a in _alerts) {'a': a, 'meta': _classify('${a['message'] ?? ''}')}
    ];
    int c(bool Function(_AlertMeta) f) => items.where((i) => f(i['meta'] as _AlertMeta)).length;
    final malpractice = c((m) => m.key == 'malpractice');
    final completed = c((m) => m.key == 'completed');
    final attention = c((m) => m.key == 'timeup' || m.key == 'idle');
    final newCount = _alerts.where(_isNew).length;

    final visible = items.where((i) {
      final k = (i['meta'] as _AlertMeta).key;
      return switch (_filter) {
        'all' => true,
        'attention' => k == 'timeup' || k == 'idle',
        _ => k == _filter,
      };
    }).toList();

    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const PageHeader(
            eyebrow: 'Self',
            title: 'Notifications',
            description: 'Assessment activity from students in the classes you teach.',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(children: [
              Expanded(child: StatTile(label: 'New today', value: '$newCount', icon: Icons.fiber_new_rounded)),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Malpractice', value: '$malpractice', icon: Icons.gpp_maybe_rounded, valueColor: AppColors.signalRed)),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Completed', value: '$completed', icon: Icons.fact_check_rounded, valueColor: AppColors.signalGreen)),
            ]),
          ),
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _chip('all', 'All', items.length),
                _chip('malpractice', 'Malpractice', malpractice),
                _chip('attention', 'Auto-submitted', attention),
                _chip('completed', 'Completed', completed),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (visible.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: EmptyState(
                icon: Icons.notifications_none_rounded,
                title: "You're all caught up",
                subtitle: 'When a student in your class finishes or is removed from an assessment, it will show up here.',
              ),
            )
          else
            for (final i in visible)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: _card(i['a'] as Map<String, dynamic>, i['meta'] as _AlertMeta),
              ),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> a, _AlertMeta meta) {
    final at = _at(a);
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: meta.color.withOpacity(0.12), borderRadius: BorderRadius.circular(kRadiusMd)),
          child: Icon(meta.icon, size: 19, color: meta.color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              AppBadge(meta.label, tone: meta.color),
              if (_isNew(a)) ...[const SizedBox(width: 6), const AppBadge('New', tone: AppColors.gold600)],
              const Spacer(),
              Text(_ago(at), style: AppTheme.body(size: 11, color: AppColors.ink400)),
            ]),
            const SizedBox(height: 6),
            Text('${a['message'] ?? ''}', style: AppTheme.body(size: 13, color: AppColors.ink900)),
          ]),
        ),
      ]),
    );
  }
}
