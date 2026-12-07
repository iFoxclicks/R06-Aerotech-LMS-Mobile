import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../../widgets/student/flutter__async_screen.dart';

/// Newsletter, interviews, placement drives and announcements.
/// Backed by GET /api/campus-posts (same data as the web NewsletterHub);
/// students can answer Interested / Not Interested via POST /:id/vote.
class StudentNewsletter extends StatelessWidget {
  const StudentNewsletter({super.key});

  @override
  Widget build(BuildContext context) {
    return AsyncScreen<List<Map<String, dynamic>>>(
      loader: () => ApiService.getCampusPosts(),
      errorMessage: 'Could not load the newsletter right now. Pull down to retry.',
      builder: (ctx, posts, reload) => _NewsletterList(posts: posts, reload: reload),
    );
  }
}

const _types = ['All', 'Newsletter', 'Interview', 'Placement Drive', 'Announcement'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _fmt(dynamic v) {
  final d = DateTime.tryParse('${v ?? ''}')?.toLocal();
  if (d == null) return '';
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

String _s(dynamic v) => (v ?? '').toString().trim();

String _errText(Object e) {
  try {
    final m = (e as dynamic).message;
    if (m is String && m.isNotEmpty) return m;
  } catch (_) {}
  return 'Something went wrong. Please try again.';
}

class _NewsletterList extends StatefulWidget {
  final List<Map<String, dynamic>> posts;
  final VoidCallback reload;
  const _NewsletterList({required this.posts, required this.reload});

  @override
  State<_NewsletterList> createState() => _NewsletterListState();
}

class _NewsletterListState extends State<_NewsletterList> {
  String _type = 'All';

  @override
  Widget build(BuildContext context) {
    final shown = _type == 'All'
        ? widget.posts
        : widget.posts.where((p) => _s(p['type']) == _type).toList();

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const PageHeader(
          eyebrow: 'Updates',
          title: 'Newsletter & Interviews',
          description: 'Institution announcements, alumni interviews and placement drives.',
        ),
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _types.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => ChoiceChip(
              label: Text(_types[i]),
              selected: _type == _types[i],
              onSelected: (_) => setState(() => _type = _types[i]),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (shown.isEmpty)
          const EmptyState(
            icon: Icons.article_outlined,
            title: 'Nothing posted yet',
            subtitle: 'New announcements from your college will show up here.',
          )
        else
          ...shown.map((p) => Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: _PostCard(post: p, onTap: () => _openDetail(p)),
              )),
      ],
    );
  }

  void _openDetail(Map<String, dynamic> post) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PostDetail(post: post, onVoted: widget.reload),
    );
  }
}

class _PostCard extends StatelessWidget {
  final Map<String, dynamic> post;
  final VoidCallback onTap;
  const _PostCard({required this.post, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final summary = _s(post['summary']).isNotEmpty
        ? _s(post['summary'])
        : [_s(post['company']), _s(post['roleTitle'])].where((e) => e.isNotEmpty).join(' · ');
    final deadline = _fmt(post['deadline']);
    final myChoice = _s(post['myChoice']);
    final closed = post['closed'] == true;

    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppBadge(_s(post['type']).isEmpty ? 'Post' : _s(post['type'])),
              if (post['pinned'] == true) ...[
                const SizedBox(width: 6),
                const Icon(Icons.push_pin_rounded, size: 14, color: AppColors.signalAmber),
              ],
              const Spacer(),
              if (deadline.isNotEmpty)
                Text('Apply by $deadline', style: AppTheme.body(size: 11, color: AppColors.ink500)),
            ],
          ),
          const SizedBox(height: 8),
          Text(_s(post['title']), style: AppTheme.display(size: 14.5)),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.body(size: 12, color: AppColors.ink500)),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Text(_fmt(post['createdAt']), style: AppTheme.body(size: 11, color: AppColors.ink500)),
              const Spacer(),
              if (myChoice.isNotEmpty)
                AppBadge(myChoice)
              else if (post['allowVoting'] == true && closed)
                const AppBadge('Closed'),
            ],
          ),
        ],
      ),
    );
  }
}

class _PostDetail extends StatefulWidget {
  final Map<String, dynamic> post;
  final VoidCallback onVoted;
  const _PostDetail({required this.post, required this.onVoted});

  @override
  State<_PostDetail> createState() => _PostDetailState();
}

class _PostDetailState extends State<_PostDetail> {
  bool _busy = false;

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the link')));
    }
  }

  Future<void> _vote(String choice) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      await ApiService.voteCampusPost(_s(widget.post['_id']), choice);
      nav.pop();
      widget.onVoted();
      messenger.showSnackBar(SnackBar(content: Text('Marked "$choice"')));
    } catch (e) {
      if (mounted) setState(() => _busy = false);
      messenger.showSnackBar(SnackBar(content: Text(_errText(e))));
    }
  }

  Widget _fact(String label, String value) {
    if (value.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 110, child: Text(label, style: AppTheme.body(size: 12, color: AppColors.ink500))),
          Expanded(child: Text(value, style: AppTheme.body(size: 12.5, color: AppColors.ink900))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.post;
    final isDrive = _s(p['type']) == 'Placement Drive';
    final person = [_s(p['personName']), _s(p['personDesignation'])].where((e) => e.isNotEmpty).join(', ');
    final link = _s(p['link']);
    final attachment = _s(p['attachmentUrl']);
    final canVote = p['allowVoting'] == true && p['closed'] != true;
    final myChoice = _s(p['myChoice']);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppBadge(_s(p['type']).isEmpty ? 'Post' : _s(p['type'])),
            const SizedBox(height: 10),
            Text(_s(p['title']), style: AppTheme.display(size: 17)),
            const SizedBox(height: 12),
            _fact('Company', _s(p['company'])),
            _fact('Role', _s(p['roleTitle'])),
            _fact('CTC', _s(p['ctc'])),
            _fact('Location', _s(p['location'])),
            _fact('Eligibility', _s(p['eligibility'])),
            _fact(isDrive ? 'Drive date' : 'Date', _fmt(p['eventDate'])),
            _fact('Respond / apply by', _fmt(p['deadline'])),
            _fact('Speaker', person),
            if (_s(p['body']).isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(_s(p['body']), style: AppTheme.body(size: 13, color: AppColors.ink900)),
            ],
            if (link.isNotEmpty) ...[
              const SizedBox(height: 14),
              AppButton(
                label: isDrive ? 'Apply / more info' : (_s(p['type']) == 'Interview' ? 'Open interview' : 'Open link'),
                icon: Icons.open_in_new_rounded,
                fullWidth: true,
                onPressed: () => _open(link),
              ),
            ],
            if (attachment.isNotEmpty) ...[
              const SizedBox(height: 8),
              AppButton(
                label: _s(p['attachmentName']).isEmpty ? 'Download attachment' : _s(p['attachmentName']),
                icon: Icons.attach_file_rounded,
                variant: AppBtnVariant.secondary,
                fullWidth: true,
                onPressed: () => _open(ApiService.uploadUrl(attachment)),
              ),
            ],
            if (p['allowVoting'] == true) ...[
              const SizedBox(height: 18),
              Text(
                canVote ? 'Are you interested?' : 'Responses are closed for this post',
                style: AppTheme.body(size: 12.5, weight: FontWeight.w600, color: AppColors.ink900),
              ),
              if (myChoice.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('Your response: $myChoice', style: AppTheme.body(size: 12, color: AppColors.ink500)),
              ],
              if (canVote) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: AppButton(
                        label: 'Interested',
                        icon: Icons.thumb_up_alt_outlined,
                        onPressed: _busy ? null : () => _vote('Interested'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: AppButton(
                        label: 'Not Interested',
                        icon: Icons.thumb_down_alt_outlined,
                        variant: AppBtnVariant.secondary,
                        onPressed: _busy ? null : () => _vote('Not Interested'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
