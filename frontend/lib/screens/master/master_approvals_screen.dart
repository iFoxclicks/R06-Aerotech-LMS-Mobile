import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../shared/protected_viewers.dart';

/// Master review queue for teacher uploads — the mobile version of the web
/// Approvals page (study materials + question banks).
/// Backend: /api/material-submissions and /api/question-bank-submissions.
class MasterApprovalsScreen extends StatefulWidget {
  const MasterApprovalsScreen({super.key});

  @override
  State<MasterApprovalsScreen> createState() => _MasterApprovalsScreenState();
}

class _MasterApprovalsScreenState extends State<MasterApprovalsScreen> {
  static const _statuses = ['Pending', 'Correction Requested', 'Rejected', 'Approved'];

  bool _questionBank = false;
  String _status = 'Pending';
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic> _counts = {};
  final Set<String> _busy = {};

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
      final res = await Future.wait([
        ApiService.getSubmissions(questionBank: _questionBank, status: _status),
        ApiService.getSubmissionCounts(questionBank: _questionBank),
      ]);
      if (!mounted) return;
      setState(() {
        _items = res[0] as List<Map<String, dynamic>>;
        _counts = res[1] as Map<String, dynamic>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  void _snack(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: error ? AppColors.signalRed : null),
    );
  }

  Future<String?> _askNote(String title, String hint) async {
    final c = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          maxLines: 3,
          autofocus: true,
          decoration: InputDecoration(hintText: hint, border: const OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              if (c.text.trim().length < 3) return; // backend requires a short note
              Navigator.pop(ctx, c.text.trim());
            },
            child: const Text('Send'),
          ),
        ],
      ),
    );
    c.dispose();
    return note;
  }

  Future<void> _review(Map<String, dynamic> item, String action) async {
    final id = '${item['_id']}';
    String note = '';
    if (action == 'approve') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Approve this upload?'),
          content: Text(_questionBank
              ? 'It will be added to the unit’s question bank.'
              : 'It will go live in the course unit for students.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Approve')),
          ],
        ),
      );
      if (ok != true) return;
    } else {
      final n = await _askNote(
        action == 'reject' ? 'Reject upload' : 'Request correction',
        'Write a short note for the teacher',
      );
      if (n == null) return;
      note = n;
    }

    setState(() => _busy.add(id));
    try {
      await ApiService.reviewSubmission(
        questionBank: _questionBank,
        id: id,
        action: action,
        note: note,
      );
      if (!mounted) return;
      _snack(action == 'approve'
          ? 'Approved'
          : action == 'reject'
              ? 'Rejected — teacher notified'
              : 'Sent back for correction');
      _busy.remove(id);
      await _load();
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy.remove(id));
      _snack(e.toString(), error: true);
    }
  }

  Color _tone(String status) {
    switch (status) {
      case 'Approved':
        return AppColors.signalGreen;
      case 'Rejected':
        return AppColors.signalRed;
      case 'Correction Requested':
        return AppColors.signalAmber;
      default:
        return AppColors.gold600;
    }
  }

  String _date(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}');
    return d == null ? '' : DateFormat('dd MMM yyyy').format(d.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const PageHeader(
            eyebrow: 'Operations',
            title: 'Approvals',
            description: 'Review study materials and question banks uploaded by teachers.',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Materials'), icon: Icon(Icons.video_library_outlined)),
                ButtonSegment(value: true, label: Text('Question banks'), icon: Icon(Icons.quiz_outlined)),
              ],
              selected: {_questionBank},
              onSelectionChanged: (v) {
                _questionBank = v.first;
                _load();
              },
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                for (final st in _statuses)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text('$st (${(_counts[st] as num?)?.toInt() ?? 0})'),
                      selected: _status == st,
                      onSelected: (_) {
                        _status = st;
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
                Text(_error!, textAlign: TextAlign.center, style: AppTheme.body(size: 13, color: AppColors.ink500)),
                const SizedBox(height: 10),
                ElevatedButton(onPressed: _load, child: const Text('Retry')),
              ]),
            )
          else if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text('Nothing here — no $_status uploads.',
                    style: AppTheme.body(size: 13, color: AppColors.ink500)),
              ),
            )
          else
            for (final it in _items) _card(it),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> it) {
    final id = '${it['_id']}';
    final status = '${it['status'] ?? 'Pending'}';
    final busy = _busy.contains(id);
    final where = [
      '${it['courseName'] ?? ''}',
      '${it['subjectName'] ?? ''}',
      '${it['unitName'] ?? it['newUnitName'] ?? ''}',
    ].where((x) => x.isNotEmpty).join(' › ');
    final meta = [
      '${it['type'] ?? ''}',
      if (_questionBank && '${it['kind'] ?? ''}'.isNotEmpty) '${it['kind']}',
      if (_questionBank && '${it['difficulty'] ?? ''}'.isNotEmpty) '${it['difficulty']}',
      if ('${it['size'] ?? ''}'.isNotEmpty) '${it['size']}',
    ].where((x) => x.isNotEmpty).join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Text('${it['name'] ?? 'Untitled'}',
                    style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900)),
              ),
              AppBadge(status, tone: _tone(status)),
            ]),
            const SizedBox(height: 3),
            Text('${it['teacherName'] ?? 'Teacher'} · ${_date(it['createdAt'])}',
                style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
            if (where.isNotEmpty)
              Text(where, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
            if (meta.isNotEmpty)
              Text(meta, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
            if ('${it['note'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Teacher note: ${it['note']}', style: AppTheme.body(size: 12, color: AppColors.ink900)),
            ],
            if ('${it['reviewNote'] ?? ''}'.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Your note: ${it['reviewNote']}',
                  style: AppTheme.body(size: 12, color: AppColors.ink500)),
            ],
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              if (it['hasFile'] == true)
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => openProtectedContent(
                            context,
                            title: '${it['name'] ?? 'Upload'}',
                            url: ApiService.submissionPreviewUrl(questionBank: _questionBank, id: id),
                          ),
                  icon: const Icon(Icons.visibility_outlined, size: 18),
                  label: const Text('Preview'),
                ),
              if (status == 'Pending') ...[
                ElevatedButton(
                  onPressed: busy ? null : () => _review(it, 'approve'),
                  child: busy
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Approve'),
                ),
                OutlinedButton(
                  onPressed: busy ? null : () => _review(it, 'request-correction'),
                  child: const Text('Request correction'),
                ),
                OutlinedButton(
                  onPressed: busy ? null : () => _review(it, 'reject'),
                  child: const Text('Reject'),
                ),
              ],
            ]),
          ],
        ),
      ),
    );
  }
}
