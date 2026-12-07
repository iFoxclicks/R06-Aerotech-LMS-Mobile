import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../services/api_client.dart';
import '../services/crm_api.dart';

class CrmStage {
  final String name;
  final Color color;
  final bool won;
  final bool lost;
  const CrmStage(this.name, this.color, {this.won = false, this.lost = false});

  factory CrmStage.fromJson(Map<String, dynamic> j) {
    Color c = const Color(0xFF6366F1);
    final hex = (j['color'] ?? '').toString().replaceFirst('#', '');
    if (hex.length == 6) {
      final v = int.tryParse('FF$hex', radix: 16);
      if (v != null) c = Color(v);
    }
    return CrmStage((j['name'] ?? '').toString(), c, won: j['won'] == true, lost: j['lost'] == true);
  }
}

/// Holds the CRM login. Two ways in:
///  * CRM staff (executive / CRM admin): e-mail + password -> own CRM token (stored securely)
///  * LMS Master: opens the CRM from the drawer using the existing LMS token (CRM admin rights, nothing stored)
class CrmSession extends ChangeNotifier {
  CrmSession._();
  static final CrmSession instance = CrmSession._();

  final FlutterSecureStorage _storage = const FlutterSecureStorage();

  String? token;
  String role = 'executive';
  String name = '';
  String email = '';
  String branch = '';
  bool viaLms = false;
  List<CrmStage> stages = const [];

  bool get isAdmin => role == 'admin';
  bool get active => token != null && token!.isNotEmpty;

  Color stageColor(String name) {
    for (final s in stages) {
      if (s.name == name) return s.color;
    }
    return const Color(0xFF6366F1);
  }

  static bool _expired(String t) {
    try {
      final p = t.split('.');
      if (p.length != 3) return false;
      final m = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(p[1]))));
      final exp = m['exp'];
      return exp is num && DateTime.now().millisecondsSinceEpoch ~/ 1000 >= exp - 60;
    } catch (_) {
      return false;
    }
  }

  void _wireUnauthorized() {
    CrmApi.instance.onUnauthorized = () {
      if (active) logout();
    };
  }

  /// Called at app start: brings back a saved CRM-staff login.
  Future<void> restore() async {
    final t = await _storage.read(key: 'crm_token');
    final u = await _storage.read(key: 'crm_user');
    if (t == null || u == null || _expired(t)) {
      await _wipe();
      return;
    }
    try {
      final m = jsonDecode(u) as Map<String, dynamic>;
      token = t;
      role = (m['role'] ?? 'executive').toString();
      name = (m['name'] ?? '').toString();
      email = (m['email'] ?? '').toString();
      branch = (m['branch'] ?? '').toString();
      viaLms = false;
      CrmApi.instance.setToken(t);
      _wireUnauthorized();
      notifyListeners();
    } catch (_) {
      await _wipe();
    }
  }

  Future<void> loginStaff(String email, String password) async {
    final r = await CrmApi.instance.post('/public/login',
        body: {'email': email.trim(), 'password': password}, auth: false) as Map;
    final user = Map<String, dynamic>.from(r['user'] as Map);
    token = r['token'].toString();
    role = (user['role'] ?? 'executive').toString();
    name = (user['name'] ?? '').toString();
    this.email = (user['email'] ?? '').toString();
    branch = (user['branch'] ?? '').toString();
    viaLms = false;
    await _storage.write(key: 'crm_token', value: token);
    await _storage.write(key: 'crm_user', value: jsonEncode(user));
    CrmApi.instance.setToken(token);
    _wireUnauthorized();
    await loadStages();
    notifyListeners();
  }

  /// LMS Master -> CRM (admin). Uses the LMS token already held by [ApiClient]; nothing is saved.
  Future<void> enterFromLms({required String displayName}) async {
    final t = ApiClient.instance.token;
    if (t == null || t.isEmpty) throw CrmApiException('Please sign in again to open the CRM.');
    token = t;
    role = 'admin';
    name = displayName;
    email = '';
    branch = 'Head Office';
    viaLms = true;
    CrmApi.instance.setToken(t);
    _wireUnauthorized();
    await loadStages();
    notifyListeners();
  }

  Future<void> loadStages() async {
    try {
      final r = await CrmApi.instance.get('/pipeline');
      if (r is List) {
        stages = r.map((e) => CrmStage.fromJson(Map<String, dynamic>.from(e as Map))).toList();
      }
    } catch (_) {
      // keep whatever we had; screens fall back to a neutral colour
    }
  }

  Future<void> _wipe() async {
    await _storage.delete(key: 'crm_token');
    await _storage.delete(key: 'crm_user');
  }

  Future<void> logout() async {
    token = null;
    CrmApi.instance.setToken(null);
    stages = const [];
    if (!viaLms) await _wipe();
    notifyListeners();
  }
}
