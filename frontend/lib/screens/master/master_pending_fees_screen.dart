import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/api_client.dart';
import '../../services/master_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

// ════════════════════════════════════════════════════════════════
//  PENDING FEES  — students who still owe fees, largest balance first
//  GET /api/master-dashboard/pending-fees?search=&collegeId=
//  due = billed fee items − confirmed receipts (same maths as the web revenue report)
// ════════════════════════════════════════════════════════════════

final NumberFormat _money = NumberFormat.decimalPattern('en_IN');
String _rs(num v) => '₹${_money.format(v.round())}';

class MasterPendingFeesScreen extends StatefulWidget {
  const MasterPendingFeesScreen({super.key});

  @override
  State<MasterPendingFeesScreen> createState() => _MasterPendingFeesScreenState();
}

class _MasterPendingFeesScreenState extends State<MasterPendingFeesScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _collegeId = '';
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _summary = {};
  List<Map<String, dynamic>> _colleges = [];
  List<Map<String, dynamic>> _students = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await MasterApi.getPendingFees(search: _search.text.trim(), collegeId: _collegeId);
      List<Map<String, dynamic>> list(dynamic v) =>
          (v is List ? v : const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
      if (!mounted) return;
      setState(() {
        _summary = (r['summary'] as Map?)?.cast<String, dynamic>() ?? {};
        if (_colleges.isEmpty) _colleges = list(r['colleges']);
        _students = list(r['students']);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiException ? (e.data?['message'] ?? e.message).toString() : e.toString();
      });
    }
  }

  num _n(dynamic v) => v is num ? v : 0;

  void _open(Map<String, dynamic> s) {
    final breakdown = ((s['breakdown'] as List?) ?? const []).whereType<Map>().toList();
    final name = '${s['name'] ?? ''}';
    final sub = ['${s['roll'] ?? ''}', '${s['college'] ?? ''}', '${s['batch'] ?? ''}'].where((x) => x.isNotEmpty && x != '-').join(' · ');
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  AppAvatar(name.isEmpty ? '?' : name, size: 46),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(name, style: AppTheme.display(size: 17)),
                      if (sub.isNotEmpty) Text(sub, style: AppTheme.body(size: 12, color: AppColors.ink500)),
                    ]),
                  ),
                ]),
                const SizedBox(height: 14),
                Row(children: [
                  _figure('Billed', _rs(_n(s['billed']))),
                  _figure('Paid', _rs(_n(s['paid']))),
                  _figure('Due', _rs(_n(s['due'])), warn: true),
                ]),
                if (_n(s['pendingReview']) > 0) ...[
                  const SizedBox(height: 10),
                  Text('${_rs(_n(s['pendingReview']))} in receipts is awaiting verification and is not counted as paid.',
                      style: AppTheme.body(size: 12, color: AppColors.gold500)),
                ],
                const SizedBox(height: 16),
                Text('WHERE THE BALANCE IS',
                    style: AppTheme.body(size: 9.5, weight: FontWeight.w700, color: AppColors.ink500).copyWith(letterSpacing: 1)),
                const SizedBox(height: 6),
                if (breakdown.isEmpty)
                  Text('Balance spread across fee items.', style: AppTheme.body(size: 13, color: AppColors.ink500))
                else
                  for (final b in breakdown)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('${b['feeType'] ?? 'Fee'}',
                                style: AppTheme.body(size: 13, weight: FontWeight.w600, color: AppColors.ink900)),
                            Text('Semester ${b['semester'] ?? '-'} · paid ${_rs(_n(b['paid']))} of ${_rs(_n(b['amount']))}',
                                style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                          ]),
                        ),
                        Text(_rs(_n(b['due'])),
                            style: AppTheme.body(size: 13, weight: FontWeight.w700, color: AppColors.signalRed)),
                      ]),
                    ),
                if ('${s['phone'] ?? ''}'.isNotEmpty || '${s['guardianPhone'] ?? ''}'.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  if ('${s['phone'] ?? ''}'.isNotEmpty) _contact(Icons.phone_outlined, 'Student', '${s['phone']}'),
                  if ('${s['guardianPhone'] ?? ''}'.isNotEmpty) _contact(Icons.family_restroom_rounded, 'Guardian', '${s['guardianPhone']}'),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _contact(IconData icon, String who, String phone) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(children: [
          Icon(icon, size: 16, color: AppColors.ink500),
          const SizedBox(width: 8),
          Text('$who: ', style: AppTheme.body(size: 12.5, color: AppColors.ink500)),
          Expanded(child: SelectableText(phone, style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink900))),
        ]),
      );

  Widget _figure(String label, String value, {bool warn = false}) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label.toUpperCase(), style: AppTheme.body(size: 9, color: AppColors.ink500)),
          const SizedBox(height: 2),
          Text(value,
              style: AppTheme.body(size: 14, weight: FontWeight.w700, color: warn ? AppColors.signalRed : AppColors.ink900)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const PageHeader(
            eyebrow: 'Finance',
            title: 'Pending Fees',
            description: 'Students with an unpaid balance, largest first.',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(child: StatTile(label: 'Outstanding', value: _rs(_n(_summary['outstanding'])), valueColor: AppColors.signalRed)),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Students owing', value: '${_n(_summary['owing']).toInt()}')),
            ]),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _search,
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), _load);
              },
              decoration: const InputDecoration(
                hintText: 'Search by student name or roll no.',
                prefixIcon: Icon(Icons.search_rounded),
                border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
                isDense: true,
              ),
            ),
          ),
          if (_colleges.length > 1)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                children: [
                  for (final c in [
                    {'id': '', 'name': 'All colleges'},
                    ..._colleges,
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text('${c['name']}'),
                        selected: _collegeId == '${c['id']}',
                        onSelected: (_) {
                          _collegeId = '${c['id']}';
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                const Icon(Icons.cloud_off_rounded, size: 36, color: AppColors.ink400),
                const SizedBox(height: 10),
                Text(_error!, textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: AppColors.ink500)),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                    onPressed: _load, icon: const Icon(Icons.refresh_rounded, size: 18), label: const Text('Try again')),
              ]),
            )
          else if (_students.isEmpty)
            const EmptyState(
              icon: Icons.check_circle_outline_rounded,
              title: 'No pending fees',
              subtitle: 'No student has an unpaid balance for this filter.',
            )
          else
            for (final s in _students)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: AppCard(
                  padding: const EdgeInsets.all(12),
                  onTap: () => _open(s),
                  child: Row(children: [
                    AppAvatar('${s['name'] ?? '?'}', size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${s['name'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.body(size: 14, weight: FontWeight.w700, color: AppColors.ink900)),
                        const SizedBox(height: 2),
                        Text(
                          ['${s['roll'] ?? ''}', '${s['college'] ?? ''}', '${s['batch'] ?? ''}']
                              .where((x) => x.isNotEmpty && x != '-')
                              .join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                        ),
                        const SizedBox(height: 2),
                        Text('Paid ${_rs(_n(s['paid']))} of ${_rs(_n(s['billed']))}',
                            style: AppTheme.body(size: 11, color: AppColors.ink500)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(_rs(_n(s['due'])),
                          style: AppTheme.body(size: 14, weight: FontWeight.w800, color: AppColors.signalRed)),
                      Text('due', style: AppTheme.body(size: 10, color: AppColors.ink500)),
                    ]),
                  ]),
                ),
              ),
        ],
      ),
    );
  }
}
