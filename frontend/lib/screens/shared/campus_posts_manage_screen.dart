import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/api_client.dart';
import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

/// Newsletter, alumni interviews, placement drives and announcements — manage side.
/// Master and director only. Same endpoints as the web NewsletterHub (/api/campus-posts).
class CampusPostsManageScreen extends StatefulWidget {
  final bool isMaster;
  const CampusPostsManageScreen({super.key, this.isMaster = true});

  @override
  State<CampusPostsManageScreen> createState() => _CampusPostsManageScreenState();
}

const _kTypes = ['Placement Drive', 'Interview', 'Newsletter', 'Announcement'];
const _kMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _s(dynamic v) => (v ?? '').toString().trim();

String _fmt(dynamic v) {
  final d = DateTime.tryParse(_s(v))?.toLocal();
  return d == null ? '' : '${d.day} ${_kMonths[d.month - 1]} ${d.year}';
}

String _err(Object e) => e is ApiException ? e.message : 'Something went wrong. Please try again.';

class _CampusPostsManageScreenState extends State<CampusPostsManageScreen> {
  List<Map<String, dynamic>> _posts = [];
  bool _loading = true;
  String _error = '';
  String _filter = 'All';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _posts.isEmpty;
      _error = '';
    });
    try {
      final list = await ApiService.getCampusPosts();
      if (!mounted) return;
      setState(() {
        _posts = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _err(e);
      });
    }
  }

  Future<void> _openForm([Map<String, dynamic>? post]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _PostForm(isMaster: widget.isMaster, post: post),
    );
    if (saved == true) {
      if (mounted) toast(context, post == null ? 'Posted' : 'Post updated');
      _load();
    }
  }

  Future<void> _delete(Map<String, dynamic> p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this post?'),
        content: Text('"${_s(p['title'])}" will be removed for everyone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ApiService.deleteCampusPost(_s(p['_id']));
      if (!mounted) return;
      toast(context, 'Deleted');
      _load();
    } catch (e) {
      if (mounted) toast(context, _err(e), success: false);
    }
  }

  void _responses(Map<String, dynamic> p) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ResponsesSheet(post: p),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = _filter == 'All' ? _posts : _posts.where((p) => _s(p['type']) == _filter).toList();
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New post'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            const PageHeader(
              eyebrow: 'Outcomes',
              title: 'Newsletter & Placements',
              description: 'Post drives, interviews, newsletters and notices. Students are notified.',
            ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final t in ['All', ..._kTypes])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(label: Text(t), selected: _filter == t, onSelected: (_) => setState(() => _filter = t)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
            else if (_error.isNotEmpty)
              EmptyState(icon: Icons.cloud_off_rounded, title: 'Could not load', subtitle: '$_error Pull down to retry.')
            else if (shown.isEmpty)
              const EmptyState(icon: Icons.campaign_outlined, title: 'Nothing posted yet', subtitle: 'Tap "New post" to add one.')
            else
              for (final p in shown)
                Padding(padding: const EdgeInsets.only(bottom: 10), child: _card(p)),
          ],
        ),
      ),
    );
  }

  Widget _card(Map<String, dynamic> p) {
    final counts = p['counts'] is Map ? p['counts'] as Map : const {};
    final voting = p['allowVoting'] == true;
    final deadline = _fmt(p['deadline']);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppBadge(_s(p['type']).isEmpty ? 'Post' : _s(p['type'])),
              if (p['pinned'] == true) ...[
                const SizedBox(width: 6),
                const Icon(Icons.push_pin_rounded, size: 14, color: AppColors.signalAmber),
              ],
              if (p['closed'] == true) ...[const SizedBox(width: 6), const AppBadge('Closed')],
              const Spacer(),
              PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'edit') _openForm(p);
                  if (v == 'responses') _responses(p);
                  if (v == 'delete') _delete(p);
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  if (voting) const PopupMenuItem(value: 'responses', child: Text('Responses')),
                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                ],
              ),
            ],
          ),
          Text(_s(p['title']), style: AppTheme.display(size: 14.5)),
          if (_s(p['summary']).isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(_s(p['summary']), maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12, color: AppColors.ink500)),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Text(_fmt(p['createdAt']), style: AppTheme.body(size: 11, color: AppColors.ink500)),
              if (deadline.isNotEmpty) Text('  ·  Apply by $deadline', style: AppTheme.body(size: 11, color: AppColors.ink500)),
              const Spacer(),
              if (voting)
                GestureDetector(
                  onTap: () => _responses(p),
                  child: Text('${counts['interested'] ?? 0} interested · ${counts['notInterested'] ?? 0} not',
                      style: AppTheme.body(size: 11, color: AppColors.ink500)),
                ),
            ],
          ),
          if (_s(p['attachmentUrl']).isNotEmpty || p['hasAttachment'] == true)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: GestureDetector(
                onTap: () => launchUrl(Uri.parse(ApiService.uploadUrl(_s(p['attachmentUrl']))), mode: LaunchMode.externalApplication),
                child: Row(children: [
                  const Icon(Icons.attach_file_rounded, size: 14),
                  const SizedBox(width: 4),
                  Flexible(child: Text(_s(p['attachmentName']).isEmpty ? 'Attachment' : _s(p['attachmentName']), overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 11.5))),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}

class _ResponsesSheet extends StatelessWidget {
  final Map<String, dynamic> post;
  const _ResponsesSheet({required this.post});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: ApiService.getCampusPostResponses(_s(post['_id'])),
      builder: (ctx, snap) {
        Widget body;
        if (snap.connectionState != ConnectionState.done) {
          body = const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
        } else if (snap.hasError) {
          body = Padding(padding: const EdgeInsets.all(24), child: Text(_err(snap.error!)));
        } else if ((snap.data ?? const []).isEmpty) {
          body = const Padding(padding: EdgeInsets.all(24), child: Text('No responses yet.'));
        } else {
          body = Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final r in snap.data!)
                  ListTile(
                    title: Text(_s(r['name']).isEmpty ? 'Student' : _s(r['name'])),
                    subtitle: Text('Roll ${_s(r['roll'])}  ·  ${_fmt(r['respondedAt'])}'),
                    trailing: AppBadge(_s(r['choice'])),
                  ),
              ],
            ),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Text(_s(post['title']), style: AppTheme.display(size: 15)),
            ),
            body,
          ],
        );
      },
    );
  }
}

class _PostForm extends StatefulWidget {
  final bool isMaster;
  final Map<String, dynamic>? post;
  const _PostForm({required this.isMaster, this.post});

  @override
  State<_PostForm> createState() => _PostFormState();
}

class _PostFormState extends State<_PostForm> {
  late String _type;
  final _title = TextEditingController();
  final _summary = TextEditingController();
  final _body = TextEditingController();
  final _company = TextEditingController();
  final _role = TextEditingController();
  final _ctc = TextEditingController();
  final _location = TextEditingController();
  final _eligibility = TextEditingController();
  final _link = TextEditingController();
  final _person = TextEditingController();
  final _designation = TextEditingController();
  DateTime? _eventDate;
  DateTime? _deadline;
  bool _voting = false;
  bool _pinned = false;
  PlatformFile? _file;
  bool _busy = false;
  String _error = '';

  bool get _editing => widget.post != null;

  @override
  void initState() {
    super.initState();
    final p = widget.post;
    _type = _kTypes.contains(_s(p?['type'])) ? _s(p!['type']) : 'Placement Drive';
    if (p != null) {
      _title.text = _s(p['title']);
      _summary.text = _s(p['summary']);
      _body.text = _s(p['body']);
      _company.text = _s(p['company']);
      _role.text = _s(p['roleTitle']);
      _ctc.text = _s(p['ctc']);
      _location.text = _s(p['location']);
      _eligibility.text = _s(p['eligibility']);
      _link.text = _s(p['link']);
      _person.text = _s(p['personName']);
      _designation.text = _s(p['personDesignation']);
      _eventDate = DateTime.tryParse(_s(p['eventDate']))?.toLocal();
      _deadline = DateTime.tryParse(_s(p['deadline']))?.toLocal();
      _voting = p['allowVoting'] == true;
      _pinned = p['pinned'] == true;
    } else {
      _voting = true; // drives / interviews default to Interested / Not Interested
    }
  }

  @override
  void dispose() {
    for (final c in [_title, _summary, _body, _company, _role, _ctc, _location, _eligibility, _link, _person, _designation]) {
      c.dispose();
    }
    super.dispose();
  }

  String _iso(DateTime? d) => d == null ? '' : '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<DateTime?> _pickDate(DateTime? current) => showDatePicker(
        context: context,
        initialDate: current ?? DateTime.now(),
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
      );

  Future<void> _pickFile() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final f = res.files.single;
    if (f.bytes == null) return setState(() => _error = 'Could not read that file.');
    if (f.size > 8 * 1024 * 1024) return setState(() => _error = 'File is too large (max 8 MB).');
    setState(() {
      _file = f;
      _error = '';
    });
  }

  String _mime(String ext) {
    switch (ext.toLowerCase()) {
      case 'pdf':
        return 'application/pdf';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) return setState(() => _error = 'Add a title.');
    if (_summary.text.trim().isEmpty) return setState(() => _error = 'Add a short brief.');
    setState(() {
      _busy = true;
      _error = '';
    });
    final fields = <String, String>{
      'type': _type,
      'title': _title.text.trim(),
      'summary': _summary.text.trim(),
      'body': _body.text.trim(),
      'company': _company.text.trim(),
      'roleTitle': _role.text.trim(),
      'ctc': _ctc.text.trim(),
      'location': _location.text.trim(),
      'eligibility': _eligibility.text.trim(),
      'link': _link.text.trim(),
      'personName': _person.text.trim(),
      'personDesignation': _designation.text.trim(),
      'eventDate': _iso(_eventDate),
      'deadline': _iso(_deadline),
      'allowVoting': '$_voting',
      'pinned': '$_pinned',
    };
    // Master posts to every college; a director's posts default to their own colleges on the server.
    if (widget.isMaster && !_editing) fields['collegeIds'] = jsonEncode(<String>[]);
    try {
      final f = _file;
      await ApiService.saveCampusPost(
        id: _editing ? _s(widget.post!['_id']) : null,
        fields: fields,
        bytes: f?.bytes,
        filename: f?.name,
        contentType: f == null ? null : _mime(f.extension ?? ''),
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _err(e);
      });
    }
  }

  Widget _tf(String label, TextEditingController c, {int lines = 1, int? max, TextInputType? kb}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          maxLines: lines,
          maxLength: max,
          keyboardType: kb,
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), counterText: ''),
        ),
      );

  Widget _dateTile(String label, DateTime? v, ValueChanged<DateTime?> on) => ListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text(label),
        subtitle: Text(v == null ? 'Not set' : '${v.day} ${_kMonths[v.month - 1]} ${v.year}'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (v != null) IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => setState(() => on(null))),
          const Icon(Icons.calendar_today_rounded, size: 18),
        ]),
        onTap: () async {
          final d = await _pickDate(v);
          if (d != null) setState(() => on(d));
        },
      );

  @override
  Widget build(BuildContext context) {
    final isDrive = _type == 'Placement Drive';
    final isInterview = _type == 'Interview';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_editing ? 'Edit post' : 'New post', style: AppTheme.display(size: 16)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final t in _kTypes)
                  ChoiceChip(label: Text(t), selected: _type == t, onSelected: (_) => setState(() => _type = t)),
              ],
            ),
            const SizedBox(height: 12),
            _tf('Title', _title, max: 150),
            _tf('Short brief', _summary, lines: 2, max: 300),
            _tf('Details (optional)', _body, lines: 4, max: 5000),
            if (isDrive) ...[
              _tf('Company', _company),
              _tf('Role', _role),
              _tf('CTC / package', _ctc),
              _tf('Location', _location),
              _tf('Eligibility', _eligibility),
            ],
            if (isInterview) ...[
              _tf('Alumni name', _person),
              _tf('Designation', _designation),
            ],
            _tf('Link (https://...)', _link, kb: TextInputType.url),
            _dateTile(isDrive ? 'Drive date' : 'Date', _eventDate, (d) => _eventDate = d),
            if (isDrive || isInterview) _dateTile('Apply by', _deadline, (d) => _deadline = d),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Ask students: Interested / Not interested'),
              value: _voting,
              onChanged: (v) => setState(() => _voting = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Pin to the top'),
              value: _pinned,
              onChanged: (v) => setState(() => _pinned = v),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickFile,
              icon: const Icon(Icons.attach_file_rounded),
              label: Text(_file != null
                  ? _file!.name
                  : (_editing && _s(widget.post!['attachmentName']).isNotEmpty ? 'Replace: ${_s(widget.post!['attachmentName'])}' : 'Attach PDF or image (optional)')),
            ),
            if (widget.isMaster && !_editing)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('Visible to every college.', style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
              ),
            if (_error.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: const TextStyle(color: AppColors.signalRed))),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _save,
                child: _busy
                    ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(_editing ? 'Save changes' : 'Post'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
