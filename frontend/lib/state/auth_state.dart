import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/material.dart';
import '../services/auth_api.dart';
import '../services/api_service.dart';

class AuthState extends ChangeNotifier {
  final AuthApi _authApi = AuthApi();
  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  bool _isLoading = false;
  String? _token;
  String? _role;
  Map<String, dynamic>? _user;
  String? _teacherId;   // <-- added
  String? _studentId;   // resolved via /api/students/by-user/:userId — see setCredentials
  String? _directorId;  // resolved via /api/directors/by-user/:userId — see setCredentials
  List<String> _collegeIds = []; // the college(s) this director manages

  bool get isLoading => _isLoading;
  String? get token => _token;
  String? get role => _role;
  Map<String, dynamic>? get user => _user;
  String? get teacherId => _teacherId;   // <-- getter
  String? get studentId => _studentId;
  String? get directorId => _directorId;
  List<String> get collegeIds => _collegeIds;
  bool get isLoggedIn => _token != null;

  static const _authKeys = [
    'auth_token', 'auth_role', 'auth_user', 'auth_teacher_id',
    'auth_student_id', 'auth_director_id', 'auth_college_ids',
  ];

  // Clears only the login session — never app preferences such as dark mode.
  Future<void> _clearAuthStorage() async {
    for (final k in _authKeys) {
      await _storage.delete(key: k);
    }
  }

  /// Completes once the saved session (if any) has been read from secure storage.
  late final Future<void> ready;

  /// Every portal this person can open, in display order (master, director, teacher, student).
  List<String> get roles {
    const order = ['master', 'director', 'teacher', 'student'];
    final raw = ((_user?['roles'] as List?) ?? const []).map((e) => e.toString()).toSet();
    if (_role != null) raw.add(_role!);
    return order.where(raw.contains).toList();
  }

  /// True once this session has passed two-factor (so master/director switches need no code).
  bool get hasMfa => _user?['mfa'] == true;

  // JWT `exp` check (no network) so an expired saved token is never restored.
  static bool _isExpired(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return false;
      final payload = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      final exp = payload['exp'];
      if (exp is! num) return false;
      return DateTime.now().millisecondsSinceEpoch ~/ 1000 >= exp - 60;
    } catch (_) {
      return false;
    }
  }

  String? _pendingUserId;
  String? get pendingUserId => _pendingUserId;
  void setPendingUserId(String? id) {
    _pendingUserId = id;
    notifyListeners();
  }

  AuthState() {
    ready = _loadFromStorage();
  }

  Future<void> _loadFromStorage() async {
    final token = await _storage.read(key: 'auth_token');
    final role = await _storage.read(key: 'auth_role');
    final userData = await _storage.read(key: 'auth_user');
    final teacherId = await _storage.read(key: 'auth_teacher_id'); // <-- added
    final studentId = await _storage.read(key: 'auth_student_id');
    final directorId = await _storage.read(key: 'auth_director_id');
    final collegeIdsRaw = await _storage.read(key: 'auth_college_ids');
    if (token != null && _isExpired(token)) {
      await _clearAuthStorage(); // saved session expired — start clean
      return;
    }
    if (token != null && role != null && userData != null) {
      _token = token;
      _role = role;
      _user = jsonDecode(userData);
      _teacherId = teacherId; // <-- added
      _studentId = studentId;
      _directorId = directorId;
      _collegeIds = collegeIdsRaw != null ? List<String>.from(jsonDecode(collegeIdsRaw)) : [];
      _authApi.setToken(token);
      notifyListeners();
    }
  }

  Future<void> setCredentials({
    required String token,
    required String role,
    required Map<String, dynamic> user,
    String? teacherId,   // kept for API compat; callers pass result['teacherId'],
                          // which the backend never actually populates (see below)
  }) async {
    _token = token;
    _role = role;
    _user = user;
    _authApi.setToken(token);
    await _storage.write(key: 'auth_token', value: token);
    await _storage.write(key: 'auth_role', value: role);
    await _storage.write(key: 'auth_user', value: jsonEncode(user));

    // The backend's /api/auth/login and /api/auth/2fa/verify responses only
    // include the User account's own id (user['id']) — not the Student/Teacher
    // document's _id that /api/students/..., /api/teachers/...,
    // /api/student-attendance/..., and /api/teacher-attendance/... actually
    // require. Resolve the right one here, once, via the by-user lookups so
    // every screen can just read AuthState.studentId / .teacherId.
    _studentId = null;
    _teacherId = null;
    _directorId = null;
    _collegeIds = [];
    await _storage.delete(key: 'auth_student_id');
    await _storage.delete(key: 'auth_teacher_id');
    await _storage.delete(key: 'auth_director_id');
    await _storage.delete(key: 'auth_college_ids');
    final userId = user['id'] as String?;
    if (userId != null) {
      if (role == 'student') {
        final resolvedId = await ApiService.getStudentByUserId(userId);
        if (resolvedId != null) {
          _studentId = resolvedId;
          await _storage.write(key: 'auth_student_id', value: resolvedId);
        }
      } else if (role == 'teacher') {
        final resolvedId = teacherId ?? await ApiService.getTeacherByUserId(userId);
        if (resolvedId != null) {
          _teacherId = resolvedId;
          await _storage.write(key: 'auth_teacher_id', value: resolvedId);
        }
      } else if (role == 'director') {
        final director = await ApiService.getDirectorByUserId(userId);
        if (director != null) {
          _directorId = director['_id'] as String?;
          _collegeIds = ((director['collegeIds'] as List?) ?? [])
              .map((e) => e.toString())
              .toList();
          if (_directorId != null) {
            await _storage.write(key: 'auth_director_id', value: _directorId!);
          }
          await _storage.write(key: 'auth_college_ids', value: jsonEncode(_collegeIds));
        }
      }
    }

    _pendingUserId = null;
    notifyListeners();
  }

  Future<void> logout() async {
    _token = null;
    _role = null;
    _user = null;
    _teacherId = null; // <-- clear
    _studentId = null;
    _directorId = null;
    _collegeIds = [];
    _authApi.setToken('');
    await _clearAuthStorage();
    _pendingUserId = null;
    notifyListeners();
  }

  // ----- API Actions -----

  Future<Map<String, dynamic>> detectRole(String identifier) async {
    return await _authApi.detectRole(identifier);
  }

  Future<Map<String, dynamic>> login({
    required String identifier,
    required String password,
    required String role,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      final result = await _authApi.login(
        identifier: identifier,
        password: password,
        role: role,
      );
      if (result['requires2FASetup'] == true) {
        _pendingUserId = result['userId'];
        notifyListeners();
        return result;
      } else if (result['requires2FA'] == true) {
        _pendingUserId = result['userId'];
        notifyListeners();
        return result;
      } else {
        await setCredentials(
          token: result['token'],
          role: role,
          user: result['user'],
          teacherId: result['teacherId'], // <-- pass it
        );
        return result;
      }
    } catch (e) {
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> verifyTwoFactor({
    required String userId,
    required String code,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      final result = await _authApi.verifyTwoFactor(
        userId: userId,
        code: code,
      );
      await setCredentials(
        token: result['token'],
        role: result['user']['role'] ?? _role!,
        user: result['user'],
        teacherId: result['teacherId'], // <-- pass it
      );
      return result;
    } catch (e) {
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Moves a multi-role person to another portal without signing in again.
  /// Throws [ApiException]: 403 + data['requires2FA'] => ask for the authenticator code and retry
  /// with [code]; 401 + requires2FA => wrong code; 409 + requires2FASetup => sign in to that portal.
  Future<void> switchRole(String role, {String? code}) async {
    final result = await _authApi.switchRole(role: role, code: code);
    await setCredentials(
      token: result['token'],
      role: role,
      user: Map<String, dynamic>.from(result['user']),
    );
  }

  Future<Map<String, dynamic>> generate2FASetup({
    required String userId,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      final result = await _authApi.generate2FASetup(userId: userId);
      return result;
    } catch (e) {
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> verifyTwoFactorSetup({
    required String userId,
    required String code,
    required String secret,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      final result = await _authApi.verifyTwoFactorSetup(
        userId: userId,
        code: code,
        secret: secret,
      );
      await setCredentials(
        token: result['token'],
        role: result['user']['role'] ?? _role!,
        user: result['user'],
        teacherId: result['teacherId'], // <-- pass it
      );
      return result;
    } catch (e) {
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> sendOtp({
    required String identifier,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      final result = await _authApi.sendOtp(identifier: identifier);
      return result;
    } catch (e) {
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> verifyOtp({
    required String identifier,
    required String code,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      final result = await _authApi.verifyOtp(
        identifier: identifier,
        code: code,
      );
      return result;
    } catch (e) {
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> resetPassword({
    required String userId,
    required String newPassword,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      final result = await _authApi.resetPassword(
        userId: userId,
        newPassword: newPassword,
      );
      if (result['requires2FASetup'] == true) {
        _pendingUserId = userId;
        notifyListeners();
      } else if (result['requires2FA'] == true) {
        _pendingUserId = userId;
        notifyListeners();
      } else if (result['token'] != null) {
        await setCredentials(
          token: result['token'],
          role: result['user']['role'] ?? _role!,
          user: result['user'],
          teacherId: result['teacherId'], // <-- pass it
        );
      }
      return result;
    } catch (e) {
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      await _authApi.changePassword(
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
    } catch (e) {
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}