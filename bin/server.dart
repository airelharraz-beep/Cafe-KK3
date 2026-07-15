import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'database.dart';

typedef Handler = FutureOr<void> Function(HttpRequest request);
typedef Middleware = Handler Function(Handler next);

const _sessionLifetime = Duration(hours: 8);
final _sessions = <String, Session>{};
final _random = Random.secure();
late final AppDatabase _database;

class Session {
  const Session({
    required this.userId,
    required this.role,
    required this.expiresAt,
  });

  final int userId;
  final String role;
  final DateTime expiresAt;
}

Future<void> main() async {
  _database = AppDatabase.open();
  final port = int.tryParse(Platform.environment['PORT'] ?? '') ?? 8080;
  final handler = _compose(_router, [corsMiddleware, loggingMiddleware]);
  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);

  stdout.writeln('CampusBite API listening on http://0.0.0.0:$port');
  stdout.writeln('SQLite database: ${File(databasePath).absolute.path}');
  stdout.writeln(
    'Use your computer LAN IP (for example 192.168.x.x) on a phone.',
  );

  await for (final request in server) {
    unawaited(_handleSafely(handler, request));
  }
}

Handler _compose(Handler handler, List<Middleware> middleware) {
  return middleware.reversed.fold(handler, (next, item) => item(next));
}

Future<void> _handleSafely(Handler handler, HttpRequest request) async {
  try {
    await handler(request);
  } catch (error, stackTrace) {
    stderr.writeln('$error\n$stackTrace');
    try {
      await _json(request, HttpStatus.internalServerError, {
        'message': 'Internal server error',
      });
    } catch (_) {
      await request.response.close();
    }
  }
}

Handler corsMiddleware(Handler next) {
  return (request) async {
    request.response.headers
      ..set('Access-Control-Allow-Origin', '*')
      ..set('Access-Control-Allow-Headers', 'Content-Type, Authorization')
      ..set('Access-Control-Allow-Methods', 'GET, POST, DELETE, OPTIONS');

    if (request.method == 'OPTIONS') {
      request.response.statusCode = HttpStatus.noContent;
      await request.response.close();
      return;
    }
    await next(request);
  };
}

Handler loggingMiddleware(Handler next) {
  return (request) async {
    final stopwatch = Stopwatch()..start();
    await next(request);
    stdout.writeln(
      '${request.method} ${request.uri.path} '
      '${request.response.statusCode} ${stopwatch.elapsedMilliseconds}ms',
    );
  };
}

Handler authenticationMiddleware(Handler next) {
  return (request) async {
    _sessions.removeWhere(
      (_, session) => session.expiresAt.isBefore(DateTime.now()),
    );
    final authorization = request.headers.value(
      HttpHeaders.authorizationHeader,
    );
    final token = authorization?.startsWith('Bearer ') == true
        ? authorization!.substring(7)
        : null;

    if (token == null || !_sessions.containsKey(token)) {
      await _json(request, HttpStatus.unauthorized, {
        'message': 'A valid bearer token is required.',
      });
      return;
    }
    await next(request);
  };
}

Handler adminAuthorizationMiddleware(Handler next) {
  return (request) async {
    final token = _tokenFromRequest(request);
    final session = token == null ? null : _sessions[token];
    if (session?.role != 'admin') {
      await _json(request, HttpStatus.forbidden, {
        'message': 'Administrator access is required.',
      });
      return;
    }
    await next(request);
  };
}

Future<void> _router(HttpRequest request) async {
  if (request.method == 'GET' && request.uri.path == '/health') {
    await _json(request, HttpStatus.ok, {'status': 'ok'});
    return;
  }
  if (request.method == 'POST' && request.uri.path == '/login') {
    await _login(request);
    return;
  }
  if (request.method == 'POST' && request.uri.path == '/register') {
    await _register(request);
    return;
  }

  // Every route below this point passes through authentication middleware.
  await authenticationMiddleware(_protectedRouter)(request);
}

Future<void> _login(HttpRequest request) async {
  final body = await _readJson(request);
  final email = body['email'];
  final password = body['password'];

  if (email is! String || password is! String) {
    await _json(request, HttpStatus.unauthorized, {
      'message': 'Invalid email or password',
    });
    return;
  }

  final user = _database.authenticate(email, password);
  if (user == null) {
    await _json(request, HttpStatus.unauthorized, {
      'message': 'Invalid email or password',
    });
    return;
  }

  await _createSession(request, user.id, user.role, HttpStatus.ok);
}

Future<void> _register(HttpRequest request) async {
  final body = await _readJson(request);
  final email = body['email'];
  final password = body['password'];

  if (email is! String || !_isValidEmail(email.trim())) {
    await _json(request, HttpStatus.badRequest, {
      'message': 'Enter a valid email address.',
    });
    return;
  }
  if (password is! String || password.length < 6 || password.length > 128) {
    await _json(request, HttpStatus.badRequest, {
      'message': 'Password must contain between 6 and 128 characters.',
    });
    return;
  }

  final userId = _database.createUser(email, password);
  if (userId == null) {
    await _json(request, HttpStatus.conflict, {
      'message': 'An account with this email already exists.',
    });
    return;
  }

  await _createSession(request, userId, 'student', HttpStatus.created);
}

Future<void> _createSession(
  HttpRequest request,
  int userId,
  String role,
  int statusCode,
) async {
  final token = base64Url.encode(
    List<int>.generate(32, (_) => _random.nextInt(256)),
  );
  _sessions[token] = Session(
    userId: userId,
    role: role,
    expiresAt: DateTime.now().add(_sessionLifetime),
  );
  await _json(request, statusCode, {
    'token': token,
    'role': role,
    'expiresIn': _sessionLifetime.inSeconds,
  });
}

bool _isValidEmail(String email) {
  return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);
}

Future<void> _protectedRouter(HttpRequest request) async {
  if (request.method == 'GET' && request.uri.path == '/admin/database') {
    await adminAuthorizationMiddleware(_adminDatabase)(request);
    return;
  }

  final deleteOrderMatch = RegExp(
    r'^/admin/orders/(\d+)$',
  ).firstMatch(request.uri.path);
  if (request.method == 'DELETE' && deleteOrderMatch != null) {
    final orderId = int.parse(deleteOrderMatch.group(1)!);
    await adminAuthorizationMiddleware(
      (request) => _deleteOrder(request, orderId),
    )(request);
    return;
  }

  if (request.method == 'POST' && request.uri.path == '/logout') {
    final token = _tokenFromRequest(request)!;
    _sessions.remove(token);
    await _json(request, HttpStatus.ok, {'message': 'Logged out'});
    return;
  }

  if (request.method == 'POST' && request.uri.path == '/orders') {
    final body = await _readJson(request);
    final items = body['items'];
    final total = body['total'];
    if (items is! List || items.isEmpty || total is! num || total < 0) {
      await _json(request, HttpStatus.badRequest, {
        'message': 'Valid order items and total are required.',
      });
      return;
    }

    final token = _tokenFromRequest(request)!;
    final session = _sessions[token]!;
    final orderId = _database.createOrder(
      session.userId,
      items,
      total.toDouble(),
    );
    stdout.writeln('Accepted order $orderId: ${jsonEncode(body)}');
    await _json(request, HttpStatus.created, {
      'message': 'Order confirmed',
      'orderId': orderId,
    });
    return;
  }

  await _json(request, HttpStatus.notFound, {'message': 'Route not found'});
}

Future<void> _adminDatabase(HttpRequest request) async {
  await _json(request, HttpStatus.ok, _database.getAdminData());
}

Future<void> _deleteOrder(HttpRequest request, int orderId) async {
  if (!_database.deleteOrder(orderId)) {
    await _json(request, HttpStatus.notFound, {'message': 'Order not found.'});
    return;
  }
  await _json(request, HttpStatus.ok, {'message': 'Order deleted'});
}

String? _tokenFromRequest(HttpRequest request) {
  final authorization = request.headers.value(HttpHeaders.authorizationHeader);
  return authorization?.startsWith('Bearer ') == true
      ? authorization!.substring(7)
      : null;
}

Future<Map<String, dynamic>> _readJson(HttpRequest request) async {
  try {
    final text = await utf8.decoder.bind(request).join();
    final decoded = jsonDecode(text);
    return decoded is Map<String, dynamic> ? decoded : {};
  } on FormatException {
    return {};
  }
}

Future<void> _json(
  HttpRequest request,
  int statusCode,
  Map<String, dynamic> body,
) async {
  request.response
    ..statusCode = statusCode
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(body));
  await request.response.close();
}
