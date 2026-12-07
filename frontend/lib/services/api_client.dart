import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data'; // Added for Uint8List
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'api_constants.dart';

class ApiClient {
  /// Full http(s) URLs (e.g. the website server for file uploads) are used as-is;
  /// relative endpoints go to the mobile backend ([ApiConstants.baseUrl]).
  static String _resolve(String endpoint) =>
      endpoint.startsWith('http') ? endpoint : '${ApiConstants.baseUrl}$endpoint';

  // Shared instance so the auth token set at login is visible to every
  // service (AuthApi, ApiService, ...) instead of each holding its own
  // client with its own (possibly-unset) token.
  static final ApiClient instance = ApiClient._internal();
  factory ApiClient() => instance;
  ApiClient._internal();

  final http.Client _client = http.Client();
  String? _token;

  void setToken(String token) => _token = token;

  /// Called when a logged-in session is rejected by the server (expired / invalid token).
  /// Set once in main.dart; clears the saved session and returns to the landing screen.
  void Function()? onUnauthorized;

  void _checkSessionExpired(int? status, String endpoint, dynamic body) {
    if (status != 401 || _token == null || _token!.isEmpty) return;
    if (endpoint.startsWith(ApiConstants.auth)) return; // login / 2FA / switch-role 401s are not expiry
    if (body is Map && body['requires2FA'] == true) return;
    onUnauthorized?.call();
  }

  /// Needed for file URLs that authenticate with `?token=` (preview/stream
  /// links opened in the browser or a viewer app, same as the web app).
  String? get token => _token;

  // Returns dynamic (not Map) because some endpoints (e.g. GET /api/students,
  // GET /api/colleges) respond with a raw JSON array, not an object.
  Future<dynamic> request({
    required String method,
    required String endpoint,
    Map<String, dynamic>? body,
    Map<String, String>? queryParams,
  }) async {
    final uri = Uri.parse(_resolve(endpoint))
        .replace(queryParameters: queryParams);

    final headers = {
      'Content-Type': 'application/json',
      if (_token != null) 'Authorization': 'Bearer $_token',
    };

    http.Response response;
    try {
      response = await _client.send(
        http.Request(method, uri)
          ..headers.addAll(headers)
          ..body = body != null ? jsonEncode(body) : '',
      ).then(http.Response.fromStream).timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw NetworkException(
        'The request took too long to respond. Please try again.',
        isTimeout: true,
      );
    } on SocketException {
      throw NetworkException(
        'No internet connection. Please check your network and try again.',
      );
    } catch (e) {
      throw NetworkException('Something went wrong while contacting the server: $e');
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return null;
      return jsonDecode(response.body);
    } else {
      dynamic errorBody;

      try {
        errorBody = response.body.isNotEmpty
            ? jsonDecode(response.body)
            : {'message': 'Unknown error'};
      } catch (_) {
        errorBody = {
          'message': response.body.isNotEmpty
              ? response.body
              : 'Unknown error',
        };
      }

      _checkSessionExpired(response.statusCode, endpoint, errorBody);
      print('API ERROR');
      print('URL: $uri');
      print('STATUS: ${response.statusCode}');
      print('BODY: ${response.body}');

      throw ApiException(
        message: errorBody is Map
            ? (errorBody['message']?.toString() ?? 'Request failed')
            : 'Request failed',
        status: response.statusCode,
        data: errorBody is Map<String, dynamic> ? errorBody : null,
      );
    }
  }

  Future<dynamic> get(String endpoint, {Map<String, String>? queryParams}) =>
      request(method: 'GET', endpoint: endpoint, queryParams: queryParams);

  Future<dynamic> post(String endpoint, {Map<String, dynamic>? body}) =>
      request(method: 'POST', endpoint: endpoint, body: body);

  Future<dynamic> patch(String endpoint, {Map<String, dynamic>? body}) =>
      request(method: 'PATCH', endpoint: endpoint, body: body);

  Future<dynamic> put(String endpoint, {Map<String, dynamic>? body}) =>
      request(method: 'PUT', endpoint: endpoint, body: body);

  /// Uploads a file either from disk (Mobile) or from memory (Web).
  /// [filePath] may be null if [fileBytes] is provided (Web).
  /// [fileBytes] may be null if [filePath] is provided (Mobile).
  Future<dynamic> upload(
    String endpoint, {
    String method = 'POST',
    String? filePath,
    Uint8List? fileBytes,
    String fileField = 'file',
    String? filename,
    String? contentType,
    Map<String, String>? fields,
    Duration timeout = const Duration(minutes: 15),
  }) async {
    final request =
        http.MultipartRequest(method, Uri.parse(_resolve(endpoint)));
    if (_token != null) request.headers['Authorization'] = 'Bearer $_token';
    if (fields != null) request.fields.addAll(fields);

    // FIXED: Handle Web (bytes) vs Mobile (path)
    if (fileBytes != null) {
      request.files.add(http.MultipartFile.fromBytes(
        fileField,
        fileBytes,
        filename: filename,
        contentType: contentType != null ? MediaType.parse(contentType) : null,
      ));
    } else if (filePath != null) {
      request.files.add(await http.MultipartFile.fromPath(
        fileField,
        filePath,
        filename: filename,
        contentType: contentType != null ? MediaType.parse(contentType) : null,
      ));
    }

    http.Response response;
    try {
      final streamed = await _client.send(request).timeout(timeout);
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw NetworkException('The upload took too long. Check your connection and try again.',
          isTimeout: true);
    } on SocketException {
      throw NetworkException('No internet connection. Please check your network and try again.');
    } catch (e) {
      throw NetworkException('Something went wrong while uploading: $e');
    }

    dynamic body;
    try {
      body = response.body.isEmpty ? null : jsonDecode(response.body);
    } catch (_) {
      body = null;
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return body;
    _checkSessionExpired(response.statusCode, endpoint, body);
    throw ApiException(
      message: body is Map ? (body['message']?.toString() ?? 'Request failed') : 'Request failed',
      status: response.statusCode,
      data: body is Map<String, dynamic> ? body : null,
    );
  }

  Future<dynamic> delete(String endpoint) =>
      request(method: 'DELETE', endpoint: endpoint);

  /// Uploads several files under the same [fileField] (e.g. assignment
  /// page images) plus plain text [fields].
  Future<dynamic> postMultipartFiles(
    String endpoint, {
    required List<MapEntry<String, List<int>>> files, // filename -> bytes
    required String fileField,
    String contentType = 'image/jpeg',
    Map<String, String>? fields,
  }) async {
    final request = http.MultipartRequest(
        'POST', Uri.parse(_resolve(endpoint)));
    if (_token != null) request.headers['Authorization'] = 'Bearer $_token';
    if (fields != null) request.fields.addAll(fields);
    for (final f in files) {
      request.files.add(http.MultipartFile.fromBytes(
        fileField,
        f.value,
        filename: f.key,
        contentType: MediaType.parse(contentType),
      ));
    }
    http.Response response;
    try {
      final streamed =
          await _client.send(request).timeout(const Duration(minutes: 15));
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw NetworkException(
          'The upload took too long. Check your connection and try again.',
          isTimeout: true);
    } on SocketException {
      throw NetworkException(
          'No internet connection. Please check your network and try again.');
    }
    dynamic body;
    try {
      body = response.body.isEmpty ? null : jsonDecode(response.body);
    } catch (_) {
      body = null;
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return body;
    _checkSessionExpired(response.statusCode, endpoint, body);
    throw ApiException(
      message: body is Map
          ? (body['message']?.toString() ?? 'Request failed')
          : 'Request failed',
      status: response.statusCode,
      data: body is Map<String, dynamic> ? body : null,
    );
  }

  /// Uploads [file] as multipart/form-data under [fileField], alongside any
  /// plain text [fields]. Used for endpoints that take an image (e.g. the
  /// teacher attendance selfie) instead of JSON.
  Future<dynamic> postMultipart(
    String endpoint, {
    required List<int> bytes,
    required String filename,
    required String fileField,
    String? contentType,
    Map<String, String>? fields,
    String method = 'POST', // 'PATCH' for resubmits
  }) async {
    final uri = Uri.parse(_resolve(endpoint));
    final request = http.MultipartRequest(method, uri);

    if (_token != null) {
      request.headers['Authorization'] = 'Bearer $_token';
    }
    if (fields != null) request.fields.addAll(fields);
    request.files.add(
      http.MultipartFile.fromBytes(
        fileField,
        bytes,
        filename: filename,
        // Without this, http defaults to application/octet-stream, which
        // fails the server's "only image/* files" check.
        contentType: MediaType.parse(contentType ?? 'image/jpeg'),
      ),
    );

    http.Response response;
    try {
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw NetworkException(
        'The request took too long to respond. Please try again.',
        isTimeout: true,
      );
    } on SocketException {
      throw NetworkException(
        'No internet connection. Please check your network and try again.',
      );
    } catch (e) {
      throw NetworkException('Something went wrong while contacting the server: $e');
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.isEmpty) return null;
      return jsonDecode(response.body);
    } else {
      dynamic errorBody;
      try {
        errorBody = response.body.isNotEmpty
            ? jsonDecode(response.body)
            : {'message': 'Unknown error'};
      } catch (_) {
        errorBody = {'message': response.body};
      }
      _checkSessionExpired(response.statusCode, endpoint, errorBody);
      throw ApiException(
        message: errorBody is Map
            ? (errorBody['message']?.toString() ?? 'Request failed')
            : 'Request failed',
        status: response.statusCode,
        data: errorBody is Map<String, dynamic> ? errorBody : null,
      );
    }
  }
}

class ApiException implements Exception {
  final String message;
  final int? status;
  final Map<String, dynamic>? data;
  ApiException({required this.message, this.status, this.data});

  @override
  String toString() => message;
}

/// Thrown when the request never reached the server / never got a response —
/// as opposed to [ApiException], which means the server responded with an
/// error status. Lets UI code show "check your connection" vs "timed out"
/// vs a real server-side error message, instead of one generic string.
class NetworkException implements Exception {
  final String message;
  final bool isTimeout;
  NetworkException(this.message, {this.isTimeout = false});

  @override
  String toString() => message;
}