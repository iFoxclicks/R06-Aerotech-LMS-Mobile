import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/role.dart';
import '../services/api_client.dart';
import '../services/api_service.dart';
import '../services/teacher_api.dart';
import '../state/auth_state.dart';
import 'primitives.dart';

/// Avatar of the logged-in user: shows the uploaded profile photo (served from
/// the website server) and falls back to initials when there is none.
///   student -> Student.studentProfile
///   teacher -> Teacher.personal.staffProfile
///   master  -> MasterProfile.profilePhoto
///   director -> no photo on the web, so initials
class UserAvatar extends StatefulWidget {
  final AppRole role;
  final String name;
  final double size;
  const UserAvatar({super.key, required this.role, required this.name, this.size = 46});

  @override
  State<UserAvatar> createState() => _UserAvatarState();
}

class _UserAvatarState extends State<UserAvatar> {
  String? _path;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final auth = context.read<AuthState>();
      final userId = (auth.user?['id'] ?? auth.user?['_id'] ?? '').toString();
      String? p;
      switch (widget.role) {
        case AppRole.student:
          final sid = auth.studentId;
          if (sid == null || sid.isEmpty) return;
          final s = await ApiService.getStudentRaw(sid);
          p = s['studentProfile']?.toString();
          break;
        case AppRole.teacher:
          if (userId.isEmpty) return;
          final me = await TeacherApi.getMe(userId);
          final personal = (me['personal'] as Map?)?.cast<String, dynamic>() ?? {};
          p = personal['staffProfile']?.toString();
          break;
        case AppRole.master:
          if (userId.isEmpty) return;
          final m = await ApiClient().get('/api/master/profile/$userId/profile');
          if (m is Map) p = m['profilePhoto']?.toString();
          break;
        case AppRole.director:
          return;
      }
      if (!mounted || p == null || p.isEmpty || p == 'null') return;
      setState(() => _path = p);
    } catch (_) {
      // keep the initials avatar
    }
  }

  @override
  Widget build(BuildContext context) {
    final fallback = AppAvatar(widget.name, size: widget.size);
    final p = _path;
    if (p == null) return fallback;
    return ClipOval(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Image.network(
          ApiService.uploadUrl(p),
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => fallback,
        ),
      ),
    );
  }
}