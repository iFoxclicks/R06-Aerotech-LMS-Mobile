import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/api_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

/// Document bank for students, teachers, directors and masters.
/// Real data from GET /api/master-dashboard/document-bank/:kind (same as web).
/// Upload / edit / delete stay on the web console.
class MasterDocuments extends StatefulWidget {
  const MasterDocuments({super.key});

  @override
  State<MasterDocuments> createState() => _MasterDocumentsState();
}

class _MasterDocumentsState extends State<MasterDocuments> {
  static const _kinds = [
    ['student', 'Students'],
    ['teacher', 'Teachers'],
    ['director', 'Directors'],
    ['master', 'Masters'],
  ];

  final _search = TextEditingController();
  String _kind = 'student';
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _people = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await ApiService.getDocumentBank(_kind);
      final list = data['people'] is List ? data['people'] as List : [];
      if (!mounted) return;
      setState(() {
        _people = list.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load the document bank right now.';
        _loading = false;
      });
    }
  }

  String _s(dynamic v) => (v ?? '').toString().trim();

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim().toLowerCase();
    final shown = q.isEmpty
        ? _people
        : _people
            .where((p) => '${_s(p['name'])} ${_s(p['idLabel'])} ${_s(p['college'])}'.toLowerCase().contains(q))
            .toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const PageHeader(
            eyebrow: 'Records',
            title: 'Document Management',
            description: 'Centralized document repository across the institution.',
          ),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _kinds.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) => ChoiceChip(
                label: Text(_kinds[i][1]),
                selected: _kind == _kinds[i][0],
                onSelected: (_) {
                  setState(() {
                    _kind = _kinds[i][0];
                    _search.clear();
                  });
                  _load();
                },
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search by name, ID or college'),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (_loading)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(children: [
                Text(_error!, style: AppTheme.body(size: 13, color: AppColors.ink500)),
                const SizedBox(height: 12),
                AppButton(label: 'Retry', icon: Icons.refresh_rounded, onPressed: _load),
              ]),
            )
          else if (shown.isEmpty)
            const EmptyState(icon: Icons.folder_open_rounded, title: 'No records', subtitle: 'Nobody matches this filter.')
          else
            ...shown.map((p) => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: _PersonCard(person: p, onTap: () => _openPerson(p)),
                )),
        ],
      ),
    );
  }

  void _openPerson(Map<String, dynamic> p) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PersonDocs(kind: _kind, person: p),
    );
  }
}

class _PersonCard extends StatelessWidget {
  final Map<String, dynamic> person;
  final VoidCallback onTap;
  const _PersonCard({required this.person, required this.onTap});

  String _s(dynamic v) => (v ?? '').toString().trim();

  @override
  Widget build(BuildContext context) {
    final missing = person['missing'] is List ? (person['missing'] as List).length : 0;
    final completion = (person['completion'] as num?)?.toInt();
    final sub = [_s(person['idLabel']), _s(person['college']), _s(person['subtitle'])]
        .where((e) => e.isNotEmpty)
        .join(' · ');
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_s(person['name']), style: AppTheme.display(size: 14)),
                if (sub.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 11.5, color: AppColors.ink500)),
                ],
                if (missing > 0) ...[
                  const SizedBox(height: 6),
                  Text('$missing document${missing == 1 ? '' : 's'} missing',
                      style: AppTheme.body(size: 11.5, color: AppColors.signalAmber)),
                ],
              ],
            ),
          ),
          if (completion != null) AppBadge('$completion%'),
        ],
      ),
    );
  }
}

class _PersonDocs extends StatefulWidget {
  final String kind;
  final Map<String, dynamic> person;
  const _PersonDocs({required this.kind, required this.person});

  @override
  State<_PersonDocs> createState() => _PersonDocsState();
}

class _PersonDocsState extends State<_PersonDocs> {
  late final Future<Map<String, dynamic>> _future =
      ApiService.getDocumentBankPerson(widget.kind, '${widget.person['id']}');

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(ApiService.uploadUrl(url));
    if (uri == null) return;
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the file')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = (widget.person['name'] ?? '').toString();
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
        child: FutureBuilder<Map<String, dynamic>>(
          future: _future,
          builder: (ctx, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
            }
            if (snap.hasError) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Could not load documents for $name.', style: AppTheme.body(size: 13, color: AppColors.ink500)),
              );
            }
            final docs = (snap.data?['documents'] is List)
                ? (snap.data!['documents'] as List).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
                : <Map<String, dynamic>>[];
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              shrinkWrap: true,
              children: [
                Text(name, style: AppTheme.display(size: 17)),
                const SizedBox(height: 12),
                if (docs.isEmpty)
                  Text('No documents uploaded yet.', style: AppTheme.body(size: 13, color: AppColors.ink500))
                else
                  ...docs.map((d) {
                    final label = '${d['name'] ?? 'Document'}${(d['side'] ?? '').toString().isNotEmpty ? ' (${d['side']})' : ''}';
                    final url = (d['fileUrl'] ?? '').toString();
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppCard(
                        padding: const EdgeInsets.all(12),
                        onTap: url.isEmpty ? null : () => _open(url),
                        child: Row(
                          children: [
                            const Icon(Icons.description_outlined, size: 20, color: AppColors.ink500),
                            const SizedBox(width: 10),
                            Expanded(child: Text(label, style: AppTheme.body(size: 12.5, color: AppColors.ink900))),
                            if (d['verified'] == true) const AppBadge('Verified'),
                            const SizedBox(width: 6),
                            const Icon(Icons.open_in_new_rounded, size: 16, color: AppColors.ink500),
                          ],
                        ),
                      ),
                    );
                  }),
              ],
            );
          },
        ),
      ),
    );
  }
}
