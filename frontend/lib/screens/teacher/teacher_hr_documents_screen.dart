import 'package:flutter/material.dart';
import '../../services/teacher_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../shared/protected_viewers.dart';

/// HR Documents — everything HR has published for teachers
/// (GET /api/hr/documents?audience=teacher&isActive=true), read-only.
class TeacherHrDocumentsScreen extends StatefulWidget {
  const TeacherHrDocumentsScreen({super.key});

  @override
  State<TeacherHrDocumentsScreen> createState() => _TeacherHrDocumentsScreenState();
}

class _TeacherHrDocumentsScreenState extends State<TeacherHrDocumentsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _docs = [];
  String _category = 'all';
  String _query = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _loading = true);
    try {
      final d = await TeacherApi.getHrDocuments();
      if (!mounted) return;
      setState(() {
        _docs = d;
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

  static String _label(String k) {
    final spaced = k.replaceAll(RegExp(r'[_-]+'), ' ').replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}');
    if (spaced.isEmpty) return k;
    return spaced[0].toUpperCase() + spaced.substring(1);
  }

  static IconData _icon(String? t) {
    final x = (t ?? '').toLowerCase();
    if (x.contains('pdf')) return Icons.picture_as_pdf_rounded;
    if (x.contains('ppt') || x.contains('presentation')) return Icons.slideshow_rounded;
    if (x.contains('doc') || x.contains('word')) return Icons.description_rounded;
    return Icons.insert_drive_file_rounded;
  }

  static String _date(dynamic iso) {
    final d = DateTime.tryParse('${iso ?? ''}');
    if (d == null) return '';
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final l = d.toLocal();
    return '${l.day} ${m[l.month - 1]} ${l.year}';
  }

  Map<String, dynamic>? _currentVersion(Map<String, dynamic> doc) {
    final versions = (doc['versions'] as List? ?? []).whereType<Map>().toList();
    for (final v in versions) {
      if (v['versionNumber'] == doc['currentVersion']) return Map<String, dynamic>.from(v);
    }
    return versions.isEmpty ? null : Map<String, dynamic>.from(versions.last);
  }

  Widget _chip(String label, bool active, VoidCallback onTap) => Padding(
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
            child: Text(label,
                style: AppTheme.body(size: 12, weight: FontWeight.w600, color: active ? Colors.white : AppColors.ink600)),
          ),
        ),
      );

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

    final categories = <String>{for (final d in _docs) if ('${d['category'] ?? ''}'.isNotEmpty) '${d['category']}'}.toList()..sort();
    if (_category != 'all' && !categories.contains(_category)) _category = 'all';

    final q = _query.trim().toLowerCase();
    final visible = _docs.where((d) {
      if (_category != 'all' && d['category'] != _category) return false;
      if (q.isNotEmpty && !'${d['title']} ${d['description'] ?? ''} ${d['roleTag'] ?? ''}'.toLowerCase().contains(q)) return false;
      return true;
    }).toList();

    return RefreshIndicator(
      onRefresh: () => _load(silent: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const PageHeader(
            eyebrow: 'Account',
            title: 'HR Documents',
            description: 'Policies, handbooks and forms published by HR for teachers.',
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: 'Search documents…',
                prefixIcon: const Icon(Icons.search_rounded, size: 20),
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
              ),
            ),
          ),
          if (categories.length > 1)
            SizedBox(
              height: 38,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  _chip('All', _category == 'all', () => setState(() => _category = 'all')),
                  for (final c in categories) _chip(_label(c), _category == c, () => setState(() => _category = c)),
                ],
              ),
            ),
          const SizedBox(height: 10),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: EmptyState(
                icon: Icons.folder_open_rounded,
                title: q.isNotEmpty ? 'No documents match your search' : 'No documents yet',
                subtitle: q.isNotEmpty ? 'Try a different search.' : "HR hasn't published anything for teachers yet.",
              ),
            )
          else
            for (final d in visible)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: _card(d),
              ),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> d) {
    final v = _currentVersion(d);
    final desc = '${d['description'] ?? ''}';
    final role = '${d['roleTag'] ?? ''}';
    return AppCard(
      padding: const EdgeInsets.all(14),
      onTap: v == null
          ? null
          : () => openProtectedContent(context, url: TeacherApi.hrDocumentUrl(d['_id'].toString()), title: '${d['title']}'),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: AppColors.gold600.withOpacity(0.12), borderRadius: BorderRadius.circular(kRadiusMd)),
          child: Icon(_icon(v?['fileType']?.toString()), size: 20, color: AppColors.gold600),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${d['title']}', style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900)),
            if (desc.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: AppTheme.body(size: 12, color: AppColors.ink500)),
            ],
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              AppBadge(_label('${d['category'] ?? 'Document'}'), tone: AppColors.gold600),
              if (role.isNotEmpty) Text(role, style: AppTheme.body(size: 11, color: AppColors.ink400)),
              Text('v${d['currentVersion'] ?? 1}', style: AppTheme.body(size: 11, color: AppColors.ink400)),
              if (_date(v?['createdAt'] ?? d['updatedAt']).isNotEmpty)
                Text(_date(v?['createdAt'] ?? d['updatedAt']), style: AppTheme.body(size: 11, color: AppColors.ink400)),
            ]),
          ]),
        ),
        const Icon(Icons.chevron_right_rounded, color: AppColors.ink400),
      ]),
    );
  }
}
