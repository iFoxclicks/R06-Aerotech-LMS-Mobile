import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../../services/api_service.dart';
import '../../services/screen_protection.dart';
import '../../state/auth_state.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';

/// Where to save watch progress for a course video (students only).
class VideoProgressInfo {
  final String courseId;
  final String unitId;
  final String materialId;
  final String studentId;

  /// Last saved position. Null => look it up when the player opens.
  final int? resumeSeconds;

  const VideoProgressInfo({
    required this.courseId,
    required this.unitId,
    required this.materialId,
    required this.studentId,
    this.resumeSeconds,
  });
}

/// Opens course content in-app with screenshot / screen-recording protection
/// and a watermark. Pass [isVideo] when the type is known; leave it null to
/// detect it from the server's content type.
Future<void> openProtectedContent(
  BuildContext context, {
  required String url,
  required String title,
  bool? isVideo,
  VideoProgressInfo? progress,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => ProtectedContentScreen(
        url: url,
        title: title,
        isVideo: isVideo,
        progress: progress,
      ),
    ),
  );
}

class ProtectedContentScreen extends StatefulWidget {
  final String url;
  final String title;
  final bool? isVideo;
  final VideoProgressInfo? progress;

  const ProtectedContentScreen({
    super.key,
    required this.url,
    required this.title,
    this.isVideo,
    this.progress,
  });

  @override
  State<ProtectedContentScreen> createState() => _ProtectedContentScreenState();
}

class _ProtectedContentScreenState extends State<ProtectedContentScreen> {
  bool? _isVideo;
  String _roll = '';
  final DateTime _sessionStart = DateTime.now();

  @override
  void initState() {
    super.initState();
    _isVideo = widget.isVideo;
    ScreenProtection.enable();
    ScreenProtection.screenshotCount.addListener(_onScreenshot);
    if (_isVideo == null) _probe();
    final sid = context.read<AuthState>().studentId;
    if (sid != null) {
      ApiService.getStudentById(sid).then((s) {
        if (mounted) setState(() => _roll = s.roll);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    ScreenProtection.screenshotCount.removeListener(_onScreenshot);
    ScreenProtection.disable();
    super.dispose();
  }

  void _onScreenshot() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Screenshots of course content are not permitted.'),
      ),
    );
  }

  Future<void> _probe() async {
    final client = http.Client();
    try {
      final req = http.Request('GET', Uri.parse(widget.url))
        ..headers['Range'] = 'bytes=0-0';
      final res = await client.send(req).timeout(const Duration(seconds: 20));
      final ct = res.headers['content-type'] ?? '';
      if (mounted) setState(() => _isVideo = ct.startsWith('video/'));
    } catch (_) {
      if (mounted) setState(() => _isVideo = false);
    } finally {
      client.close();
    }
  }

  String get _watermark {
    final auth = context.read<AuthState>();
    final name = (auth.user?['name'] ?? '').toString().trim();
    final stamp = DateFormat('dd MMM yyyy, hh:mm a').format(_sessionStart);
    final parts = <String>[
      if (name.isNotEmpty) name,
      if (_roll.isNotEmpty) 'Roll $_roll',
      stamp,
    ];
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final landscape = MediaQuery.of(context).orientation == Orientation.landscape;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: (landscape && _isVideo == true)
          ? null
          : AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              title: Text(widget.title, style: const TextStyle(fontSize: 15)),
            ),
      body: ValueListenableBuilder<bool>(
        valueListenable: ScreenProtection.recording,
        builder: (context, recording, _) {
          if (recording) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Screen recording is not allowed for course content.\n'
                  'Stop recording to continue.',
                  textAlign: TextAlign.center,
                  style: AppTheme.body(size: 14, color: Colors.white70),
                ),
              ),
            );
          }
          if (_isVideo == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return Stack(
            children: [
              Positioned.fill(
                child: _isVideo == true
                    ? _VideoBody(
                        url: widget.url,
                        progress: widget.progress,
                      )
                    : _PdfBody(url: widget.url),
              ),
              Positioned.fill(child: _Watermark(text: _watermark)),
            ],
          );
        },
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────
// Diagonal, non-interactive watermark (name · roll · open time)
// ──────────────────────────────────────────────────────────────
class _Watermark extends StatelessWidget {
  final String text;
  const _Watermark({required this.text});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ClipRect(
        child: OverflowBox(
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: Transform.rotate(
            angle: -0.5,
            child: Opacity(
              opacity: 0.16,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(
                  16,
                  (r) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 26),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(
                        4,
                        (c) => SizedBox(
                          width: 300,
                          child: Text(
                            text,
                            maxLines: 1,
                            overflow: TextOverflow.clip,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ──────────────────────────────────────────────────────────────
// PDF: downloaded into memory and rendered page-by-page in the app,
// so it is never handed to an external viewer.
// ──────────────────────────────────────────────────────────────
class _PdfBody extends StatefulWidget {
  final String url;
  const _PdfBody({required this.url});

  @override
  State<_PdfBody> createState() => _PdfBodyState();
}

class _PdfBodyState extends State<_PdfBody> {
  final List<Uint8List> _pages = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await http.get(Uri.parse(widget.url)).timeout(const Duration(minutes: 2));
      if (res.statusCode != 200) {
        String msg = 'Could not load this file (${res.statusCode}).';
        try {
          final j = jsonDecode(res.body);
          if (j is Map && j['message'] != null) msg = j['message'].toString();
        } catch (_) {}
        throw msg;
      }
      final bytes = res.bodyBytes;
      final isPdf = bytes.length > 4 &&
          bytes[0] == 0x25 && bytes[1] == 0x50 && bytes[2] == 0x44 && bytes[3] == 0x46; // %PDF
      if (!isPdf) {
        throw 'This file type cannot be shown in the app yet.';
      }
      await for (final page in Printing.raster(bytes, dpi: 110)) {
        final png = await page.toPng();
        if (!mounted) return;
        setState(() => _pages.add(png));
      }
      if (mounted) setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_pages.isEmpty) _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!,
              textAlign: TextAlign.center,
              style: AppTheme.body(size: 13, color: Colors.white70)),
        ),
      );
    }
    if (_pages.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _pages.length + (_loading ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= _pages.length) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: InteractiveViewer(
            minScale: 1,
            maxScale: 4,
            child: Image.memory(_pages[i], fit: BoxFit.fitWidth, gaplessPlayback: true),
          ),
        );
      },
    );
  }
}

// ──────────────────────────────────────────────────────────────
// Video: in-app player with resume, 10 s progress saving, idle prompt
// (same rules as the web MaterialViewer).
// ──────────────────────────────────────────────────────────────
class _VideoBody extends StatefulWidget {
  final String url;
  final VideoProgressInfo? progress;
  const _VideoBody({required this.url, this.progress});

  @override
  State<_VideoBody> createState() => _VideoBodyState();
}

class _VideoBodyState extends State<_VideoBody> with WidgetsBindingObserver {
  static const _saveEvery = Duration(seconds: 10);
  static const _inactivityLimit = Duration(minutes: 10);
  static const _promptTimeout = Duration(minutes: 3);

  VideoPlayerController? _c;
  String? _error;
  bool _showControls = true;
  bool _landscape = false;
  bool _promptOpen = false;
  Timer? _saveTimer;
  Timer? _idleTimer;
  Timer? _promptTimer;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _init();
    _saveTimer = Timer.periodic(_saveEvery, (_) => _save(onlyIfPlaying: true));
    _bumpIdle();
  }

  Future<void> _init() async {
    try {
      final c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      _c = c;
      await c.initialize();
      if (!mounted) return;

      int resume = widget.progress?.resumeSeconds ?? 0;
      final info = widget.progress;
      if (info != null && widget.progress!.resumeSeconds == null) {
        try {
          final map = await ApiService.getStudentWatchProgress(info.studentId, [info.materialId]);
          final p = map[info.materialId];
          if (p is Map) resume = (p['lastPositionSeconds'] as num?)?.toInt() ?? 0;
        } catch (_) {}
      }
      final dur = c.value.duration.inSeconds;
      if (resume > 0 && (dur == 0 || resume < dur - 5)) {
        await c.seekTo(Duration(seconds: resume));
      }
      await c.play();
      if (mounted) setState(() {});
      _scheduleHide();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not play this video.');
    }
  }

  void _save({bool onlyIfPlaying = false}) {
    final c = _c;
    final info = widget.progress;
    if (c == null || info == null || !c.value.isInitialized) return;
    if (onlyIfPlaying && !c.value.isPlaying) return;
    ApiService.saveWatchProgress(
      courseId: info.courseId,
      unitId: info.unitId,
      materialId: info.materialId,
      studentId: info.studentId,
      positionSeconds: c.value.position.inSeconds,
      durationSeconds: c.value.duration.inSeconds,
    ).catchError((_) {});
  }

  void _bumpIdle() {
    if (_promptOpen) return;
    _idleTimer?.cancel();
    _idleTimer = Timer(_inactivityLimit, _showIdlePrompt);
  }

  Future<void> _showIdlePrompt() async {
    if (!mounted) return;
    final c = _c;
    final wasPlaying = c?.value.isPlaying ?? false;
    c?.pause();
    _save();
    _promptOpen = true;
    _promptTimer = Timer(_promptTimeout, () async {
      if (!mounted || !_promptOpen) return;
      _promptOpen = false;
      Navigator.of(context).pop(); // close the dialog
      final info = widget.progress;
      if (info != null) {
        try {
          await ApiService.logMaterialIdleTimeout(
            courseId: info.courseId,
            unitId: info.unitId,
            materialId: info.materialId,
          );
        } catch (_) {}
      }
      if (mounted) Navigator.of(context).pop(); // leave the player
    });
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Still watching?'),
        content: const Text('The video was paused because you seem to be away.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Continue watching'),
          ),
        ],
      ),
    );
    // Dialog closed by the user (not by the timeout path above).
    if (_promptOpen) {
      _promptOpen = false;
      _promptTimer?.cancel();
      if (wasPlaying) c?.play();
      _bumpIdle();
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && (_c?.value.isPlaying ?? false)) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _scheduleHide();
  }

  Future<void> _toggleOrientation() async {
    _landscape = !_landscape;
    if (_landscape) {
      await SystemChrome.setPreferredOrientations(
          [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersive);
    } else {
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _c?.pause();
      _save();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _save(); // last position
    _saveTimer?.cancel();
    _idleTimer?.cancel();
    _promptTimer?.cancel();
    _hideTimer?.cancel();
    _c?.dispose();
    if (_landscape) {
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return Center(
        child: Text(_error!, style: AppTheme.body(size: 13, color: Colors.white70)),
      );
    }
    final c = _c;
    if (c == null || !c.value.isInitialized) {
      return const Center(child: CircularProgressIndicator());
    }
    return Listener(
      onPointerDown: (_) => _bumpIdle(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleControls,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AspectRatio(aspectRatio: c.value.aspectRatio, child: VideoPlayer(c)),
            if (_showControls)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: Colors.black54,
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
                  child: ValueListenableBuilder<VideoPlayerValue>(
                    valueListenable: c,
                    builder: (context, v, _) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        VideoProgressIndicator(
                          c,
                          allowScrubbing: true,
                          colors: const VideoProgressColors(
                            playedColor: AppColors.gold600,
                            bufferedColor: Colors.white24,
                            backgroundColor: Colors.white12,
                          ),
                        ),
                        Row(
                          children: [
                            IconButton(
                              color: Colors.white,
                              icon: const Icon(Icons.replay_10_rounded),
                              onPressed: () {
                                c.seekTo(v.position - const Duration(seconds: 10));
                                _scheduleHide();
                              },
                            ),
                            IconButton(
                              color: Colors.white,
                              iconSize: 34,
                              icon: Icon(v.isPlaying
                                  ? Icons.pause_circle_filled_rounded
                                  : Icons.play_circle_fill_rounded),
                              onPressed: () {
                                if (v.isPlaying) {
                                  c.pause();
                                  _save();
                                } else {
                                  c.play();
                                  _scheduleHide();
                                }
                              },
                            ),
                            IconButton(
                              color: Colors.white,
                              icon: const Icon(Icons.forward_10_rounded),
                              onPressed: () {
                                c.seekTo(v.position + const Duration(seconds: 10));
                                _scheduleHide();
                              },
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${_fmt(v.position)} / ${_fmt(v.duration)}',
                              style: const TextStyle(color: Colors.white, fontSize: 12),
                            ),
                            const Spacer(),
                            IconButton(
                              color: Colors.white,
                              icon: Icon(_landscape
                                  ? Icons.fullscreen_exit_rounded
                                  : Icons.fullscreen_rounded),
                              onPressed: _toggleOrientation,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (_showControls && _landscape)
              Positioned(
                top: 8,
                left: 8,
                child: IconButton(
                  color: Colors.white,
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
