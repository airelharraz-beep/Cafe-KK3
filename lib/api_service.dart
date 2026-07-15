import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  const ApiException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ApiService {
  ApiService._();

  /// Android emulators reach the development computer through 10.0.2.2.
  /// Override this for a physical phone with:
  /// --dart-define=API_BASE_URL=http://192.168.x.x:8080
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8080',
  );

  static String? _token;
  static String? _role;

  static bool get isAuthenticated => _token != null;
  static bool get isAdmin => _role == 'admin';

  static Future<void> login(String email, String password) async {
    final response = await _send(
      () => http.post(
        Uri.parse('$baseUrl/login'),
        headers: _jsonHeaders,
        body: jsonEncode({'email': email, 'password': password}),
      ),
    );

    final body = _decodeBody(response);
    if (response.statusCode != 200) {
      throw ApiException(_messageFrom(body, 'Invalid email or password'));
    }

    _storeSession(body);
  }

  static Future<void> register(String email, String password) async {
    final response = await _send(
      () => http.post(
        Uri.parse('$baseUrl/register'),
        headers: _jsonHeaders,
        body: jsonEncode({'email': email, 'password': password}),
      ),
    );

    final body = _decodeBody(response);
    if (response.statusCode != 201) {
      throw ApiException(_messageFrom(body, 'Could not create the account.'));
    }

    _storeSession(body);
  }

  static Future<void> logout() async {
    final token = _token;
    _token = null;
    _role = null;
    if (token == null) return;

    try {
      await _send(
        () => http.post(
          Uri.parse('$baseUrl/logout'),
          headers: {..._jsonHeaders, 'Authorization': 'Bearer $token'},
        ),
      );
    } on ApiException {
      // The local session is already cleared, even if the server is offline.
    }
  }

  static Future<void> submitOrder(
    List<Map<String, dynamic>> items,
    double total,
  ) async {
    final response = await _authorizedPost('/orders', {
      'items': items,
      'total': total,
    });
    final body = _decodeBody(response);

    if (response.statusCode == 401) {
      _token = null;
      _role = null;
      throw const ApiException('Your session expired. Please log in again.');
    }
    if (response.statusCode != 201) {
      throw ApiException(_messageFrom(body, 'Could not confirm the order.'));
    }
  }

  static Future<Map<String, dynamic>> getAdminData() async {
    final response = await _authorizedGet('/admin/database');
    final body = _decodeBody(response);

    if (response.statusCode == 401) {
      _token = null;
      _role = null;
      throw const ApiException('Your session expired. Please log in again.');
    }
    if (response.statusCode != 200) {
      throw ApiException(_messageFrom(body, 'Could not load admin data.'));
    }
    return body;
  }

  static Future<void> deleteAdminOrder(int orderId) async {
    final response = await _authorizedDelete('/admin/orders/$orderId');
    final body = _decodeBody(response);

    if (response.statusCode == 401) {
      _token = null;
      _role = null;
      throw const ApiException('Your session expired. Please log in again.');
    }
    if (response.statusCode != 200) {
      throw ApiException(_messageFrom(body, 'Could not delete the order.'));
    }
  }

  static Future<http.Response> _authorizedPost(
    String path,
    Map<String, dynamic> body,
  ) {
    final token = _token;
    if (token == null) {
      throw const ApiException('Please log in first.');
    }

    return _send(
      () => http.post(
        Uri.parse('$baseUrl$path'),
        headers: {..._jsonHeaders, 'Authorization': 'Bearer $token'},
        body: jsonEncode(body),
      ),
    );
  }

  static Future<http.Response> _authorizedGet(String path) {
    final token = _token;
    if (token == null) {
      throw const ApiException('Please log in first.');
    }

    return _send(
      () => http.get(
        Uri.parse('$baseUrl$path'),
        headers: {..._jsonHeaders, 'Authorization': 'Bearer $token'},
      ),
    );
  }

  static Future<http.Response> _authorizedDelete(String path) {
    final token = _token;
    if (token == null) {
      throw const ApiException('Please log in first.');
    }

    return _send(
      () => http.delete(
        Uri.parse('$baseUrl$path'),
        headers: {..._jsonHeaders, 'Authorization': 'Bearer $token'},
      ),
    );
  }

  static void _storeSession(Map<String, dynamic> body) {
    final token = body['token'];
    final role = body['role'];
    if (token is! String || token.isEmpty || role is! String) {
      throw const ApiException('The server returned an invalid session.');
    }
    _token = token;
    _role = role;
  }

  static Future<http.Response> _send(
    Future<http.Response> Function() request,
  ) async {
    try {
      return await request().timeout(const Duration(seconds: 10));
    } on TimeoutException {
      throw const ApiException('The server took too long to respond.');
    } on http.ClientException {
      throw ApiException(
        'Cannot reach $baseUrl. Check that the API is running and both '
        'devices are on the same network.',
      );
    }
  }

  static Map<String, dynamic> _decodeBody(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, dynamic> ? decoded : {};
    } on FormatException {
      return {};
    }
  }

  static String _messageFrom(Map<String, dynamic> body, String fallback) {
    final message = body['message'];
    return message is String && message.isNotEmpty ? message : fallback;
  }

  static const Map<String, String> _jsonHeaders = {
    'Content-Type': 'application/json',
    'Accept': 'application/json',
  };
}
