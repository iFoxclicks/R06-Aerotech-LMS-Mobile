import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:provider/provider.dart';
import '../../state/auth_state.dart';
import '../../services/api_service.dart';
import '../../models/college_model.dart';
import '../../models/master_dashboard_model.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

// Import your master pages for navigation
import 'master_pages.dart'; 
import 'master_people_screens.dart';
import 'master_batches_screen.dart';
import 'master_reports_screens.dart';
import 'master_curriculum_screens.dart';
import 'master_approvals_screen.dart';
import 'master_pending_fees_screen.dart';
import '../shared/leave_screens.dart';
import '../../services/master_api.dart';

class MasterDashboard extends StatefulWidget {
  const MasterDashboard({super.key});

  @override
  State<MasterDashboard> createState() => _MasterDashboardState();
}

class _QuickLink {
  final String label;
  final IconData icon;
  const _QuickLink(this.label, this.icon);
}

class _MasterDashboardState extends State<MasterDashboard> {
  // ── Live data ────────────────────────────────────────────────────
  List<College> colleges = [];
  MasterDashboardModel? dash;
  bool isLoading = true;
  bool isError = false;
  int _owingCount = 0; // students who still owe fees
  double _owingAmount = 0;
  int _contentPending = 0; // teacher material + question-bank uploads awaiting review

  // ── Quick Links ──────────────────────────────────────────────────
  static const _quickLinks = <_QuickLink>[
    _QuickLink('Colleges & Clients', Icons.apartment_rounded),
    _QuickLink('Teachers', Icons.groups_rounded),
    _QuickLink('Students & Batches', Icons.school_rounded),
    _QuickLink('Courses', Icons.menu_book_rounded),
    _QuickLink('Assessments', Icons.assignment_rounded),
    _QuickLink('Attendance', Icons.calendar_month_rounded),
    _QuickLink('Payroll', Icons.account_balance_wallet_rounded),
    _QuickLink('Revenue', Icons.trending_up_rounded),
    _QuickLink('Documents', Icons.folder_shared_rounded),
  ];

  @override
  void initState() {
    super.initState();
    _fetchData();
  }

  Future<void> _fetchData() async {
    setState(() {
      isLoading = true;
      isError = false;
    });
    try {
      final results = await Future.wait([
        ApiService.getMasterDashboard(),
        ApiService.getColleges(),
        _loadContentPending(),
        _loadFeeSummary(),
      ]);
      
      setState(() {
        dash = results[0] as MasterDashboardModel?;
        colleges = results[1] as List<College>;
        _contentPending = results[2] as int;
        final fees = results[3] as Map<String, num>;
        _owingCount = (fees['owing'] ?? 0).toInt();
        _owingAmount = (fees['outstanding'] ?? 0).toDouble();
        isError = dash == null;
        isLoading = false;
      });
    } catch (e) {
      debugPrint('Error fetching data: $e');
      setState(() {
        isLoading = false;
        isError = true;
      });
    }
  }

  // Pending teacher material + question-bank submissions (same source as the web Approvals badge).
  Future<int> _loadContentPending() async {
    try {
      final r = await Future.wait([
        ApiService.getSubmissionCounts(questionBank: false),
        ApiService.getSubmissionCounts(questionBank: true),
      ]);
      int pending(Map<String, dynamic> m) => (m['Pending'] as num?)?.toInt() ?? 0;
      return pending(r[0]) + pending(r[1]);
    } catch (_) {
      return 0;
    }
  }

  // Students owing fees (summary only; the full list lives on the Pending Fees page).
  Future<Map<String, num>> _loadFeeSummary() async {
    try {
      final r = await MasterApi.getPendingFees();
      final sm = (r['summary'] as Map?) ?? {};
      return {'owing': (sm['owing'] as num?) ?? 0, 'outstanding': (sm['outstanding'] as num?) ?? 0};
    } catch (_) {
      return {'owing': 0, 'outstanding': 0};
    }
  }

  void _openPage(String title, Widget screen) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: Text(title)), body: SafeArea(child: screen))),
    ).then((_) {
      if (mounted) _fetchData(); // counts may have changed after reviewing something
    });
  }

  // ── Helpers ──────────────────────────────────────────────────────
  String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning';
    if (h < 17) return 'Good afternoon';
    return 'Good evening';
  }

  String _inr(num v) {
    if (v >= 10000000) return '₹${(v / 10000000).toStringAsFixed(2)}Cr';
    if (v >= 100000) return '₹${(v / 100000).toStringAsFixed(2)}L';
    if (v >= 1000) return '₹${(v / 1000).toStringAsFixed(1)}K';
    return '₹${v.toStringAsFixed(0)}';
  }

  int get _activeColleges => colleges.where((c) => c.status.toLowerCase() == 'active').length;

  // ── Live Data Getters ────────────────────────────────────────────
  List<MonthlyRevenue> get _revenue {
    final allRev = dash?.revenue?.monthly ?? [];
    if (allRev.length > 6) {
      return allRev.sublist(allRev.length - 6);
    }
    return allRev;
  }
  
  AttendanceDetail? get _studentAtt => dash?.attendance?['students'];
  int get _attendanceAvg => _studentAtt?.avg7.round() ?? 0;

  PayrollCurrent? get _payroll => dash?.payroll?.current;

  int get _pendingApprovals {
    final a = dash?.approvals;
    if (a == null) return 0;
    return _contentPending + a.feeReceipts + a.studentLeaves + a.staffLeaves + a.staffPermissions + a.assignments;
  }

  // ── Health Metrics (Extracted for UI) ────────────────────────────
  int get _feeCollectionPct => (dash?.revenue?.collectionRate ?? 0).round();
  int get _studentAttPct => (dash?.attendance?['students']?.avg7 ?? 0).round();
  int get _staffAttPct => (dash?.attendance?['staff']?.avg7 ?? 0).round();
  int get _payrollPct => (dash?.payroll?.current?.paidRate ?? 0).round();
  int get _backlogPct => (100 - (_pendingApprovals * 4)).clamp(0, 100).round();

  int get _healthScore {
    if (dash == null) return 0;
    final sum = _feeCollectionPct + _studentAttPct + _staffAttPct + _payrollPct + _backlogPct;
    return (sum / 5).round();
  }

  String _healthLabel(int s) {
    if (s >= 80) return 'Healthy';
    if (s >= 60) return 'Fair';
    if (s >= 40) return 'Needs attention';
    return 'Critical';
  }

  // ── Navigation Function ──────────────────────────────────────────
  void _nav(String label) {
    Widget? targetScreen;

    switch (label) {
      case 'Colleges & Clients':
        targetScreen = const MasterColleges();
        break;
      case 'Teachers':
        targetScreen = const MasterTeachersScreen();
        break;
      case 'Students & Batches':
        targetScreen = const MasterBatchesScreen();
        break;
      case 'Courses':
        targetScreen = const MasterCourseBuilderScreen();
        break;
      case 'Assessments':
        targetScreen = const MasterQuestionBankScreen();
        break;
      case 'Attendance':
        targetScreen = const MasterAttendanceReportsScreen();
        break;
      case 'Payroll':
        targetScreen = const MasterPayrollOverview();
        break;
      case 'Revenue':
        targetScreen = const MasterRevenueReports();
        break;
      case 'Documents':
        targetScreen = const MasterDocuments();
        break;
      default:
        break;
    }

    if (targetScreen != null) {
      Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: Text(label)), body: SafeArea(child: targetScreen!))));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$label is available on the web portal.'),
          duration: const Duration(milliseconds: 1500),
        ),
      );
    }
  }

  // ── Build ────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final mtd = dash?.revenue?.mtd ?? 0;
    final prev = dash?.revenue?.lastMonth ?? 0;
    final revDelta = dash?.revenue?.deltaPct?.toStringAsFixed(1) ?? '0';

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (isError)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.signalRed.withOpacity(0.1),
                borderRadius: BorderRadius.circular(kRadiusMd),
                border: Border.all(color: AppColors.signalRed),
              ),
              child: Text(
                'Live analytics couldn\'t be loaded. Showing available counts.',
                style: AppTheme.body(size: 12, color: AppColors.signalRed),
              ),
            ),
          ),

        // ── HERO ────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: _HeroCard(
            greeting: _greeting(),
            name: (context.watch<AuthState>().user?['name']?.toString().trim().isNotEmpty ?? false)
                ? context.watch<AuthState>().user!['name'].toString()
                : 'Administrator',
            healthScore: _healthScore,
            healthLabel: _healthLabel(_healthScore),
            pendingApprovals: _pendingApprovals,
            colleges: colleges.length,
            students: dash?.people?.students?.total ?? 0,
            // Pass the 5 metrics for the progress bars
            feeCollection: _feeCollectionPct,
            studentAtt: _studentAttPct,
            staffAtt: _staffAttPct,
            payroll: _payrollPct,
            backlog: _backlogPct,
          ),
        ),

        // ── ACTION CENTER ───────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Action Center', style: AppTheme.display(size: 15)),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: _pendingApprovals > 0 ? AppColors.gold100 : AppColors.signalGreen.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _pendingApprovals > 0 ? '$_pendingApprovals pending' : 'All clear',
                        style: AppTheme.body(
                          size: 10,
                          color: _pendingApprovals > 0 ? AppColors.gold500 : AppColors.signalGreen,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ..._buildApprovalRows(),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // ── QUICK ACCESS RAIL ───────────────────────────────────
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _quickLinks.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => _QuickChip(
              icon: _quickLinks[i].icon,
              label: _quickLinks[i].label,
              onTap: () => _nav(_quickLinks[i].label),
            ),
          ),
        ),
        const SizedBox(height: 16),

        // ── KPI LEDGER ──────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: StatTile(
                      label: 'Colleges',
                      value: '${colleges.length}',
                      sub: '${colleges.length - _activeColleges} Inactive',
                      icon: Icons.apartment_rounded,
                      valueColor: AppColors.navy900,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: StatTile(
                      label: 'Total Students',
                      value: '${dash?.people?.students?.total ?? 0}',
                      sub: dash?.people?.students?.newThisMonth != null ? '+${dash!.people!.students!.newThisMonth} this month' : null,
                      icon: Icons.groups_rounded,
                      valueColor: AppColors.gold500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: StatTile(
                      label: 'Total Staff',
                      value: '${dash?.people?.staff?.total ?? 0}',
                      sub: dash?.people?.staff?.newThisMonth != null ? '+${dash!.people!.staff!.newThisMonth} this month' : null,
                      icon: Icons.badge_rounded,
                      valueColor: AppColors.navy900,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: StatTile(
                      label: 'Revenue (MTD)',
                      value: _inr(mtd),
                      icon: Icons.trending_up_rounded,
                      valueColor: AppColors.signalGreen,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // ── REVENUE TREND ───────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Revenue Trend', style: AppTheme.display(size: 15)),
                    const Spacer(),
                    Text('${_revenue.length} months', style: AppTheme.body(size: 11, color: AppColors.ink500)),
                  ],
                ),
                const SizedBox(height: 4),
                Text('Across all colleges', style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(_inr(mtd), style: AppTheme.display(size: 22)),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        children: [
                          Icon((dash?.revenue?.deltaPct ?? 0) >= 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 12, color: AppColors.signalGreen),
                          Text('$revDelta%', style: AppTheme.body(size: 11, color: AppColors.signalGreen, weight: FontWeight.w600)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text('vs ${_inr(prev)}', style: AppTheme.body(size: 11, color: AppColors.ink500)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 150,
                  child: _revenue.isEmpty
                      ? Center(child: Text('No revenue data available', style: AppTheme.body(size: 12, color: AppColors.ink500)))
                      : LineChart(
                          LineChartData(
                            gridData: FlGridData(
                              show: true,
                              drawVerticalLine: false,
                              horizontalInterval: 5,
                              getDrawingHorizontalLine: (_) => FlLine(
                                color: AppColors.ink500.withOpacity(0.08),
                                strokeWidth: 1,
                                dashArray: [3, 5],
                              ),
                            ),
                            titlesData: FlTitlesData(
                              leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  reservedSize: 22,
                                  getTitlesWidget: (v, m) {
                                    final i = v.toInt();
                                    if (i < 0 || i >= _revenue.length) return const SizedBox();
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text(
                                        _revenue[i].label, 
                                        style: AppTheme.body(size: 10, color: AppColors.ink500)
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            borderData: FlBorderData(show: false),
                            lineBarsData: [
                              LineChartBarData(
                                spots: List.generate(
                                  _revenue.length,
                                  (i) => FlSpot(i.toDouble(), _revenue[i].collected / 100000),
                                ),
                                isCurved: true,
                                color: AppColors.gold500,
                                barWidth: 3,
                                dotData: const FlDotData(show: false),
                                belowBarData: BarAreaData(show: true, color: AppColors.gold100.withOpacity(0.55)),
                              ),
                            ],
                          ),
                        ),
                ),
                const SizedBox(height: 12),
                // Finance ledger mini-grid
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(kRadiusMd),
                    border: Border.all(color: AppColors.ink500.withOpacity(0.1)),
                  ),
                  child: Row(
                    children: [
                      _ledgerCell('Collected', _inr(dash?.revenue?.totalCollected ?? 0)),
                      _divider(),
                      _ledgerCell('Billed', _inr(dash?.revenue?.totalBilled ?? 0)),
                      _divider(),
                      _ledgerCell('Outstanding', _inr(dash?.revenue?.outstanding ?? 0), warn: (dash?.revenue?.outstanding ?? 0) > 0),
                      _divider(),
                      _ledgerCell('Rate', '${(dash?.revenue?.collectionRate ?? 0).toStringAsFixed(1)}%'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // ── ATTENDANCE ──────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Attendance (Students)', style: AppTheme.display(size: 15)),
                    const Spacer(),
                    Text('Last 14 days', style: AppTheme.body(size: 11, color: AppColors.ink500)),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    SizedBox(
                      width: 76,
                      height: 76,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 76,
                            height: 76,
                            child: CircularProgressIndicator(
                              value: _attendanceAvg / 100,
                              strokeWidth: 7,
                              backgroundColor: AppColors.ink500.withOpacity(0.08),
                              valueColor: const AlwaysStoppedAnimation(AppColors.gold500),
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('$_attendanceAvg', style: AppTheme.display(size: 18).copyWith(fontWeight: FontWeight.w700)),
                              Text('%', style: AppTheme.body(size: 9, color: AppColors.ink500)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Latest marked day', style: AppTheme.body(size: 10, color: AppColors.ink500)),
                          Text(_studentAtt?.latest?.date != null ? _studentAtt!.latest!.date.split('T')[0] : '—', style: AppTheme.body(size: 13, weight: FontWeight.w600, color: AppColors.ink900)),
                          const SizedBox(height: 2),
                          Text('7-day avg $_attendanceAvg%', style: AppTheme.body(size: 11, color: AppColors.ink500)),
                          const SizedBox(height: 2),
                          if (_studentAtt?.latest != null)
                            RichText(
                              text: TextSpan(
                                style: AppTheme.body(size: 11, color: AppColors.ink500),
                                children: [
                                  TextSpan(text: '${_studentAtt!.latest!.present ?? 0} present', style: AppTheme.body(size: 11, color: AppColors.signalGreen, weight: FontWeight.w600)),
                                  const TextSpan(text: '  ·  '),
                                  TextSpan(text: '${_studentAtt!.latest!.absent ?? 0} absent', style: AppTheme.body(size: 11, color: AppColors.signalRed, weight: FontWeight.w600)),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 100,
                  child: (_studentAtt?.days.isEmpty ?? true)
                      ? Center(child: Text('No attendance marked yet', style: AppTheme.body(size: 12, color: AppColors.ink500)))
                      : BarChart(
                          BarChartData(
                            gridData: const FlGridData(show: false),
                            titlesData: FlTitlesData(
                              leftTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  getTitlesWidget: (v, m) {
                                    final i = v.toInt();
                                    if (i % 3 != 0 || i >= _studentAtt!.days.length) return const SizedBox();
                                    final dayStr = _studentAtt!.days[i].date;
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Text(dayStr.length >= 10 ? dayStr.substring(8, 10) : dayStr, style: AppTheme.body(size: 9, color: AppColors.ink500)),
                                    );
                                  },
                                ),
                              ),
                            ),
                            borderData: FlBorderData(show: false),
                            barGroups: List.generate(
                              _studentAtt!.days.length,
                              (i) {
                                final d = _studentAtt!.days[i];
                                return BarChartGroupData(
                                  x: i,
                                  barRods: [
                                    BarChartRodData(
                                      toY: d.rate ?? 0,
                                      width: 6,
                                      borderRadius: BorderRadius.circular(3),
                                      color: i == _studentAtt!.days.length - 1 ? AppColors.gold500 : AppColors.navy900,
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // ── PAYROLL PULSE ───────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Payroll Pulse', style: AppTheme.display(size: 15)),
                    const Spacer(),
                    Text(_payroll?.label ?? '—', style: AppTheme.body(size: 11, color: AppColors.ink500)),
                  ],
                ),
                const SizedBox(height: 8),
                Text('Net payable', style: AppTheme.body(size: 10, color: AppColors.ink500)),
                Text(_inr(_payroll?.net ?? 0), style: AppTheme.display(size: 22)),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: (_payroll?.paidRate ?? 0) / 100,
                    minHeight: 8,
                    backgroundColor: AppColors.ink500.withOpacity(0.08),
                    valueColor: const AlwaysStoppedAnimation(AppColors.gold500),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text('${_inr(_payroll?.paid ?? 0)} paid', style: AppTheme.body(size: 11, color: AppColors.ink900, weight: FontWeight.w600)),
                    const Spacer(),
                    Text('${_inr(_payroll?.pending ?? 0)} pending', style: AppTheme.body(size: 11, color: AppColors.ink500)),
                  ],
                ),
                const SizedBox(height: 2),
                Text('${_payroll?.paidCount ?? 0} of ${_payroll?.count ?? 0} staff fully paid', style: AppTheme.body(size: 10, color: AppColors.ink500)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),


        // ── RECENT ALERTS ───────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Recent Alerts', style: AppTheme.display(size: 15)),
                    const Spacer(),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: AppColors.signalGreen,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text('Live', style: AppTheme.body(size: 10, color: AppColors.signalGreen, weight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 8),
                if (dash?.activity?.isEmpty ?? true)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(child: Text('No recent alerts', style: AppTheme.body(size: 12, color: AppColors.ink500))),
                  )
                else
                  ...dash!.activity!.take(4).map(
                    (a) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: a.type == 'security' ? AppColors.gold500 : AppColors.navy900,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              a.type == 'security' ? Icons.shield_rounded : Icons.notifications_rounded,
                              size: 14,
                              color: a.type == 'security' ? Colors.white : AppColors.gold500,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(a.title, style: AppTheme.body(size: 12, color: AppColors.ink900), maxLines: 2, overflow: TextOverflow.ellipsis),
                                const SizedBox(height: 1),
                                Text(
                                  a.time.split('T').first, 
                                  style: AppTheme.body(size: 10, color: AppColors.ink500),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }

  List<Widget> _buildApprovalRows() {
    final a = dash?.approvals;
    
    final rows = <Map<String, dynamic>>[
      {'label': 'Curriculum approvals', 'hint': 'Units & materials', 'count': _contentPending, 'icon': Icons.menu_book_rounded,
       'open': () => _openPage('Curriculum Approvals', const MasterApprovalsScreen())},
      {'label': 'Pending fees', 'hint': _owingCount > 0 ? '${_inr(_owingAmount)} outstanding' : 'Students with dues', 'count': _owingCount, 'icon': Icons.account_balance_wallet_rounded,
       'open': () => _openPage('Pending Fees', const MasterPendingFeesScreen())},
      {'label': 'Fee receipts to verify', 'hint': 'Student uploads', 'count': a?.feeReceipts ?? 0, 'icon': Icons.receipt_long_rounded},
      {'label': 'Student leave requests', 'hint': 'Awaiting class teacher', 'count': a?.studentLeaves ?? 0, 'icon': Icons.event_busy_rounded},
      {'label': 'Staff leave requests', 'hint': 'Pending decision', 'count': a?.staffLeaves ?? 0, 'icon': Icons.person_off_rounded,
       'open': () => _openPage('Staff Leave Requests', const LeaveApprovalsScreen())},
      {'label': 'Staff permissions', 'hint': 'Short absences', 'count': a?.staffPermissions ?? 0, 'icon': Icons.schedule_rounded},
      {'label': 'Assignments to review', 'hint': 'Submitted / corrections', 'count': a?.assignments ?? 0, 'icon': Icons.assignment_late_rounded},
    ];

    // Like the web: every row is listed, zero or not.
    final active = rows;
    return active.map((row) {
      final count = row['count'] as int;
      final open = row['open'] as VoidCallback?;
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: open,
        child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: count > 0 ? AppColors.navy900 : AppColors.ink500.withOpacity(0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(row['icon'] as IconData, size: 15, color: count > 0 ? AppColors.gold500 : AppColors.ink500),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(row['label'] as String, style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink900), overflow: TextOverflow.ellipsis),
                  Text(row['hint'] as String, style: AppTheme.body(size: 10.5, color: AppColors.ink500), overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            Container(
              constraints: const BoxConstraints(minWidth: 26),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: count > 0 ? AppColors.gold500 : AppColors.ink500.withOpacity(0.1),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                textAlign: TextAlign.center,
                style: AppTheme.body(size: 11, weight: FontWeight.w700, color: count > 0 ? Colors.white : AppColors.ink500),
              ),
            ),
            if (open != null) const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.ink400),
          ],
        ),
      ),
      );
    }).toList();
  }

  Widget _ledgerCell(String label, String value, {bool warn = false}) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label.toUpperCase(), style: AppTheme.body(size: 8.5, color: AppColors.ink500), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            Text(value, style: AppTheme.body(size: 12, weight: FontWeight.w700, color: warn ? AppColors.signalRed : AppColors.ink900), maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _divider() => Container(width: 1, height: 30, color: AppColors.ink500.withOpacity(0.1));
}

// ── UPDATED HERO CARD WITH PROGRESS BARS ────────────────
class _HeroCard extends StatelessWidget {
  final String greeting;
  final String name;
  final int healthScore;
  final String healthLabel;
  final int pendingApprovals;
  final int colleges;
  final int students;
  
  // New metrics
  final int feeCollection;
  final int studentAtt;
  final int staffAtt;
  final int payroll;
  final int backlog;

  const _HeroCard({
    required this.greeting,
    required this.name,
    required this.healthScore,
    required this.healthLabel,
    required this.pendingApprovals,
    required this.colleges,
    required this.students,
    required this.feeCollection,
    required this.studentAtt,
    required this.staffAtt,
    required this.payroll,
    required this.backlog,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0F2242), Color(0xFF1B3868)],
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 6, height: 6, decoration: const BoxDecoration(color: AppColors.signalGreen, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text('MASTER CONSOLE', style: AppTheme.body(size: 9, color: AppTheme.adaptText(Colors.white70), weight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text('$greeting,', style: AppTheme.body(size: 12, color: AppTheme.adaptText(Colors.white70))),
          const SizedBox(height: 2),
          Text(name, style: AppTheme.display(size: 22).copyWith(color: AppColors.gold500, fontWeight: FontWeight.w600)),
          const SizedBox(height: 14),
          
          // Top section: Ring + Label + Pills
          Wrap(
            spacing: 14,
            runSpacing: 14,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 70,
                height: 70,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 70,
                      height: 70,
                      child: CircularProgressIndicator(
                        value: healthScore / 100,
                        strokeWidth: 7,
                        backgroundColor: Colors.white.withOpacity(0.12),
                        valueColor: const AlwaysStoppedAnimation(Color(0xFFF7E9D6)),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$healthScore', style: AppTheme.display(size: 18).copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                        Text('/100', style: AppTheme.body(size: 8, color: AppTheme.adaptText(Colors.white38))),
                      ],
                    ),
                  ],
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 150),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('PLATFORM HEALTH', style: AppTheme.body(size: 9, color: AppColors.gold500, weight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(healthLabel, style: AppTheme.display(size: 16).copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    _pill(Icons.pending_actions_rounded, '$pendingApprovals pending approvals'),
                    const SizedBox(height: 4),
                    _pill(Icons.apartment_rounded, '$colleges colleges · $students students'),
                  ],
                ),
              ),
            ],
          ),
          
          const SizedBox(height: 16),
          Divider(color: Colors.white.withOpacity(0.1), height: 1),
          const SizedBox(height: 16),
          
          // Bottom section: 2-Column Grid of Progress Bars
          LayoutBuilder(
            builder: (context, constraints) {
              final colWidth = (constraints.maxWidth - 16) / 2;
              return Wrap(
                spacing: 16,
                runSpacing: 12,
                children: [
                  SizedBox(width: colWidth, child: _buildMetricBar('Fee collection', feeCollection)),
                  SizedBox(width: colWidth, child: _buildMetricBar('Student attendance', studentAtt)),
                  SizedBox(width: colWidth, child: _buildMetricBar('Staff attendance', staffAtt)),
                  SizedBox(width: colWidth, child: _buildMetricBar('Payroll settled', payroll)),
                  SizedBox(width: colWidth, child: _buildMetricBar('Approvals backlog', backlog)),
                ],
              );
            }
          ),
        ],
      ),
    );
  }

  Widget _pill(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: Colors.white.withOpacity(0.08), borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: AppColors.gold500),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              style: AppTheme.body(size: 10, color: AppTheme.adaptText(Colors.white70)),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  // Helper widget to build a single progress bar
  Widget _buildMetricBar(String label, int value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                label, 
                style: AppTheme.body(size: 9.5, color: Colors.white60),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              '$value%', 
              style: AppTheme.body(size: 9.5, color: Colors.white, weight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: value / 100,
            minHeight: 4,
            backgroundColor: Colors.white.withOpacity(0.1),
            valueColor: const AlwaysStoppedAnimation(Color(0xFFE3BD8B)), // Gold accent
          ),
        ),
      ],
    );
  }
}

class _QuickChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickChip({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppTheme.adapt(Colors.white),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: AppColors.ink500.withOpacity(0.12)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: AppColors.gold500),
            const SizedBox(width: 6),
            Text(label, style: AppTheme.body(size: 12, color: AppColors.ink900, weight: FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}