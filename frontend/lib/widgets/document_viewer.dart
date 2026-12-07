import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/api_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_theme.dart';
import 'primitives.dart';

bool _isImage(String url) {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();
  return path.endsWith('.jpg') ||
      path.endsWith('.jpeg') ||
      path.endsWith('.png') ||
      path.endsWith('.webp') ||
      path.endsWith('.gif');
}

Future<void> _openExternal(BuildContext context, String url) async {
  final uri = Uri.tryParse(url);
  if (uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    return;
  }
  if (context.mounted) toast(context, 'Could not open document');
}

/// Opens an uploaded document.
/// - Images: full-screen viewer with pinch-to-zoom.
/// - PDFs / other files: opened in the browser or the device's PDF app.
/// [fileUrl] may be a relative path (e.g. /uploads/students/..) or a full URL.
Future<void> openDocument(
  BuildContext context,
  String? fileUrl, {
  String? title,
}) async {
  if (fileUrl == null || fileUrl.trim().isEmpty) {
    toast(context, 'No file attached to this document');
    return;
  }
  final url = ApiService.uploadUrl(fileUrl.trim());

  if (_isImage(url)) {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ImageDocumentPage(url: url, title: title ?? 'Document'),
      ),
    );
  } else {
    await _openExternal(context, url);
  }
}

class _ImageDocumentPage extends StatelessWidget {
  final String url;
  final String title;
  const _ImageDocumentPage({required this.url, required this.title});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(title, style: const TextStyle(fontSize: 15)),
        actions: [
          IconButton(
            tooltip: 'Open in browser',
            icon: const Icon(Icons.open_in_new_rounded),
            onPressed: () => _openExternal(context, url),
          ),
        ],
      ),
      body: SafeArea(
        child: InteractiveViewer(
          minScale: 0.8,
          maxScale: 5,
          child: Center(
            child: Image.network(
              url,
              fit: BoxFit.contain,
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;
                return const Center(
                  child: CircularProgressIndicator(color: Colors.white),
                );
              },
              errorBuilder: (context, error, stack) => Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.broken_image_outlined,
                        color: Colors.white54, size: 42),
                    const SizedBox(height: 10),
                    Text(
                      'Could not load this image.',
                      style: AppTheme.body(size: 13, color: Colors.white70),
                    ),
                    const SizedBox(height: 12),
                    AppButton(
                      label: 'Open in browser',
                      icon: Icons.open_in_new_rounded,
                      small: true,
                      variant: AppBtnVariant.secondary,
                      onPressed: () => _openExternal(context, url),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}