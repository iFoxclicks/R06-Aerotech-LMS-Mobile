import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../services/material_submission_api.dart';
import '../../services/teacher_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../shared/protected_viewers.dart';
import 'teacher_material_screens.dart';

/// Materials & Videos = the teacher's upload hub (same as the web page).
///  - My Subjects      : browse by subject -> unit (structure)
///  - Materials&Videos : everything you uploaded across ALL subjects, with
///                       its approval status.
///
/// Data (all real, nothing hard-coded):
///  - GET /api/teachers/my-subjects            -> subjects + units
///  - GET /api/material-submissions/mine       -> uploads + approval status
///  - GET /api/courses/:id                     -> approved (live) materials
class TeacherMaterialsHubScreen extends StatefulWidget {
  const TeacherMaterialsHubScreen({super.key});

  @override
  State<TeacherMaterialsHubScreen> createState() => _TeacherMaterialsHubScreenState();
}

class _TeacherMaterialsHubScreenState extends State<TeacherMaterialsHubScreen> {
  static const _priority = {'Correction Requested': 0, 'Rejected': 1, 'Pending': 2, 'Live': 3};
  static const _typeChips = ['All', 'Video', 'PPT', 'PDF', 'Document'];

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _subjects = [];
  List<Map<String, dynamic>> _subs = [];
  // subjectId -> unitId -> live materials
  final Map<String, Map<String, List<Map<String, dynamic>>>> _live = {};

  String _status = 'all'; // all | Live | Pending | attention
  String _type = 'All';
  String _subject = 'all';
  String _query = '';
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // ------------------------------------------------------------------ data
  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final results = await Future.wait([
        TeacherApi.getMySubjects(),
        MaterialSubmissionApi.getMine(),
      ]);
      final subjects = results[0];
      final subs = results[1];

      final live = <String, Map<String, List<Map<String, dynamic>>>>{};
      final seen = <String>{};
      await Future.wait(subjects.where((s) => s['courseId'] != null && s['subjectId'] != null).map((s) async {
        final sid = s['subjectId'].toString();
        if (!seen.add(sid)) return; // same subject taught in two classes
        live[sid] = await MaterialSubmissionApi.getLiveMaterials(s['courseId'].toString(), sid);
      }));

      if (!mounted) return;
      setState(() {
        _subjects = subjects;
        _subs = subs;
        _live
          ..clear()
          ..addAll(live);
        _error = null;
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

  List<Map<String, dynamic>> _unitsOf(Map<String, dynamic> subject) =>
      (subject['units'] as List? ?? []).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

  DateTime _when(Map<String, dynamic> it) =>
      DateTime.tryParse('${it['when'] ?? ''}') ?? DateTime.fromMillisecondsSinceEpoch(0);

  List<Map<String, dynamic>> _buildItems() {
    final approvedByMaterial = <String, Map<String, dynamic>>{};
    for (final s in _subs) {
      if (s['status'] == 'Approved' && s['approvedMaterialId'] != null) {
        approvedByMaterial[s['approvedMaterialId'].toString()] = s;
      }
    }

    final seen = <String>{};
    final out = <Map<String, dynamic>>[];

    for (final sj in _subjects) {
      final sid = sj['subjectId']?.toString();
      if (sid == null) continue;
      final liveByUnit = _live[sid] ?? const <String, List<Map<String, dynamic>>>{};
      final units = _unitsOf(sj);
      for (var ui = 0; ui < units.length; ui++) {
        final u = units[ui];
        final unitId = u['_id'].toString();
        for (final m in (liveByUnit[unitId] ?? const <Map<String, dynamic>>[])) {
          final mid = m['_id']?.toString();
          if (mid == null || !seen.add(mid)) continue;
          final mine = approvedByMaterial[mid];
          out.add({
            'id': 'live-$mid',
            'kind': 'live',
            'status': 'Live',
            'type': m['type']?.toString() ?? 'Document',
            'name': (m['name'] ?? 'Material').toString(),
            'size': m['size'],
            'subjectId': sid,
            'subjectName': sj['name']?.toString() ?? '',
            'subjectCode': sj['code']?.toString() ?? '',
            'unitName': u['name']?.toString() ?? '',
            'mine': mine != null,
            'when': mine?['reviewedAt'],
            'courseId': sj['courseId']?.toString(),
            'unitId': unitId,
            'materialId': mid,
          });
        }
      }
    }

    for (final s in _subs.where((x) => x['status'] != 'Approved')) {
      out.add({
        'id': 'sub-${s['_id']}',
        'kind': 'sub',
        'sub': s,
        'status': s['status']?.toString() ?? 'Pending',
        'type': s['type']?.toString() ?? 'Document',
        'name': (s['name'] ?? 'Upload').toString(),
        'size': s['size'],
        'subjectId': s['subjectId']?.toString() ?? '',
        'subjectName': s['subjectName']?.toString() ?? '',
        'subjectCode': s['subjectCode']?.toString() ?? '',
        'unitName': (s['unitName'] ?? s['newUnitName'] ?? '').toString(),
        'newUnit': (s['newUnitName'] ?? '').toString().isNotEmpty,
        'when': s['createdAt'],
        'reviewNote': s['reviewNote'],
      });
    }

    out.sort((a, b) {
      final pa = _priority[a['status']] ?? 9;
      final pb = _priority[b['status']] ?? 9;
      if (pa != pb) return pa.compareTo(pb);
      return _when(b).compareTo(_when(a));
    });
    return out;
  }

  bool _matchesStatus(Map<String, dynamic> it) {
    switch (_status) {
      case 'all':
        return true;
      case 'attention':
        return it['status'] == 'Correction Requested' || it['status'] == 'Rejected';
      default:
        return it['status'] == _status;
    }
  }

  // --------------------------------------------------------------- actions
  bool get _canUpload => _subjects.any((s) => s['subjectId'] != null && s['courseId'] != null);

  Future<void> _upload() async {
    final eligible = _subjects.where((s) => s['subjectId'] != null && s['courseId'] != null).toList();
    if (eligible.isEmpty) return;

    Map<String, dynamic>? subject;
    if (eligible.length == 1) {
      subject = eligible.first;
    } else {
      subject = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        useSafeArea: true,
        backgroundColor: AppTheme.adapt(AppColors.surface0),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(kRadiusXl)),
        ),
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            children: [
              Text('Upload to which subject?', style: AppTheme.display(size: 16)),
              const SizedBox(height: 8),
              for (final s in eligible)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${(s['code'] ?? '').toString().isEmpty ? '' : '${s['code']} — '}${s['name']}',
                      style: AppTheme.body(size: 13.5, weight: FontWeight.w600, color: AppColors.ink900)),
                  subtitle: Text(
                    [s['semesterLabel'], s['classLabel']].where((e) => e != null && e.toString().isNotEmpty).join(' · '),
                    style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                  ),
                  onTap: () => Navigator.pop(ctx, s),
                ),
            ],
          ),
        ),
      );
    }
    if (subject == null || !mounted) return;

    final msg = await showUploadMaterialSheet(context, subject: subject);
    if (msg != null && mounted) {
      toast(context, msg);
      _load(silent: true);
    }
  }

  Future<void> _resubmit(Map<String, dynamic> sub, {bool replaceFile = false}) async {
    PlatformFile? f;
    if (replaceFile) {
      final res = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: MaterialSubmissionApi.pickerExtensions,
        withData: kIsWeb,
      );
      f = res?.files.single;
      if (f == null) return;
      if (kIsWeb && f.bytes == null) return;
      if (!kIsWeb && f.path == null) return;
      if (MaterialSubmissionApi.detectType(f.name).isEmpty) {
        if (mounted) toast(context, "That file type isn't supported.", success: false);
        return;
      }
    }
    final id = sub['_id'].toString();
    setState(() => _busyId = id);
    try {
      await MaterialSubmissionApi.resubmit(
        id: id,
        name: f?.name,
        type: f != null ? MaterialSubmissionApi.detectType(f.name) : null,
        filePath: kIsWeb ? null : f?.path,
        fileBytes: f?.bytes,
        fileName: f?.name,
      );
      if (!mounted) return;
      toast(context, 'Resubmitted for approval.');
      await _load(silent: true);
    } catch (e) {
      if (mounted) toast(context, e.toString(), success: false);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _remove(Map<String, dynamic> sub) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this upload?'),
        content: Text('"${sub['name']}" will be deleted and won\'t be sent for approval.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    final id = sub['_id'].toString();
    setState(() => _busyId = id);
    try {
      await MaterialSubmissionApi.delete(id);
      if (!mounted) return;
      toast(context, 'Upload removed.');
      await _load(silent: true);
    } catch (e) {
      if (mounted) toast(context, e.toString(), success: false);
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  void _openItem(Map<String, dynamic> it) {
    final String url;
    if (it['kind'] == 'live') {
      url = MaterialSubmissionApi.liveMaterialUrl(
          it['courseId'].toString(), it['unitId'].toString(), it['materialId'].toString());
    } else {
      url = MaterialSubmissionApi.submissionFileUrl((it['sub'] as Map)['_id'].toString());
    }
    openProtectedContent(context, url: url, title: it['name'].toString());
  }

  // -------------------------------------------------------------------- UI
  static IconData _typeIcon(String? t) => switch (t) {
        'Video' => Icons.videocam_rounded,
        'PPT' => Icons.slideshow_rounded,
        'PDF' => Icons.picture_as_pdf_rounded,
        _ => Icons.description_rounded,
      };

  static String _timeAgo(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}');
    if (d == null) return '';
    final mins = DateTime.now().difference(d.toLocal()).inMinutes.clamp(1, 1 << 30);
    if (mins < 60) return '$mins min ago';
    final hrs = (mins / 60).round();
    if (hrs < 24) return '$hrs hr ago';
    final days = (hrs / 24).round();
    if (days < 30) return '$days day${days > 1 ? 's' : ''} ago';
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final l = d.toLocal();
    return '${l.day} ${m[l.month - 1]}';
  }

  Widget _chip(String label, bool active, VoidCallback onTap, {int? count}) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            color: active ? AppColors.navy900 : AppTheme.adapt(AppColors.surface0),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: active ? AppColors.navy900 : AppTheme.adapt(AppColors.surface300)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label,
                  style: AppTheme.body(
                      size: 12,
                      weight: FontWeight.w600,
                      color: active ? Colors.white : AppColors.ink600)),
              if (count != null) ...[
                const SizedBox(width: 6),
                Text('$count',
                    style: AppTheme.body(
                        size: 11, color: active ? Colors.white70 : AppColors.ink400)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.adapt(AppColors.surface50),
      floatingActionButton: _loading || _error != null
          ? null
          : FloatingActionButton.extended(
              onPressed: _canUpload ? _upload : null,
              backgroundColor: _canUpload ? AppColors.navy900 : AppColors.ink400,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.upload_file_rounded),
              label: Text('Upload New',
                  style: AppTheme.body(size: 13, weight: FontWeight.w600, color: Colors.white)),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!,
                            textAlign: TextAlign.center,
                            style: AppTheme.body(size: 13, color: AppColors.signalRed)),
                      ),
                      AppButton(label: 'Retry', small: true, onPressed: _load),
                    ],
                  ),
                )
              : _content(),
    );
  }

  Widget _content() {
    final items = _buildItems();
    final counts = {'all': items.length, 'Live': 0, 'Pending': 0, 'attention': 0};
    for (final i in items) {
      if (i['status'] == 'Live') {
        counts['Live'] = counts['Live']! + 1;
      } else if (i['status'] == 'Pending') {
        counts['Pending'] = counts['Pending']! + 1;
      } else {
        counts['attention'] = counts['attention']! + 1;
      }
    }

    final q = _query.trim().toLowerCase();
    final visible = items.where((i) {
      if (!_matchesStatus(i)) return false;
      if (_type != 'All' && i['type'] != _type) return false;
      if (_subject != 'all' && i['subjectId'] != _subject) return false;
      if (q.isNotEmpty && !'${i['name']} ${i['subjectName']} ${i['unitName']}'.toLowerCase().contains(q)) {
        return false;
      }
      return true;
    }).toList();

    // distinct subjects for the filter
    final subjectOpts = <String, String>{};
    for (final s in _subjects) {
      final id = s['subjectId']?.toString();
      if (id == null) continue;
      subjectOpts.putIfAbsent(
          id, () => '${(s['code'] ?? '').toString().isEmpty ? '' : '${s['code']} — '}${s['name']}');
    }
    if (_subject != 'all' && !subjectOpts.containsKey(_subject)) _subject = 'all';

    final attention = counts['attention']!;

    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          const PageHeader(
            eyebrow: 'Teaching',
            title: 'Materials & Videos',
            description: "Everything you've uploaded across all your subjects — and where it stands with the master.",
          ),

          // How it works
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.navy900,
                borderRadius: BorderRadius.circular(kRadiusLg),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Icon(Icons.verified_user_rounded, size: 14, color: AppColors.gold300),
                    const SizedBox(width: 6),
                    Text('NOTHING GOES LIVE WITHOUT APPROVAL',
                        style: AppTheme.mono(size: 10.5, weight: FontWeight.w600, color: Colors.white70)),
                  ]),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _step(Icons.upload_rounded, 'You upload', null),
                      const Icon(Icons.chevron_right_rounded, color: Colors.white30, size: 18),
                      _step(Icons.hourglass_top_rounded, 'Master reviews', counts['Pending']),
                      const Icon(Icons.chevron_right_rounded, color: Colors.white30, size: 18),
                      _step(Icons.check_circle_rounded, 'Live in course', counts['Live']),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Stats
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(children: [
              Expanded(child: StatTile(label: 'Live', value: '${counts['Live']}', icon: Icons.check_circle_rounded, valueColor: AppColors.signalGreen)),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Pending', value: '${counts['Pending']}', icon: Icons.hourglass_top_rounded, valueColor: AppColors.signalAmber)),
              const SizedBox(width: 10),
              Expanded(child: StatTile(label: 'Attention', value: '$attention', icon: Icons.warning_amber_rounded, valueColor: AppColors.signalRed)),
            ]),
          ),

          if (attention > 0 && _status != 'attention')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: InkWell(
                onTap: () => setState(() => _status = 'attention'),
                borderRadius: BorderRadius.circular(kRadiusMd),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: AppColors.signalRed.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(kRadiusMd),
                    border: Border.all(color: AppColors.signalRed.withOpacity(0.3)),
                  ),
                  child: Row(children: [
                    const Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.signalRed),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '$attention upload${attention > 1 ? 's need' : ' needs'} your attention — the master left feedback.',
                        style: AppTheme.body(size: 12.5, color: AppColors.ink900),
                      ),
                    ),
                    const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.signalRed),
                  ]),
                ),
              ),
            ),

          // Search + subject filter
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search by file, subject or unit…',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
              ),
            ),
          ),
          if (subjectOpts.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: DropdownButtonFormField<String>(
                value: _subject,
                isExpanded: true,
                decoration: InputDecoration(
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
                ),
                items: [
                  const DropdownMenuItem(value: 'all', child: Text('All subjects')),
                  for (final e in subjectOpts.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setState(() => _subject = v ?? 'all'),
              ),
            ),

          // Chips
          SizedBox(
            height: 38,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                _chip('All', _status == 'all', () => setState(() => _status = 'all'), count: counts['all']),
                _chip('Live', _status == 'Live', () => setState(() => _status = 'Live'), count: counts['Live']),
                _chip('Pending', _status == 'Pending', () => setState(() => _status = 'Pending'), count: counts['Pending']),
                _chip('Needs attention', _status == 'attention', () => setState(() => _status = 'attention'), count: attention),
                const SizedBox(width: 6),
                for (final t in _typeChips)
                  _chip(t == 'All' ? 'All types' : (t == 'PPT' ? 'PPTs' : '${t}s'), _type == t, () => setState(() => _type = t)),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // List
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: EmptyState(
                icon: Icons.upload_file_rounded,
                title: 'No materials yet',
                subtitle: _canUpload
                    ? 'Upload your first video, PPT, PDF or document. It goes to the master for approval, then shows up in the course.'
                    : "Your subjects aren't in the course curriculum yet — ask the master to add them in Course Builder.",
              ),
            )
          else if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(children: [
                const EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Nothing matches these filters',
                  subtitle: 'Try a different search or clear the filters.',
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _status = 'all';
                    _type = 'All';
                    _subject = 'all';
                    _query = '';
                  }),
                  child: const Text('Clear filters'),
                ),
              ]),
            )
          else
            for (final it in visible)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: _itemCard(it),
              ),
        ],
      ),
    );
  }

  Widget _step(IconData icon, String title, int? count) {
    return Expanded(
      child: Column(children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: Colors.white.withOpacity(0.14),
          child: Icon(icon, size: 18, color: Colors.white),
        ),
        const SizedBox(height: 6),
        Text(
          count != null && count > 0 ? '$title ($count)' : title,
          textAlign: TextAlign.center,
          style: AppTheme.body(size: 11, weight: FontWeight.w600, color: Colors.white),
        ),
      ]),
    );
  }

  Widget _itemCard(Map<String, dynamic> it) {
    final status = it['status'].toString();
    final (label, tone) = switch (status) {
      'Live' => ('Live in course', AppColors.signalGreen),
      'Correction Requested' => ('Needs correction', AppColors.signalBlue),
      'Rejected' => ('Rejected', AppColors.signalRed),
      _ => ('Awaiting approval', AppColors.signalAmber),
    };
    final isSub = it['kind'] == 'sub';
    final sub = isSub ? Map<String, dynamic>.from(it['sub'] as Map) : null;
    final id = sub?['_id']?.toString();
    final busy = id != null && _busyId == id;
    final note = (it['reviewNote'] ?? '').toString();
    final hasFile = !isSub || sub!['hasFile'] == true;

    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: tone.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(kRadiusMd),
                ),
                child: Icon(_typeIcon(it['type']?.toString()), size: 19, color: tone),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(it['name'].toString(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body(size: 13, weight: FontWeight.w700, color: AppColors.ink900)),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if ('${it['subjectCode']}'.isNotEmpty) '${it['subjectCode']}',
                        if ('${it['subjectName']}'.isNotEmpty) '${it['subjectName']}',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                    ),
                    if ('${it['unitName']}'.isNotEmpty)
                      Text(
                        it['newUnit'] == true ? 'Proposed unit: ${it['unitName']}' : '${it['unitName']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.body(size: 11, color: AppColors.ink400),
                      ),
                  ],
                ),
              ),
              if (busy)
                const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              AppBadge(label, tone: tone),
              if (it['mine'] == true) const AppBadge('Uploaded by you', tone: AppColors.gold600),
              if (it['size'] != null && '${it['size']}'.isNotEmpty)
                Text('${it['size']}', style: AppTheme.body(size: 11, color: AppColors.ink400)),
              if (_timeAgo(it['when']).isNotEmpty)
                Text(_timeAgo(it['when']), style: AppTheme.body(size: 11, color: AppColors.ink400)),
            ],
          ),
          if (note.isNotEmpty && status != 'Pending' && status != 'Live') ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.adapt(AppColors.surface50),
                borderRadius: BorderRadius.circular(kRadiusMd),
                border: Border.all(color: AppTheme.adapt(AppColors.surface200)),
              ),
              child: Text('Master: $note', style: AppTheme.body(size: 11.5, color: AppColors.ink600)),
            ),
          ],
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            children: [
              if (hasFile)
                TextButton(onPressed: () => _openItem(it), child: const Text('View')),
              if (isSub && status == 'Correction Requested') ...[
                TextButton(
                    onPressed: busy ? null : () => _resubmit(sub!, replaceFile: true),
                    child: const Text('Replace file & resubmit')),
                TextButton(onPressed: busy ? null : () => _resubmit(sub!), child: const Text('Resubmit')),
              ],
              if (isSub)
                TextButton(
                  onPressed: busy ? null : () => _remove(sub!),
                  style: TextButton.styleFrom(foregroundColor: AppColors.signalRed),
                  child: const Text('Remove'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
