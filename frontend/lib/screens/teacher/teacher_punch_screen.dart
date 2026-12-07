import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:camera/camera.dart';
import '../../services/face_check_service.dart';
import '../../services/location_service.dart';
import 'package:flutter/material.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';

enum _CaptureStep { ready, reviewing, scanning, success }

/// Simple punch-in screen for teacher daily/period punch.
/// Replaces the old TeacherHourlyAttendanceScreen.forPunch constructor.
class TeacherPunchScreen extends StatefulWidget {
  final String title;
  final String subtitle;
  final Future<void> Function(XFile photo) onPhotoConfirmed;
  /// 'Punch In' or 'Punch Out' — used in the app bar and messages.
  final String action;

  const TeacherPunchScreen({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onPhotoConfirmed,
    this.action = 'Punch In',
  });

  @override
  State<TeacherPunchScreen> createState() => _TeacherPunchScreenState();
}

class _TeacherPunchScreenState extends State<TeacherPunchScreen>
    with WidgetsBindingObserver {
  _CaptureStep step = _CaptureStep.ready;
  bool isSubmitting = false;

  CameraController? _cameraController;
  String? _cameraError;
  XFile? _capturedPhoto;
  Uint8List? _capturedBytes;

  // Live GPS status shown under the camera (was hard-coded text).
  bool _locChecking = true;
  String? _locError;
  double? _locAccuracy;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startWithLocation();
  }

  Future<void> _startWithLocation() async {
    final ready = await LocationService.ensureReady(context);
    if (!mounted) return;
    if (!ready) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Location is required to punch attendance.')));
      Navigator.pop(context);
      return;
    }
    _initCamera();
    _checkGps();
  }

  Future<void> _checkGps() async {
    setState(() {
      _locChecking = true;
      _locError = null;
    });
    try {
      final loc = await LocationService.getCurrentLocation();
      if (!mounted) return;
      setState(() {
        _locChecking = false;
        _locAccuracy = (loc['accuracy'] as num?)?.toDouble();
      });
    } on LocationException catch (e) {
      if (!mounted) return;
      setState(() {
        _locChecking = false;
        _locError = e.message;
      });
    }
  }

  Future<void> _initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() => _cameraError = 'No camera found on this device.');
        return;
      }
      final frontCamera = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        frontCamera,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        controller.dispose();
        return;
      }
      setState(() {
        _cameraController = controller;
        _cameraError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _cameraError = 'Could not access camera: $e');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      controller.dispose();
      _cameraController = null;
    } else if (state == AppLifecycleState.resumed) {
      _initCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cameraController?.dispose();
    super.dispose();
  }

  void _capturePhoto() async {
    if (_locError != null || _locChecking) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_locError ?? 'Still getting your location — wait a moment.')));
      return;
    }
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Camera is still starting up — try again in a moment.'),
        ),
      );
      return;
    }
    if (controller.value.isTakingPicture) return;

    XFile? shot;
    try {
      shot = await controller.takePicture();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not capture photo: $e')),
      );
      return;
    }

    // Reject the shot unless it contains one clear face.
    final check = await FaceCheckService.verify(shot.path);
    if (!mounted) return;
    if (!check.ok) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(check.message)));
      _cameraController?.resumePreview();
      return;
    }

    final bytes = await shot.readAsBytes();
    if (!mounted) return;
    setState(() {
      _capturedPhoto = shot;
      _capturedBytes = bytes;
      step = _CaptureStep.reviewing;
    });
  }

  void _retake() {
    setState(() {
      _capturedPhoto = null;
      _capturedBytes = null;
      step = _CaptureStep.ready;
    });
    _cameraController?.resumePreview();
  }

  void _confirmAndSubmit() async {
    final photoFile = _capturedPhoto;
    if (photoFile == null) return;

    setState(() => step = _CaptureStep.scanning);

    Timer(const Duration(milliseconds: 600), () async {
      if (!mounted) return;

      setState(() => isSubmitting = true);

      try {
        await widget.onPhotoConfirmed(photoFile);
        if (!mounted) return;
        setState(() {
          step = _CaptureStep.success;
          isSubmitting = false;
        });
      } catch (e) {
        print('❌ Error in _confirmAndSubmit: $e');
        if (!mounted) return;
        setState(() {
          step = _CaptureStep.reviewing;
          isSubmitting = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to ${widget.action.toLowerCase()}: $e')),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy950,
      appBar: AppBar(
        backgroundColor: AppColors.navy950,
        foregroundColor: Colors.white,
        title: Text(widget.action),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: AppCard(
                color: AppColors.navy900,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.title,
                        style: AppTheme.display(size: 15, color: Colors.white)),
                    const SizedBox(height: 4),
                    Text(widget.subtitle,
                        style: AppTheme.body(size: 11.5, color: AppColors.mist300)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildFaceFrame(),
                    const SizedBox(height: 22),
                    _buildStatusText(),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: _buildActionArea(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFaceFrame() {
    final borderColor = step == _CaptureStep.success
        ? AppColors.signalGreen
        : (step == _CaptureStep.scanning || step == _CaptureStep.reviewing)
            ? AppColors.gold400
            : Colors.white.withOpacity(0.25);
    return Container(
      width: 240,
      height: 300,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: borderColor, width: 2.5),
        color: AppColors.navy900,
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          _buildFrameContent(),
          if (step == _CaptureStep.scanning)
            Positioned(
              child: SizedBox(
                width: 90,
                height: 90,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  valueColor: const AlwaysStoppedAnimation(AppColors.gold400),
                  backgroundColor: Colors.white.withOpacity(0.08),
                ),
              ),
            ),
          if (step == _CaptureStep.ready)
            Positioned(
              bottom: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppTheme.adapt(Colors.black).withOpacity(0.35),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text('Align your face in frame',
                    style: AppTheme.body(size: 10.5, color: Colors.white)),
              ),
            ),
          if (step == _CaptureStep.reviewing)
            Positioned(
              top: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppTheme.adapt(Colors.black).withOpacity(0.45),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text('Review your photo',
                    style: AppTheme.body(size: 10.5, color: Colors.white)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFrameContent() {
    if (step == _CaptureStep.success) {
      return const Icon(Icons.check_circle_rounded,
          size: 92, color: AppColors.signalGreen);
    }
    if (_capturedBytes != null) {
      return SizedBox.expand(
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.rotationY(math.pi),
          child: Image.memory(_capturedBytes!, fit: BoxFit.cover),
        ),
      );
    }
    return _buildCameraPreview();
  }

  Widget _buildCameraPreview() {
    if (_cameraError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            _cameraError!,
            textAlign: TextAlign.center,
            style: AppTheme.body(size: 11, color: AppColors.mist300),
          ),
        ),
      );
    }
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) {
      return const Center(
        child: SizedBox(
          width: 32,
          height: 32,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            valueColor: AlwaysStoppedAnimation(AppColors.gold400),
          ),
        ),
      );
    }
    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: controller.value.previewSize!.height,
          height: controller.value.previewSize!.width,
          child: CameraPreview(controller),
        ),
      ),
    );
  }

  Widget _buildStatusText() {
    switch (step) {
      case _CaptureStep.ready:
        final IconData icon;
        final Color color;
        final String text;
        if (_locChecking) {
          icon = Icons.location_searching_rounded;
          color = AppColors.mist300;
          text = 'Getting your location…';
        } else if (_locError != null) {
          icon = Icons.location_off_rounded;
          color = AppColors.signalAmber;
          text = '$_locError (tap to retry)';
        } else {
          icon = Icons.location_on_rounded;
          color = AppColors.gold300;
          final acc = _locAccuracy;
          text = acc == null
              ? 'Location detected'
              : 'Location detected (±${acc.round()} m)';
        }
        return GestureDetector(
          onTap: _locError != null ? _checkGps : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 14, color: color),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(text,
                      textAlign: TextAlign.center,
                      style: AppTheme.body(size: 11.5, color: AppColors.mist300)),
                ),
              ],
            ),
          ),
        );
      case _CaptureStep.reviewing:
        return Text('Happy with the shot? Confirm or retake.',
            style: AppTheme.body(size: 12, color: AppColors.mist300));
      case _CaptureStep.scanning:
        return Text('Verifying face…',
            style: AppTheme.body(size: 13, color: AppColors.gold300, weight: FontWeight.w600));
      case _CaptureStep.success:
        return Column(
          children: [
            Text('${widget.action} Successful',
                style: AppTheme.display(size: 16, color: AppColors.signalGreen)),
            const SizedBox(height: 4),
            Text('Face verified · Location confirmed',
                style: AppTheme.body(size: 11.5, color: AppColors.mist300)),
          ],
        );
    }
  }

  Widget _buildActionArea(BuildContext context) {
    if (step == _CaptureStep.success) {
      return SizedBox(
        width: double.infinity,
        height: 50,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.gold400,
            foregroundColor: AppColors.navy950,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
          ),
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.check_rounded, size: 18),
          label: Text('Done',
              style: AppTheme.body(size: 13, weight: FontWeight.w700, color: AppTheme.onGold)),
        ),
      );
    }

    if (step == _CaptureStep.reviewing) {
      return Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 54,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: Colors.white.withOpacity(0.3)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
                ),
                onPressed: isSubmitting ? null : _retake,
                icon: const Icon(Icons.refresh_rounded, size: 19),
                label: Text('Retake', style: AppTheme.body(size: 13.5, weight: FontWeight.w700)),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: SizedBox(
              height: 54,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.gold400,
                  foregroundColor: AppColors.navy950,
                  disabledBackgroundColor: AppColors.gold400.withOpacity(0.5),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
                ),
                onPressed: isSubmitting ? null : _confirmAndSubmit,
                icon: isSubmitting
                    ? const SizedBox(
                        width: 19,
                        height: 19,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation(AppColors.navy950),
                        ),
                      )
                    : const Icon(Icons.send_rounded, size: 19),
                label: Text(
                  isSubmitting ? 'Submitting...' : 'Confirm',
                  style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppTheme.onGold),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return SizedBox(
      width: double.infinity,
      height: 54,
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.gold400,
          foregroundColor: AppColors.navy950,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
        ),
        onPressed: _capturePhoto,
        icon: const Icon(Icons.camera_alt_rounded, size: 19),
        label: Text('Capture Photo',
            style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppTheme.onGold)),
      ),
    );
  }
}