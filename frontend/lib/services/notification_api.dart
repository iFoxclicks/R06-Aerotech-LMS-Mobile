import '../services/api_client.dart';

/// In-app notifications for the logged-in user (leave requested / approved /
/// rejected, ...). Backed by /api/notifications.
class NotificationApi {
  static final ApiClient _client = ApiClient();
  static const String _base = '/api/notifications';

  static Future<List<Map<String, dynamic>>> getMine({int limit = 50}) async {
    final data = await _client.get('$_base/mine', queryParams: {'limit': '$limit'});
    final list = (data as Map)['notifications'] as List? ?? [];
    return list.cast<Map<String, dynamic>>();
  }

  static Future<int> unreadCount() async {
    final data = await _client.get('$_base/unread-count');
    return ((data as Map)['count'] as num?)?.toInt() ?? 0;
  }

  static Future<void> markRead(String id) async {
    await _client.patch('$_base/$id/read');
  }

  static Future<void> markAllRead() async {
    await _client.patch('$_base/read-all');
  }

  /// Registers this device's FCM token so the server can push to it.
  /// NOTE: assumes ApiClient has post(path, body: {...}); adjust to your signature.
  static Future<void> registerToken(String token) async {
    await _client.post('$_base/token', body: {'token': token});
  }

  /// Removes this device's FCM token (call on logout).
  static Future<void> unregisterToken(String token) async {
    await _client.post('$_base/token/remove', body: {'token': token});
  }
}