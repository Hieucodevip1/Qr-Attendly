import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:qr_attendly/models/ApiSchedule.dart';

class QrApiException implements Exception {
  final String code;
  final int? status;
  const QrApiException(this.code, {this.status});
  @override
  String toString() => 'QR API: $code';
}

/// Bearer token is injected per request, never saved in preferences or URLs.
/// Supports Flutter web and mobile using the already-resolved http package.
class QrApiClient {
  final Uri _base;
  final http.Client _client;
  final Future<String?> Function(bool forceRefresh) tokenProvider;
  QrApiClient({
    required String baseUrl, required this.tokenProvider, http.Client? client,
  }) : _base = _validateBase(baseUrl), _client = client ?? http.Client();

  static Uri _validateBase(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.host.isEmpty || uri.hasQuery || uri.hasFragment ||
        uri.userInfo.isNotEmpty ||
        (uri.scheme != 'https' &&
          !(uri.scheme == 'http' && ['localhost','127.0.0.1','10.0.2.2'].contains(uri.host)))) {
      throw const QrApiException('INVALID_BASE_URL');
    }
    return uri;
  }

  Uri _uri(String path, Map<String, String> query) {
    final prefix = _base.path.replaceFirst(RegExp(r'/+$'), '');
    return _base.replace(path: '$prefix$path', queryParameters: query);
  }

  Future<http.Response> _send(Uri uri, bool forceRefresh) async {
    final token = await tokenProvider(forceRefresh);
    if (token == null || token.isEmpty) throw const QrApiException('UNAUTHENTICATED', status: 401);
    final request = http.Request('GET', uri)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
    return (() async {
      final streamed = await _client.send(request);
      return http.Response.fromStream(streamed);
    })().timeout(const Duration(seconds: 15));
  }

  Future<ApiSchedule> schedule({required String schoolId, required String role}) async {
    if (!RegExp(r'^[a-z0-9][a-z0-9-]{0,39}$').hasMatch(schoolId) ||
        !['student','lecturer'].contains(role)) {
      throw const QrApiException('INVALID_SCOPE');
    }
    final uri = _uri('/v1/schools/$schoolId/schedule', {'role': role});
    var response = await _send(uri, false);
    if (response.statusCode == 401) response = await _send(uri, true);
    if (response.statusCode != 200) {
      throw QrApiException('REQUEST_FAILED', status: response.statusCode);
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) throw const FormatException('Invalid API response.');
    return ApiSchedule.fromJson(decoded, expectedSchool: schoolId, expectedRole: role);
  }

  void close() => _client.close();
}
