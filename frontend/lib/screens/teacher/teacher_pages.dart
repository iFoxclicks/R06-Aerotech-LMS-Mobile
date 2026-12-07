import 'teacher_notifications_screen.dart';
import '../../widgets/student/flutter__async_screen.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../services/api_client.dart';
import '../../services/api_service.dart';
import '../../models/student_model.dart';
import '../../models/teacher_model.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/list_page.dart';
import '../../widgets/row_card.dart';
import '../shared/notifications_screen.dart';

// =========================================================================
// TEACHER – STUDENT PERFORMANCE (already uses real API)
// =========================================================================
class TeacherPerformance extends StatelessWidget {
  const TeacherPerformance({super.key});

  @override
  Widget build(BuildContext context) {
    return AsyncScreen<Map<String, dynamic>>(
      loader: () => ApiService.getTeacherStudentPerformance(),
      builder: (ctx, data, reload) {
        final students = ((data['students'] as List?) ?? []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        return AppListPage<Map<String, dynamic>>(
          eyebrow: 'Students',
          title: 'Student Performance',
          description: 'Scores and attendance for the classes and subjects you teach.',
          items: students,
          searchKey: (s) => '${s['name'] ?? ''} ${s['roll'] ?? ''}',
          emptyIcon: Icons.leaderboard_outlined,
          itemBuilder: (ctx2, s) {
            final score = s['score'];
            final att = s['attendance'];
            return RowCard(
              title: '${s['name'] ?? 'Student'}',
              subtitle: [
                if ('${s['roll'] ?? ''}'.isNotEmpty) '${s['roll']}',
                if ('${s['className'] ?? ''}'.isNotEmpty) '${s['className']}',
                'Score ${score == null ? '—' : '$score%'}',
                'Attendance ${att == null ? '—' : '$att%'}',
              ].join(' · '),
              trailing: AppBadge('${s['status'] ?? '—'}'),
            );
          },
        );
      },
    );
  }
}

// =========================================================================
// TEACHER – REMARKS & FEEDBACK
// =========================================================================
class TeacherRemarks extends StatelessWidget {
  final String teacherId;
  const TeacherRemarks({super.key, required this.teacherId});

  static Color _sentimentColor(String s) {
    switch (s) {
      case 'Positive':
        return AppColors.signalGreen;
      case 'Needs Attention':
        return AppColors.signalRed;
      default:
        return AppColors.ink500;
    }
  }

  static String _date(dynamic v) {
    final d = DateTime.tryParse('${v ?? ''}')?.toLocal();
    return d == null ? '' : DateFormat('d MMM yyyy').format(d);
  }

  Future<void> _new(BuildContext context, VoidCallback reload) async {
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.adapt(AppColors.surface0),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusXl)),
      ),
      builder: (_) => _RemarkSheet(teacherId: teacherId),
    );
    if (ok == true && context.mounted) {
      toast(context, 'Remark sent. Student, director and master notified.');
      reload();
    }
  }

  Future<void> _delete(BuildContext context, Map<String, dynamic> r, VoidCallback reload) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete remark?'),
        content: const Text('This also removes the remark from the student\'s view.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await ApiService.deleteStudentRemark('${r['_id']}');
      if (context.mounted) {
        toast(context, 'Remark deleted');
        reload();
      }
    } catch (e) {
      if (context.mounted) {
        toast(context, e is ApiException ? e.message : 'Could not delete the remark', success: false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (teacherId.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: EmptyState(
          icon: Icons.comment_rounded,
          title: 'No teacher profile',
          subtitle: 'Your account is not linked to a teacher profile yet.',
        ),
      );
    }
    return AsyncScreen<List<Map<String, dynamic>>>(
      loader: () => ApiService.getTeacherRemarks(teacherId),
      errorMessage: 'Could not load your remarks right now. Pull down to retry.',
      builder: (ctx, remarks, reload) {
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            PageHeader(
              eyebrow: 'Students',
              title: 'Remarks & Feedback',
              description: 'Remarks are visible to the student, director and master.',
              action: AppButton(
                label: 'New',
                small: true,
                icon: Icons.add_rounded,
                onPressed: () => _new(ctx, reload),
              ),
            ),
            if (remarks.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: EmptyState(
                  icon: Icons.comment_rounded,
                  title: 'No remarks yet',
                  subtitle: 'Tap New to write a remark about a student you teach.',
                ),
              ),
            ...remarks.map((r) {
              final name = '${r['studentName'] ?? 'Student'}';
              final sentiment = '${r['sentiment'] ?? 'Neutral'}';
              final subject = '${r['subject'] ?? ''}';
              final roll = '${r['roll'] ?? ''}';
              final meta = [
                if (roll.isNotEmpty) 'Roll $roll',
                '${r['relation'] ?? ''}',
                if (subject.isNotEmpty) subject,
              ].where((e) => e.isNotEmpty).join(' · ');
              return Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: AppCard(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppAvatar(name, size: 34),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(name,
                                      style: AppTheme.body(size: 12.5, weight: FontWeight.w700, color: AppColors.ink900)),
                                ),
                                AppBadge(sentiment, tone: _sentimentColor(sentiment)),
                              ],
                            ),
                            if (meta.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(meta, style: AppTheme.body(size: 11, color: AppColors.ink500)),
                            ],
                            const SizedBox(height: 6),
                            Text('${r['message'] ?? ''}', style: AppTheme.body(size: 12, color: AppColors.ink600)),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                AppBadge('${r['category'] ?? 'General'}'),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(_date(r['createdAt']),
                                      style: AppTheme.body(size: 11, color: AppColors.ink500)),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: 'Delete remark',
                                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                                  onPressed: () => _delete(ctx, r, reload),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }
}

const _kSentiments = ['Positive', 'Neutral', 'Needs Attention'];
const _kCategories = ['Academic', 'Attendance', 'Behaviour', 'Participation', 'Achievement', 'General'];

class _RemarkSheet extends StatefulWidget {
  final String teacherId;
  const _RemarkSheet({required this.teacherId});

  @override
  State<_RemarkSheet> createState() => _RemarkSheetState();
}

class _RemarkSheetState extends State<_RemarkSheet> {
  List<Map<String, dynamic>> _students = [];
  bool _loading = true;
  String? _loadError;
  Map<String, dynamic>? _student;
  String? _subject;
  String _sentiment = 'Neutral';
  String _category = 'General';
  final _msg = TextEditingController();
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadStudents();
  }

  @override
  void dispose() {
    _msg.dispose();
    super.dispose();
  }

  Future<void> _loadStudents() async {
    try {
      final s = await ApiService.getRemarkStudents(widget.teacherId);
      if (!mounted) return;
      setState(() {
        _students = s;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e is ApiException ? e.message : 'Could not load your students.';
        _loading = false;
      });
    }
  }

  List<String> get _subjects =>
      ((_student?['subjects'] as List?) ?? const []).map((e) => '$e').toList();

  Future<void> _pickStudent() async {
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.adapt(AppColors.surface0),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusXl)),
      ),
      builder: (_) => _StudentPicker(students: _students),
    );
    if (picked != null) {
      setState(() {
        _student = picked;
        _subject = null;
        _error = null;
      });
    }
  }

  Future<void> _send() async {
    final text = _msg.text.trim();
    if (_student == null) {
      setState(() => _error = 'Choose a student first.');
      return;
    }
    if (text.isEmpty) {
      setState(() => _error = 'Please write the remark.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await ApiService.createStudentRemark(
        teacherId: widget.teacherId,
        studentId: '${_student!['_id']}',
        sentiment: _sentiment,
        category: _category,
        subject: _subject,
        message: text,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = e is ApiException ? e.message : 'Could not send the remark. Please try again.';
      });
    }
  }

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 6),
        child: Text(t, style: AppTheme.body(size: 12, weight: FontWeight.w700, color: AppColors.ink600)),
      );

  @override
  Widget build(BuildContext context) {
    final subjects = _subjects;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('New remark', style: AppTheme.body(size: 16, weight: FontWeight.w800, color: AppColors.ink900)),
              const SizedBox(height: 4),
              Text('The student, director and master will be notified.',
                  style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
              _label('Student'),
              if (_loading)
                const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator()))
              else if (_loadError != null)
                Text(_loadError!, style: AppTheme.body(color: AppColors.signalRed))
              else if (_students.isEmpty)
                Text('No students found for the classes you teach.',
                    style: AppTheme.body(size: 12, color: AppColors.ink500))
              else
                InkWell(
                  onTap: _pickStudent,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      suffixIcon: Icon(Icons.arrow_drop_down_rounded),
                    ),
                    child: Text(
                      _student == null
                          ? 'Choose a student'
                          : '${_student!['name']} · Roll ${_student!['roll']}',
                      style: AppTheme.body(
                        size: 13,
                        color: _student == null ? AppColors.ink500 : AppColors.ink900,
                      ),
                    ),
                  ),
                ),
              if (subjects.isNotEmpty) ...[
                _label('Subject (optional)'),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    ChoiceChip(
                      label: const Text('None'),
                      selected: _subject == null,
                      onSelected: (_) => setState(() => _subject = null),
                    ),
                    ...subjects.map((s) => ChoiceChip(
                          label: Text(s),
                          selected: _subject == s,
                          onSelected: (_) => setState(() => _subject = s),
                        )),
                  ],
                ),
              ],
              _label('Type of remark'),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: _kSentiments
                    .map((s) => ChoiceChip(
                          label: Text(s),
                          selected: _sentiment == s,
                          onSelected: (_) => setState(() => _sentiment = s),
                        ))
                    .toList(),
              ),
              _label('Category'),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: _kCategories
                    .map((c) => ChoiceChip(
                          label: Text(c),
                          selected: _category == c,
                          onSelected: (_) => setState(() => _category = c),
                        ))
                    .toList(),
              ),
              _label('Remark'),
              TextField(
                controller: _msg,
                maxLines: 4,
                maxLength: 1000,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: 'Write your remark…',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 4),
                Text(_error!, style: AppTheme.body(size: 12, color: AppColors.signalRed)),
              ],
              const SizedBox(height: 12),
              AppButton(
                label: _sending ? 'Sending…' : 'Send remark',
                icon: Icons.send_rounded,
                fullWidth: true,
                onPressed: (_sending || _loading || _students.isEmpty) ? null : _send,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudentPicker extends StatefulWidget {
  final List<Map<String, dynamic>> students;
  const _StudentPicker({required this.students});

  @override
  State<_StudentPicker> createState() => _StudentPickerState();
}

class _StudentPickerState extends State<_StudentPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final list = widget.students.where((s) {
      if (q.isEmpty) return true;
      return '${s['name']}'.toLowerCase().contains(q) ||
          '${s['roll']}'.toLowerCase().contains(q) ||
          '${s['classLabel']}'.toLowerCase().contains(q);
    }).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                autofocus: false,
                onChanged: (v) => setState(() => _q = v),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: 'Search by name, roll or class',
                ),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? Center(child: Text('No students match', style: AppTheme.body(color: AppColors.ink500)))
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (_, i) {
                        final s = list[i];
                        return ListTile(
                          leading: AppAvatar('${s['name']}', size: 34),
                          title: Text('${s['name']}'),
                          subtitle: Text('Roll ${s['roll']} · ${s['classLabel']}'),
                          trailing: s['isClassTeacher'] == true ? const AppBadge('Class teacher') : null,
                          onTap: () => Navigator.pop(context, s),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// =========================================================================
// TEACHER – NOTIFICATIONS
// =========================================================================
class TeacherNotifications extends StatelessWidget {
  final String teacherId;
  const TeacherNotifications({super.key, required this.teacherId});

  @override
  Widget build(BuildContext context) => const TeacherNotificationsScreen();
}

void _noop(String _) {}

void toast(BuildContext context, String msg, {bool success = true}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      backgroundColor: success ? Colors.green : Colors.red,
      duration: const Duration(seconds: 2),
    ),
  );
}