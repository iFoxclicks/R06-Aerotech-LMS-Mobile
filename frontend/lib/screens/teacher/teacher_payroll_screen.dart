import 'package:flutter/material.dart';
import '../../services/teacher_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

const _monthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

String _money(dynamic v) {
  final n = (v is num) ? v : num.tryParse('${v ?? 0}') ?? 0;
  final neg = n < 0;
  final s = n.abs().round().toString();
  // Indian digit grouping: last 3, then pairs
  String out;
  if (s.length <= 3) {
    out = s;
  } else {
    final head = s.substring(0, s.length - 3);
    final tail = s.substring(s.length - 3);
    final buf = StringBuffer();
    for (var i = 0; i < head.length; i++) {
      if (i > 0 && (head.length - i) % 2 == 0) buf.write(',');
      buf.write(head[i]);
    }
    out = '$buf,$tail';
  }
  return '${neg ? '-' : ''}₹$out';
}

String _periodLabel(dynamic m, dynamic y) {
  final mi = (m is num) ? m.toInt() : int.tryParse('$m') ?? 1;
  return '${_monthNames[(mi - 1).clamp(0, 11)]} $y';
}

String _humanize(String k) {
  final spaced = k.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}');
  return spaced.isEmpty ? k : spaced[0].toUpperCase() + spaced.substring(1);
}

Color _statusTone(String s) => switch (s) {
      'Paid' => AppColors.signalGreen,
      'Partially Paid' || 'Partial' => AppColors.signalAmber,
      _ => AppColors.signalBlue,
    };

/// My Payroll — same data as the web "My Payroll" page.
/// Only payrolls the master has finalised are shown.
class TeacherPayrollScreen extends StatefulWidget {
  const TeacherPayrollScreen({super.key});

  @override
  State<TeacherPayrollScreen> createState() => _TeacherPayrollScreenState();
}

class _TeacherPayrollScreenState extends State<TeacherPayrollScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _data = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await TeacherApi.getMyPayrollOverview();
      if (!mounted) return;
      setState(() {
        _data = d;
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

  List<Map<String, dynamic>> _maps(dynamic v) =>
      (v as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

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

    final teacher = Map<String, dynamic>.from((_data['teacher'] as Map?) ?? {});
    final totals = Map<String, dynamic>.from((_data['totals'] as Map?) ?? {});
    final journey = _maps(_data['salaryJourney']);
    final loans = _maps(_data['loans']);
    final months = _maps(_data['months']);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          PageHeader(
            eyebrow: 'Account',
            title: 'My Payroll',
            description: [
              if ('${teacher['designation'] ?? ''}'.isNotEmpty) teacher['designation'],
              if ('${teacher['employeeId'] ?? ''}'.isNotEmpty) 'ID ${teacher['employeeId']}',
            ].join(' · '),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(children: [
              Expanded(child: StatTile(label: 'Monthly salary', value: _money(_data['currentMonthlySalary']), icon: Icons.payments_rounded)),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Net ${totals['ytdYear'] ?? ''}', value: _money(totals['ytdNet']), icon: Icons.trending_up_rounded, valueColor: AppColors.signalGreen)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(children: [
              Expanded(child: StatTile(label: 'Months paid out', value: '${totals['monthsProcessed'] ?? 0}', icon: Icons.calendar_month_rounded)),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Loan outstanding', value: _money(totals['outstandingLoan']), icon: Icons.account_balance_rounded, valueColor: AppColors.signalAmber)),
            ]),
          ),

          // Payslips
          _section('Payslips'),
          if (months.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: EmptyState(
                icon: Icons.receipt_long_rounded,
                title: 'No payslips yet',
                subtitle: 'Your payslips appear here once the master confirms a month\'s payroll.',
              ),
            )
          else
            for (final m in months)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(kRadiusLg),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => TeacherPayslipScreen(year: (m['year'] as num).toInt(), month: (m['month'] as num).toInt()),
                  )),
                  child: AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(_periodLabel(m['month'], m['year']), style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900)),
                          const SizedBox(height: 3),
                          Text('${m['presentDays']} present · ${m['payableDays']}/${m['daysInMonth']} payable days',
                              style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                          const SizedBox(height: 6),
                          AppBadge('${m['paymentStatus']}', tone: _statusTone('${m['paymentStatus']}')),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text(_money(m['netPay']), style: AppTheme.display(size: 16, weight: FontWeight.w700)),
                        Text('net pay', style: AppTheme.body(size: 10.5, color: AppColors.ink400)),
                        if ((m['pendingAmount'] as num? ?? 0) > 0)
                          Text('${_money(m['pendingAmount'])} pending', style: AppTheme.body(size: 10.5, color: AppColors.signalAmber)),
                      ]),
                      const Icon(Icons.chevron_right_rounded, color: AppColors.ink400),
                    ]),
                  ),
                ),
              ),

          // Salary journey
          if (journey.isNotEmpty) ...[
            _section('Salary journey'),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(children: [
                  for (final j in journey.reversed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(_periodLabel(j['month'], j['year']), style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink900)),
                            Text(j['isFirst'] == true ? 'Joining salary' : 'Revision', style: AppTheme.body(size: 11, color: AppColors.ink400)),
                          ]),
                        ),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(_money(j['monthlyGross']), style: AppTheme.body(size: 13, weight: FontWeight.w700, color: AppColors.ink900)),
                          if (j['isFirst'] != true && (j['change'] as num? ?? 0) != 0)
                            Text(
                              '${(j['change'] as num) > 0 ? '+' : ''}${_money(j['change'])} (${j['changePct']}%)',
                              style: AppTheme.body(size: 10.5, color: (j['change'] as num) > 0 ? AppColors.signalGreen : AppColors.signalRed),
                            ),
                        ]),
                      ]),
                    ),
                ]),
              ),
            ),
          ],

          // Loans
          if (loans.isNotEmpty) ...[
            _section('Loans & advances'),
            for (final l in loans)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: AppCard(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${l['type']}', style: AppTheme.body(size: 13, weight: FontWeight.w700, color: AppColors.ink900)),
                        Text('${_money(l['monthlyDeduction'])}/month deduction', style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                        const SizedBox(height: 6),
                        AppBadge('${l['status']}', tone: l['status'] == 'Closed' ? AppColors.signalGreen : AppColors.signalAmber),
                      ]),
                    ),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(_money(l['outstandingBalance']), style: AppTheme.display(size: 15, weight: FontWeight.w700)),
                      Text('of ${_money(l['principalAmount'])}', style: AppTheme.body(size: 10.5, color: AppColors.ink400)),
                    ]),
                  ]),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Text(t, style: AppTheme.display(size: 15, weight: FontWeight.w700)),
      );
}

/// One month's payslip — GET /api/teacher-payroll/me/:year/:month
class TeacherPayslipScreen extends StatefulWidget {
  final int year;
  final int month;
  const TeacherPayslipScreen({super.key, required this.year, required this.month});

  @override
  State<TeacherPayslipScreen> createState() => _TeacherPayslipScreenState();
}

class _TeacherPayslipScreenState extends State<TeacherPayslipScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _d = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final d = await TeacherApi.getMyPayslip(widget.year, widget.month);
      if (!mounted) return;
      setState(() {
        _d = d;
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

  List<Map<String, dynamic>> _maps(dynamic v) =>
      (v as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

  /// Non-zero numeric entries of an earnings/deductions object, labelled.
  List<MapEntry<String, num>> _lines(dynamic obj, {Set<String> skip = const {}}) {
    if (obj is! Map) return [];
    final out = <MapEntry<String, num>>[];
    obj.forEach((k, v) {
      if (v is num && v != 0 && !skip.contains(k.toString())) out.add(MapEntry(_humanize(k.toString()), v));
    });
    return out;
  }

  Widget _row(String label, String value, {bool bold = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Expanded(child: Text(label, style: AppTheme.body(size: 12.5, weight: bold ? FontWeight.w700 : FontWeight.w500, color: bold ? AppColors.ink900 : AppColors.ink600))),
          Text(value, style: AppTheme.body(size: 12.5, weight: bold ? FontWeight.w700 : FontWeight.w600, color: color ?? AppColors.ink900)),
        ]),
      );

  Widget _block(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: AppTheme.display(size: 14, weight: FontWeight.w700)),
            const SizedBox(height: 6),
            ...children,
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final title = _periodLabel(widget.month, widget.year);
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      appBar: AppBar(title: Text('Payslip · $title')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: AppColors.signalRed))),
                    AppButton(label: 'Retry', small: true, onPressed: _load),
                  ]),
                )
              : _body(),
    );
  }

  Widget _body() {
    final p = Map<String, dynamic>.from((_d['payroll'] as Map?) ?? {});
    final att = Map<String, dynamic>.from((p['attendance'] as Map?) ?? {});
    final earn = _lines(p['earnings'], skip: {'totalEarnings'});
    final ded = _lines(p['deductions'], skip: {'totalDeductions'});
    final salary = Map<String, dynamic>.from((_d['salary'] as Map?) ?? {});
    final heads = _maps(salary['heads']);
    final payments = [..._maps(_d['salaryPayments']), ..._maps(_d['advances'])];
    final status = '${p['paymentStatus'] ?? 'Pending'}';
    final totalEarn = (p['earnings'] as Map?)?['totalEarnings'];
    final totalDed = (p['deductions'] as Map?)?['totalDeductions'];

    return ListView(
      padding: const EdgeInsets.only(top: 16, bottom: 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: AppColors.navy900, borderRadius: BorderRadius.circular(kRadiusLg)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('NET PAY', style: AppTheme.mono(size: 10.5, weight: FontWeight.w600, color: Colors.white70)),
              const SizedBox(height: 4),
              Text(_money(p['netPay']), style: AppTheme.display(size: 28, weight: FontWeight.w700, color: Colors.white)),
              const SizedBox(height: 8),
              Row(children: [
                AppBadge(status, tone: _statusTone(status)),
                const SizedBox(width: 10),
                Text('Paid ${_money(p['paidAmount'])} · Pending ${_money(p['pendingAmount'])}', style: AppTheme.body(size: 11.5, color: Colors.white70)),
              ]),
            ]),
          ),
        ),
        _block('Attendance', [
          _row('Days in month', '${att['daysInMonth'] ?? '-'}'),
          _row('Present days', '${att['presentDays'] ?? '-'}'),
          _row('Payable days', '${att['payableDays'] ?? '-'}', bold: true),
        ]),
        if (earn.isNotEmpty)
          _block('Earnings', [
            for (final e in earn) _row(e.key, _money(e.value)),
            const Divider(height: 14),
            _row('Total earnings', _money(totalEarn), bold: true, color: AppColors.signalGreen),
          ]),
        if (ded.isNotEmpty)
          _block('Deductions', [
            for (final e in ded) _row(e.key, _money(e.value)),
            const Divider(height: 14),
            _row('Total deductions', _money(totalDed), bold: true, color: AppColors.signalRed),
          ]),
        if (heads.isNotEmpty)
          _block('Salary structure (monthly)', [
            for (final h in heads) _row('${h['head']}', _money(h['amount'])),
            const Divider(height: 14),
            _row('Monthly gross', _money(salary['monthlyGross']), bold: true),
          ]),
        if (payments.isNotEmpty)
          _block('Payments received', [
            for (final pay in payments)
              _row('${pay['mode'] ?? 'Payment'}${'${pay['note'] ?? ''}'.isEmpty ? '' : ' · ${pay['note']}'}', _money(pay['amount'])),
          ]),
      ],
    );
  }
}
