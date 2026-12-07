import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/time_utils.dart';
import '../../data/dummy_data.dart';
import '../../state/auth_state.dart';
import '../../services/api_service.dart';
import '../../services/api_client.dart';
import '../../services/teacher_timetable_service.dart';
import '../../services/teacher_api.dart';
import '../../services/location_service.dart';
import '../../services/face_check_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import 'teacher_class_attendance.dart';

enum _CaptureStep { ready, reviewing, scanning, success }

class TeacherHourlyAttendanceScreen extends StatefulWidget {
  final TimetableSlot slot;
  final String teacherId;
  final String date;

  const TeacherHourlyAttendanceScreen({
    super.key,
    required this.slot,
    required this.teacherId,
    required this.date,
  });

  @override
  State<TeacherHourlyAttendanceScreen> createState() =>
      _TeacherHourlyAttendanceScreenState();
}

class _TeacherHourlyAttendanceScreenState
    extends State<TeacherHourlyAttendanceScreen> with WidgetsBindingObserver {
  _CaptureStep step = _CaptureStep.ready;
  bool isSubmitting = false;

  // Embedded live camera preview — replaces the old image_picker flow that
  // handed off to the OS camera app. We own the CameraController's
  // lifecycle here: init on start, tear down on background/dispose, and
  // re-init on resume (Android suspends the camera while backgrounded).
  CameraController? _cameraController;
  String? _cameraError;

  // The captured shot, held here so the teacher can review it before it's
  // ever sent to the server — retaking just clears these and goes back to
  // the live preview; nothing is submitted until they confirm.
  XFile? _capturedPhoto;
  TimetableSlot? _resolvedSlot; // real slot when opened from the nav menu
  // True when the teacher has no class today: only the day (shift) punch is
  // recorded, there is no period/student list to continue to.
  bool _dayOnly = false;
  bool _punchedOut = false; // college punch-out already done today -> no more punches
  // Set when this period can't be punched right now (already punched, or
  // another punched period is still running). The camera is not opened.
  String? _blockTitle;
  String? _blockMsg;
  bool _alreadyCheckedIn = false; // no class, and the day punch already existed
  Uint8List? _capturedBytes;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _precheck();
  }

  /// If the teacher already punched out of college today, don't open the
  /// camera at all — nothing more can be punched today.
  Future<void> _precheck() async {
    try {
      final auth = context.read<AuthState>();
      final teacherId = widget.teacherId.isNotEmpty
          ? widget.teacherId
          : auth.teacherId ?? auth.user?['teacherId']?.toString() ?? '';
      if (teacherId.isNotEmpty) {
        final today = await TeacherApi.getToday(teacherId);
        if ((today['dayPunchOut'] as Map?)?['time'] != null) {
          if (!mounted) return;
          setState(() => _punchedOut = true);
          return;
        }
        if (widget.slot.periodId.isNotEmpty) {
          final block = _blockReason(today, widget.slot.periodId);
          if (block != null) {
            if (!mounted) return;
            setState(() {
              _blockTitle = block.$1;
              _blockMsg = block.$2;
            });
            return;
          }
        } else {
          // Opened from the dashboard / menu without a period: work out what
          // this punch would be for, and stop before the camera if it's a repeat.
          final resolved = await _resolveTodaySlot(teacherId);
          (String, String)? block;
          if (resolved == null) {
            if (_runningFreePeriod(today) != null) {
              // A free period is open right now: let the teacher punch it.
            } else if ((today['dayPunchIn'] as Map?)?['time'] != null) {
              final at = _clockOf((today['dayPunchIn'] as Map)['time']);
              block = (
                'Already checked in',
                'You have no class to punch in for right now, and your college attendance${at.isEmpty ? '' : ' ($at)'} is already recorded for today.'
              );
            }
          } else {
            block = _blockReason(today, resolved.periodId);
          }
          final found = block;
          if (found != null) {
            if (!mounted) return;
            setState(() {
              _blockTitle = found.$1;
              _blockMsg = found.$2;
            });
            return;
          }
        }
      }
    } catch (_) {
      // Couldn't check (offline etc.) -> carry on; the server still enforces it.
    }
    if (!mounted) return;
    final ready = await LocationService.ensureReady(context);
    if (!mounted) return;
    if (!ready) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Location is required to punch attendance.')));
      Navigator.pop(context);
      return;
    }
    _initCamera();
  }

  /// A college period (no class for this teacher) that is open for punching
  /// right now: from 10 min before it starts until it ends.
  Map? _runningFreePeriod(Map<String, dynamic> today) {
    final n = DateTime.now();
    final nowMin = n.hour * 60 + n.minute;
    for (final f in (today['freePeriods'] as List? ?? []).whereType<Map>()) {
      final s = minsOf(f['startTime']?.toString());
      final e = minsOf(f['endTime']?.toString());
      if (s == null || e == null) continue;
      if (nowMin >= s - 10 && nowMin < e) return f;
    }
    return null;
  }

  String _clockOf(dynamic iso) {
    final d = DateTime.tryParse('$iso')?.toLocal();
    if (d == null) return '';
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
  }

  /// Why this period can't be punched now (null = go ahead). Times come from
  /// the same college period timings the server uses.
  (String, String)? _blockReason(Map<String, dynamic> today, String slotId) {
    final periods = (today['periods'] as List? ?? []).whereType<Map>().toList();
    Map? match;
    for (final p in periods) {
      if ('${p['_id']}' == slotId || '${p['timetableSlotId']}' == slotId) {
        match = p;
        break;
      }
    }
    if (match == null) return null;
    final inTime = (match['punchIn'] as Map?)?['time'];
    if (inTime != null) {
      final at = _clockOf(inTime);
      return (
        'Already punched in',
        'You have already marked your attendance for ${match['period'] ?? 'this period'}${at.isEmpty ? '' : ' at $at'}. It can\'t be recorded again.'
      );
    }
    final n = DateTime.now();
    final nowMin = n.hour * 60 + n.minute;
    for (final o in periods) {
      if ('${o['_id']}' == '${match['_id']}') continue;
      if ((o['punchIn'] as Map?)?['time'] == null) continue;
      final end = minsOf(o['endTime']?.toString());
      if (end != null && nowMin < end) {
        return (
          'Another period is running',
          'You are punched in for ${o['period'] ?? 'another period'} until ${to12h(o['endTime']?.toString())}. You can punch in for this period after that.'
        );
      }
    }
    return null;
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

  String _getUserId(AuthState auth) {
    final user = auth.user;
    if (user == null) return '';
    return user['_id']?.toString() ??
        user['id']?.toString() ??
        user['userId']?.toString() ??
        '';
  }

  /// Step 1: capture from the live preview and hold it for review — does
  /// NOT submit anything yet.
  void _capturePhoto() async {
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

  /// Discards the reviewed shot and goes back to the live preview.
  void _retake() {
    setState(() {
      _capturedPhoto = null;
      _capturedBytes = null;
      step = _CaptureStep.ready;
    });
    // Some platforms freeze the preview surface right after takePicture();
    // explicitly resume it so the live feed reappears.
    _cameraController?.resumePreview();
  }

  DateTime _parseClock(String t) {
    final now = DateTime.now();
    final parts = t.trim().split(' ');
    if (parts.length != 2) return now;
    final hm = parts[0].split(':');
    if (hm.length != 2) return now;
    var h = int.tryParse(hm[0]) ?? 0;
    final m = int.tryParse(hm[1]) ?? 0;
    final ap = parts[1].toUpperCase();
    if (ap == 'PM' && h != 12) h += 12;
    if (ap == 'AM' && h == 12) h = 0;
    return DateTime(now.year, now.month, now.day, h, m);
  }

  /// Picks the period to mark when the screen was opened without one:
  /// the live period, else the next upcoming unmarked one, else the last
  /// unmarked one. Free periods (no class) are skipped.
  Future<TimetableSlot?> _resolveTodaySlot(String teacherId) async {
    final all = await TeacherTimetableService.getTodaySlots(teacherId);
    final slots = all.where((s) => s.periodId.isNotEmpty).toList();
    if (slots.isEmpty) return null;

    final now = DateTime.now();
    TimetableSlot? next;
    TimetableSlot? lastUnmarked;
    for (final s in slots) {
      final parts = s.hour.trim().split(RegExp(r'\s*[–—\-]\s*'));
      if (parts.length != 2) continue;
      final start = _parseClock(parts[0]);
      final end = _parseClock(parts[1]);
      final marked = s.status == 'Present' || s.status == 'Marked';
      if (marked) continue;
      lastUnmarked = s;
      if (!now.isBefore(start) && now.isBefore(end)) return s; // live now
      if (now.isBefore(start) && next == null) next = s;
    }
    return next ?? lastUnmarked ?? slots.last;
  }

  /// Step 2: teacher approved the shot in review — now actually submit it.
  void _confirmAndSubmit() {
    final photoFile = _capturedPhoto;
    if (photoFile == null) return;

    setState(() => step = _CaptureStep.scanning);

    Timer(const Duration(milliseconds: 600), () async {
      if (!mounted) return;

      final auth = context.read<AuthState>();
      final teacherId = widget.teacherId.isNotEmpty
          ? widget.teacherId
          : auth.teacherId ??
              auth.user?['teacherId']?.toString() ??
              auth.user?['id']?.toString() ??
              '';
      final userId = _getUserId(auth);
      final todayDate = widget.date;

      print('Debug teacherId: $teacherId, userId: $userId');

      if (teacherId.isEmpty || userId.isEmpty) {
        if (!mounted) return;
        setState(() => step = _CaptureStep.reviewing);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Missing teacher or user ID. Please re-login.'),
          ),
        );
        return;
      }

      setState(() => isSubmitting = true);

      // ✅ Declare these OUTSIDE the try block so they're accessible in catch
      // The nav-menu entry opens this screen with a placeholder slot
      // (periodId == ''), so resolve today's current/next period here.
      String timetableSlotId = widget.slot.periodId;
      String periodIdToUse = timetableSlotId; // will be updated if we find a match

      try {
        if (timetableSlotId.isEmpty) {
          final resolved = await _resolveTodaySlot(teacherId);
          if (resolved == null) {
            // No class today -> still let the teacher mark their own
            // attendance (day punch, then the free period if one is open).
            final location = await LocationService.getCurrentLocation();
            final today = await TeacherApi.getToday(teacherId);
            final dayPunched = (today['dayPunchIn'] as Map?)?['time'] != null;
            final free = _runningFreePeriod(today);
            _alreadyCheckedIn = dayPunched && free == null;
            try {
              if (!dayPunched) {
                await TeacherApi.punchDay(
                    teacherId: teacherId, location: location, photo: photoFile);
              }
              if (free != null) {
                await TeacherApi.punchPeriod(
                  teacherId: teacherId,
                  periodId: 'free',
                  shiftId: '${free['shiftId']}',
                  periodDefId: '${free['periodDefId']}',
                  location: location,
                  photo: photoFile,
                );
              }
            } on ApiException catch (e) {
              // 409 = already punched -> not an error.
              if (e.status != 409) rethrow;
            }
            if (!mounted) return;
            setState(() {
              _dayOnly = true;
              step = _CaptureStep.success;
              isSubmitting = false;
            });
            return;
          }
          _resolvedSlot = resolved;
          timetableSlotId = resolved.periodId;
          periodIdToUse = timetableSlotId;
          print('✅ Resolved placeholder slot -> ${resolved.subject} (${resolved.hour}), id=$timetableSlotId');
        }
        if (timetableSlotId.isEmpty) {
          throw Exception('Timetable slot ID is empty. Cannot mark attendance.');
        }

        // 1️⃣ GPS fix (server verifies it against the campus geofence)
        final location = await LocationService.getCurrentLocation();

        // 2️⃣ Today's attendance record (day punch + periods with real _ids)
        final today = await TeacherApi.getToday(teacherId);
        final periods = (today['periods'] as List? ?? []).whereType<Map>().toList();

        // 3️⃣ Find the attendance period: by its own _id or by timetableSlotId
        final match = periods.firstWhere(
          (p) =>
              p['_id']?.toString() == timetableSlotId ||
              p['timetableSlotId']?.toString() == timetableSlotId,
          orElse: () => <String, dynamic>{},
        );
        final attendancePeriodId = match['_id']?.toString() ?? '';
        if (attendancePeriodId.isEmpty) {
          throw Exception(
              'This period is not in today\'s attendance record yet. Pull to refresh the dashboard and try again.');
        }
        periodIdToUse = attendancePeriodId;

        // Already punched / another period still running -> stop here, never
        // show a fake "success".
        final block = _blockReason(today, attendancePeriodId);
        if (block != null) {
          if (!mounted) return;
          setState(() {
            _blockTitle = block.$1;
            _blockMsg = block.$2;
            isSubmitting = false;
          });
          return;
        }

        // Already punched for this period -> skip straight to the class page.
        final alreadyPunched = (match['punchIn'] as Map?)?['time'] != null;
        if (!alreadyPunched) {
          try {
            // 4️⃣ The server requires the day punch first
            final dayPunched = (today['dayPunchIn'] as Map?)?['time'] != null;
            if (!dayPunched) {
              await TeacherApi.punchDay(
                  teacherId: teacherId, location: location, photo: photoFile);
            }
            // 5️⃣ Period punch (multipart: photo + location + punchedFrom=Mobile)
            final result = await TeacherApi.punchPeriod(
              teacherId: teacherId,
              periodId: periodIdToUse,
              location: location,
              photo: photoFile,
            );
            print('✅ Punch result: $result');
          } on ApiException catch (e) {
            // 409 = punched earlier (e.g. race / stale data) -> not an error.
            if (e.status != 409) rethrow;
          }
        }

        if (!mounted) return;
        setState(() {
          step = _CaptureStep.success;
          isSubmitting = false;
        });
      } catch (e) {
        print('❌ Error in _confirmAndSubmit: $e');
        print('   Request: teacherId=$teacherId, periodId=$periodIdToUse, date=$todayDate, status=Present, userId=$userId');
        if (e is ApiException) {
          print('   ApiException details: ${e.toString()}');
        }
        if (!mounted) return;
        setState(() {
          // Keep the reviewed photo so they can just retry submit instead
          // of having to retake it.
          step = _CaptureStep.reviewing;
          isSubmitting = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to mark attendance: $e')),
        );
      }
    });
  }

  // -------------------- UI --------------------
  @override
  Widget build(BuildContext context) {
    if (_punchedOut || _blockMsg != null) {
      return Scaffold(
        backgroundColor: AppColors.navy950,
        appBar: AppBar(
          backgroundColor: AppColors.navy950,
          foregroundColor: Colors.white,
          title: const Text('Face Attendance'),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_blockMsg != null ? Icons.lock_clock_rounded : Icons.logout_rounded,
                    size: 44, color: AppColors.gold300),
                const SizedBox(height: 16),
                Text(_blockMsg != null ? _blockTitle! : "You've punched out of college",
                    textAlign: TextAlign.center,
                    style: AppTheme.display(size: 17, color: Colors.white)),
                const SizedBox(height: 8),
                Text(
                    _blockMsg ??
                        "Your attendance for today is closed, so no more punches can be recorded. If this was a mistake, ask your master.",
                    textAlign: TextAlign.center,
                    style: AppTheme.body(size: 13, color: AppColors.mist300)),
                const SizedBox(height: 22),
                ElevatedButton.icon(
                  onPressed: () => Navigator.maybePop(context),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text('Back'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.navy950,
      appBar: AppBar(
        backgroundColor: AppColors.navy950,
        foregroundColor: Colors.white,
        title: const Text('Face Attendance'),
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
                    Text(widget.slot.subject,
                        style: AppTheme.display(size: 15, color: Colors.white)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.access_time_rounded,
                            size: 13, color: AppColors.mist300),
                        const SizedBox(width: 4),
                        Text(widget.slot.hour,
                            style: AppTheme.body(size: 11.5, color: AppColors.mist300)),
                        const SizedBox(width: 12),
                        const Icon(Icons.meeting_room_outlined,
                            size: 13, color: AppColors.mist300),
                        const SizedBox(width: 4),
                        Text(widget.slot.room,
                            style: AppTheme.body(size: 11.5, color: AppColors.mist300)),
                      ],
                    ),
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
    // No gold ring around the camera / captured photo: it looked like a
    // stray orange border. Only success gets a coloured (green) border.
    final borderColor = step == _CaptureStep.success
        ? AppColors.signalGreen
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

  /// What fills the frame: the success check, the captured photo (while
  /// reviewing or submitting), or the live camera preview otherwise.
  Widget _buildFrameContent() {
    if (step == _CaptureStep.success) {
      return const Icon(Icons.check_circle_rounded,
          size: 92, color: AppColors.signalGreen);
    }
    if (_capturedBytes != null) {
      return SizedBox.expand(
        child: Transform(
          alignment: Alignment.center,
          // The saved photo is the raw, unmirrored sensor image, but the
          // live preview above (and real mirrors) show a mirrored view —
          // flip it here so what the teacher reviews matches what they saw
          // while framing the shot.
          transform: Matrix4.rotationY(math.pi),
          child: Image.memory(_capturedBytes!, fit: BoxFit.cover),
        ),
      );
    }
    return _buildCameraPreview();
  }

  /// Live front-camera preview, cropped to fill the frame (the sensor's
  /// native preview size is landscape, so we swap width/height before
  /// covering the portrait-shaped frame).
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
        return Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.location_on_rounded,
                    size: 14, color: AppColors.gold300),
                const SizedBox(width: 4),
                Text('GPS Location: verified within campus radius',
                    style: AppTheme.body(size: 11.5, color: AppColors.mist300)),
              ],
            ),
          ],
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
            Text(_alreadyCheckedIn ? 'Already Checked In' : 'Attendance Marked',
                style: AppTheme.display(size: 16, color: AppColors.signalGreen)),
            const SizedBox(height: 4),
            Text(_dayOnly
                    ? (_alreadyCheckedIn
                        ? 'Your college attendance for today is already recorded'
                        : 'Face verified · GPS confirmed · No classes today')
                    : 'Face verified · GPS confirmed · ${widget.slot.hour}',
                style: AppTheme.body(size: 11.5, color: AppColors.mist300)),
          ],
        );
    }
  }

  Widget _buildActionArea(BuildContext context) {
    if (step == _CaptureStep.success) {
      return Column(
        children: [
          if (!_dayOnly)
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.gold400,
                foregroundColor: AppColors.navy950,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
              ),
              onPressed: () {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(
                    builder: (_) => TeacherClassAttendanceScreen(
                      slot: _resolvedSlot ?? widget.slot,
                      teacherId: widget.teacherId,
                      date: widget.date,
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.how_to_reg_rounded, size: 18),
              label: Text('Mark Class Attendance →',
                  style: AppTheme.body(size: 13, weight: FontWeight.w700, color: AppTheme.onGold)),
            ),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Back to Dashboard',
                style: AppTheme.body(size: 12.5, color: AppColors.mist300)),
          ),
        ],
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
                    : const Icon(Icons.check_rounded, size: 19),
                label: Text(
                  isSubmitting ? 'Submitting…' : 'Confirm & Mark Present',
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
          disabledBackgroundColor: AppColors.gold400.withOpacity(0.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kRadiusMd)),
        ),
        onPressed: step == _CaptureStep.scanning ? null : _capturePhoto,
        icon: const Icon(Icons.camera_alt_rounded, size: 19),
        label: Text(
          step == _CaptureStep.scanning ? 'Scanning…' : 'Capture Selfie',
          style: AppTheme.body(size: 13.5, weight: FontWeight.w700, color: AppTheme.onGold),
        ),
      ),
    );
  }
}