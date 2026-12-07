import 'api_client.dart';
import 'api_constants.dart';

class AuthApi {
  final ApiClient _client = ApiClient();

  void setToken(String token) => _client.setToken(token);

  // POST /login
  Future<Map<String, dynamic>> login({
    required String identifier,
    required String password,
    required String role,
  }) async {
    final data = await _client.post('${ApiConstants.auth}/login', body: {
      'identifier': identifier,
      'password': password,
      'role': role,
    });
    return data as Map<String, dynamic>;
  }

  // GET /detect-role
  Future<Map<String, dynamic>> detectRole(String identifier) async {
    // Backend supports both `identifier` and `email` (identifier takes
    // priority: `const id = identifier || email;`), so this works either
    // way — but send `identifier` since that's what it actually is.
    final data = await _client.get('${ApiConstants.auth}/detect-role', queryParams: {'identifier': identifier});
    return data as Map<String, dynamic>;
  }

  // POST /verify-2fa
  Future<Map<String, dynamic>> verifyTwoFactor({
    required String userId,
    required String code,
  }) async {
    final data = await _client.post('${ApiConstants.auth}/verify-2fa', body: {
      'userId': userId,
      'code': code,
    });
    return data as Map<String, dynamic>;
  }

  // POST /2fa/setup
  Future<Map<String, dynamic>> generate2FASetup({
    required String userId,
  }) async {
    final data = await _client.post('${ApiConstants.auth}/2fa/setup', body: {'userId': userId});
    return data as Map<String, dynamic>;
  }

  // POST /2fa/verify-setup
  Future<Map<String, dynamic>> verifyTwoFactorSetup({
    required String userId,
    required String code,
    required String secret, // secret is needed by backend for verification
  }) async {
    final data = await _client.post('${ApiConstants.auth}/2fa/verify-setup', body: {
      'userId': userId,
      'code': code,
      'secret': secret,
    });
    return data as Map<String, dynamic>;
  }

  // POST /send-otp
  Future<Map<String, dynamic>> sendOtp({
    required String identifier,
  }) async {
    final data = await _client.post('${ApiConstants.auth}/send-otp', body: {'identifier': identifier});
    return data as Map<String, dynamic>;
  }

  // POST /verify-otp
  Future<Map<String, dynamic>> verifyOtp({
    required String identifier,
    required String code,
  }) async {
    final data = await _client.post('${ApiConstants.auth}/verify-otp', body: {
      'identifier': identifier,
      'code': code,
    });
    return data as Map<String, dynamic>;
  }

  // POST /reset-password (also used for create-password)
  Future<Map<String, dynamic>> resetPassword({
    required String userId,
    required String newPassword,
  }) async {
    final data = await _client.post('${ApiConstants.auth}/reset-password', body: {
      'userId': userId,
      'newPassword': newPassword,
    });
    return data as Map<String, dynamic>;
  }

  // POST /switch-role  (needs a valid session; `code` = authenticator code for master/director)
  Future<Map<String, dynamic>> switchRole({
    required String role,
    String? code,
  }) async {
    final data = await _client.post('${ApiConstants.auth}/switch-role', body: {
      'role': role,
      if (code != null) 'code': code,
    });
    return data as Map<String, dynamic>;
  }

  // GET /security-alerts (optional)
  Future<Map<String, dynamic>> getSecurityAlerts() async {
    final data = await _client.get('${ApiConstants.auth}/security-alerts');
    return data as Map<String, dynamic>;
  }

  // POST /change-password
  Future<Map<String, dynamic>> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final data = await _client.post('${ApiConstants.auth}/change-password', body: {
      'currentPassword': currentPassword,
      'newPassword': newPassword,
    });
    return data as Map<String, dynamic>;
  }
}