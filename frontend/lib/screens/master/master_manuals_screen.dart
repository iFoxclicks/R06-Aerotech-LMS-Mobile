import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../services/api_service.dart';
import '../../services/master_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import '../shared/protected_viewers.dart';

/// Master Manuals (web: /master/manuals). Lists every manual and lets master
/// upload (POST /api/manuals), preview and delete (DELETE /api/manuals/:id).
class MasterManualsScreen extends StatefulWidget {
  const MasterManualsScreen({super.key});

  @override
  State<MasterManualsScreen> createState() => _MasterManualsScreenState();
}

class _MasterManualsScreenState extends State<MasterManualsScreen> {
  bool _loading = true;
  bool _uploading = false;
  String? _error;
  List<Map<String, dynamic>> _items = [];
  String _q = '';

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
      final list = await ApiService.getManuals();
      if (!mounted) return;
      setState(() {
        _items = list;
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

  void _snack(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(m), backgroundColor: error ? AppColors.signalRed : null),
    );
  }

  static String _typeFor(String ext) {
    switch (ext) {
      case 'pdf':
        return 'PDF';
      case 'ppt':
      case 'pptx':
        return 'PPT';
      default:
        return 'Document';
    }
  }

  static String _mimeFor(String ext) {
    switch (ext) {
      case 'pdf':
        return 'application/pdf';
      case 'ppt':
        return 'application/vnd.ms-powerpoint';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case 'doc':
        return 'application/msword';
      default:
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    }
  }

  Future<void> _upload() async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'ppt', 'pptx', 'doc', 'docx'],
      withData: true,
    );
    final f = res?.files.single;
    if (f == null) return;
    final bytes = f.bytes;
    if (bytes == null) {
      _snack('Could not read that file.', error: true);
      return;
    }
    final ext = (f.extension ?? '').toLowerCase();

    final name = TextEditingController(text: f.name.replaceAll(RegExp(r'\.[^.]+$'), ''));
    final desc = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Upload manual'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: name,
            decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: desc,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Description (optional)', border: OutlineInputBorder()),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              if (name.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            },
            child: const Text('Upload'),
          ),
        ],
      ),
    );
    final n = name.text.trim();
    final d = desc.text.trim();
    name.dispose();
    desc.dispose();
    if (go != true) return;

    setState(() => _uploading = true);
    try {
      await MasterApi.uploadManual(
        bytes: bytes,
        filename: f.name,
        contentType: _mimeFor(ext),
        name: n,
        type: _typeFor(ext),
        description: d,
      );
      _snack('Manual uploaded.');
      await _load();
    } catch (e) {
      _snack(e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${m['name']}?'),
        content: const Text('Students, teachers and directors will no longer see this manual.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.signalRed)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await MasterApi.deleteManual('${m['_id']}');
      _snack('Manual deleted.');
      _load();
    } catch (e) {
      _snack(e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _items.where((m) {
      if (_q.isEmpty) return true;
      return '${m['name']} ${m['description']} ${m['type']}'.toLowerCase().contains(_q.toLowerCase());
    }).toList();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const PageHeader(
            eyebrow: 'Curriculum',
            title: 'Manuals',
            description: 'Reference manuals available to students, teachers and directors.',
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Expanded(
                child: TextField(
                  onChanged: (v) => setState(() => _q = v),
                  decoration: const InputDecoration(
                    hintText: 'Search manuals',
                    prefixIcon: Icon(Icons.search_rounded),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton.icon(
                onPressed: _uploading ? null : _upload,
                icon: _uploading
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.upload_file_rounded, size: 18),
                label: const Text('Upload'),
              ),
            ]),
          ),
          const SizedBox(height: 8),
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
          else if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(child: Text('No manuals yet.', style: AppTheme.body(size: 13, color: AppColors.ink500))),
            )
          else
            for (final m in rows)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                child: AppCard(
                  child: Row(children: [
                    Icon(
                      '${m['type']}' == 'PDF' ? Icons.picture_as_pdf_outlined : Icons.description_outlined,
                      color: AppColors.gold600,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        onTap: () => openProtectedContent(
                          context,
                          title: '${m['name'] ?? 'Manual'}',
                          isVideo: false,
                          url: ApiService.manualStreamUrl('${m['_id']}'),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${m['name'] ?? 'Manual'}',
                              style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppColors.ink900)),
                          const SizedBox(height: 2),
                          Text(
                            [
                              '${m['type'] ?? ''}',
                              if ('${m['createdAt'] ?? ''}'.isNotEmpty && DateTime.tryParse('${m['createdAt']}') != null)
                                DateFormat('dd MMM yyyy').format(DateTime.parse('${m['createdAt']}').toLocal()),
                              '${m['description'] ?? ''}',
                            ].where((x) => x.isNotEmpty).join(' · '),
                            style: AppTheme.body(size: 11.5, color: AppColors.ink500),
                          ),
                        ]),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, color: AppColors.signalRed),
                      onPressed: () => _delete(m),
                    ),
                  ]),
                ),
              ),
        ],
      ),
    );
  }
}
