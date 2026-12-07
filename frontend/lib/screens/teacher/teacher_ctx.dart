import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';
import '../../services/api_service.dart';
import '../../state/auth_state.dart';

/// The logged-in teacher's id (AuthState first, then /by-user lookup).
Future<String?> resolveTeacherId(BuildContext context) async {
  final auth = context.read<AuthState>();
  final cached = auth.teacherId ?? auth.user?['teacherId']?.toString();
  if (cached != null && cached.isNotEmpty) return cached;
  final uid = userIdOf(context);
  if (uid.isEmpty) return null;
  return ApiService.getTeacherByUserId(uid);
}

/// The logged-in user's id ('' if unknown).
String userIdOf(BuildContext context) =>
    context.read<AuthState>().user?['id']?.toString() ?? '';
