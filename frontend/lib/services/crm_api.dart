import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'api_constants.dart';

class CrmApiException implements Exception {
  final String message;
  final int? status;
  CrmApiException(this.message, {this.status});
  @override
  String toString() => message;
}

/// Talks to /api/crm on the mobile backend. Kept separate from [ApiClient] on purpose:
/// a CRM-staff token must never be mixed with (or log out) the LMS session.
class CrmApi {
  CrmApi._();
  static final CrmApi instance = CrmApi._();

  final http.Client _client = http.Client();
  String? _token;

  /// Set by [CrmSession]; called when the server rejects the CRM token.
  void Function()? onUnauthorized;

  void setToken(String? t) => _token = t;
  String get _base => '${ApiConstants.baseUrl}/api/crm';

  Future<dynamic> _send(String method, String path,
      {Object? body, Map<String, String>? query, bool auth = true}) async {
    final uri = Uri.parse('$_base$path')
        .replace(queryParameters: (query == null || query.isEmpty) ? null : query);
    final req = http.Request(method, uri);
    req.headers['Content-Type'] = 'application/json';
    if (auth && _token != null) req.headers['Authorization'] = 'Bearer $_token';
    if (body != null) req.body = jsonEncode(body);

    http.Response res;
    try {
      res = await _client
          .send(req)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw CrmApiException('The server took too long to respond. Please try again.');
    } on SocketException {
      throw CrmApiException('No internet connection. Check your network and try again.');
    } catch (_) {
      throw CrmApiException('Could not reach the server. Please try again.');
    }

    dynamic data;
    if (res.body.isNotEmpty) {
      try {
        data = jsonDecode(res.body);
      } catch (_) {
        data = null;
      }
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return data;

    final msg = (data is Map && data['message'] != null)
        ? data['message'].toString()
        : 'Request failed (${res.statusCode})';
    if (res.statusCode == 401 && auth && _token != null) onUnauthorized?.call();
    throw CrmApiException(msg, status: res.statusCode);
  }

  Future<dynamic> get(String path, {Map<String, String>? query}) => _send('GET', path, query: query);
  Future<dynamic> post(String path, {Object? body, bool auth = true}) => _send('POST', path, body: body ?? {}, auth: auth);
  Future<dynamic> patch(String path, {Object? body}) => _send('PATCH', path, body: body ?? {});
  Future<dynamic> put(String path, {Object? body}) => _send('PUT', path, body: body ?? {});
  Future<dynamic> delete(String path) => _send('DELETE', path);
}
