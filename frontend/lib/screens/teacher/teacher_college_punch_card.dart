import 'package:flutter/material.dart';
import '../../services/api_client.dart';
import '../../services/location_service.dart';
import '../../services/teacher_api.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/primitives.dart';
import 'teacher_punch_screen.dart';

/// College (day) attendance card: punch in on arrival, punch out on leaving.
/// Same selfie + GPS flow and same `/today` data as the Attendance page, so
/// the teacher can do the first thing of their day straight from the dashboard.
class TeacherCollegePunchCard extends StatefulWidget {
  final String teacherId;

  /// Called after a successful punch so the host screen can refresh.
  final VoidCallback? onChanged;

  const TeacherCollegePunchCard({
    super.key,
    required this.teacherId,
    this.onChanged,
  });

  @override
  State<TeacherCollegePunchCard> createState() => _TeacherCollegePunchCardState();
}

class _TeacherCollegePunchCardState extends State<TeacherCollegePunchCard> {
  Map<String, dynamic>? _dayIn;
  Map<String, dynamic>? _dayOut;
  bool _loading = true;
  bool _failed = false;

  bool get _hasDayIn => _dayIn?['time'] != null;
  bool get _hasDayOut => _dayOut?['time'] != null;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant TeacherCollegePunchCard old) {
    super.didUpdateWidget(old);
    if (old.teacherId != widget.teacherId) _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (widget.teacherId.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final today = await TeacherApi.getToday(widget.teacherId);
      if (!mounted) return;
      setState(() {
        _dayIn = (today['dayPunchIn'] as Map?)?.cast<String, dynamic>();
        _dayOut = (today['dayPunchOut'] as Map?)?.cast<String, dynamic>();
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  String _clock(dynamic iso) {
    final d = DateTime.tryParse('$iso')?.toLocal();
    if (d == null) return '—';
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m ${d.hour >= 12 ? 'PM' : 'AM'}';
  }

  Future<void> _punch({required bool out}) async {
    final id = widget.teacherId;
    if (id.isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TeacherPunchScreen(
          action: out ? 'Punch Out' : 'Punch In',
          title: out ? 'College Punch Out' : 'College Punch In',
          subtitle: out
              ? 'Record when you leave the college'
              : 'Record when you arrive at the college',
          onPhotoConfirmed: (photo) async {
            final location = await LocationService.getCurrentLocation();
            try {
              if (out) {
                await TeacherApi.punchOutDay(
                    teacherId: id, location: location, photo: photo);
              } else {
                await TeacherApi.punchDay(
                    teacherId: id, location: location, photo: photo);
              }
            } on ApiException catch (e) {
              // 409 = already recorded -> not an error.
              if (e.status != 409) rethrow;
            }
          },
        ),
      ),
    );
    if (!mounted) return;
    await _load(silent: true);
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final String status;
    final Color tone;
    if (_hasDayOut) {
      status = 'Punched out';
      tone = AppColors.signalGreen;
    } else if (_hasDayIn) {
      final late = _dayIn?['status'] == 'Late';
      status = late ? 'In college · Late' : 'In college';
      tone = late ? AppColors.signalAmber : AppColors.signalGreen;
    } else {
      status = 'Not punched in';
      tone = AppColors.ink500;
    }

    Widget timeCol(String label, String value) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppTheme.body(size: 11, color: AppColors.ink500)),
              const SizedBox(height: 2),
              Text(value,
                  style: AppTheme.body(
                      size: 14, weight: FontWeight.w700, color: AppColors.ink800)),
            ],
          ),
        );

    return AppCard(
      child: _loading
          ? const SizedBox(
              height: 64,
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.apartment_rounded, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text('College Attendance',
                            style: AppTheme.display(size: 15))),
                    Text(_failed ? 'Unavailable' : status,
                        style: AppTheme.body(
                            size: 12,
                            weight: FontWeight.w700,
                            color: _failed ? AppColors.ink500 : tone)),
                  ],
                ),
                const SizedBox(height: 12),
                if (_failed)
                  AppButton(
                    label: 'Retry',
                    icon: Icons.refresh_rounded,
                    fullWidth: true,
                    variant: AppBtnVariant.secondary,
                    onPressed: _load,
                  )
                else ...[
                  Row(
                    children: [
                      timeCol('Punch in', _hasDayIn ? _clock(_dayIn!['time']) : '—'),
                      timeCol('Punch out', _hasDayOut ? _clock(_dayOut!['time']) : '—'),
                    ],
                  ),
                  if (!_hasDayOut) ...[
                    const SizedBox(height: 12),
                    AppButton(
                      label: _hasDayIn ? 'Punch out of college' : 'Punch in to college',
                      icon: _hasDayIn ? Icons.logout_rounded : Icons.login_rounded,
                      fullWidth: true,
                      variant: _hasDayIn ? AppBtnVariant.secondary : AppBtnVariant.primary,
                      onPressed: () => _punch(out: _hasDayIn),
                    ),
                  ],
                ],
              ],
            ),
    );
  }
}