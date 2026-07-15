import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';

const _passwordIterations = 100000;
const _derivedKeyLength = 32;
final _secureRandom = Random.secure();

String get databasePath =>
    Platform.environment['DB_PATH'] ?? 'data/campusbite.db';

class AuthenticatedUser {
  const AuthenticatedUser({required this.id, required this.role});

  final int id;
  final String role;
}

class AppDatabase {
  AppDatabase._(this._database);

  final Database _database;

  static AppDatabase open() {
    final file = File(databasePath);
    file.parent.createSync(recursive: true);
    final database = sqlite3.open(file.path);
    final appDatabase = AppDatabase._(database);
    appDatabase._createTables();
    appDatabase._seedSystemUsers();
    return appDatabase;
  }

  void _createTables() {
    _database.execute('PRAGMA foreign_keys = ON');
    _database.execute('PRAGMA journal_mode = WAL');
    _database.execute('''
      CREATE TABLE IF NOT EXISTS users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        email TEXT NOT NULL COLLATE NOCASE UNIQUE,
        password_hash TEXT NOT NULL,
        password_salt TEXT NOT NULL,
        role TEXT NOT NULL DEFAULT 'student',
        created_at TEXT NOT NULL
      )
    ''');
    final userColumns = _database.select('PRAGMA table_info(users)');
    final hasRole = userColumns.any((column) => column['name'] == 'role');
    if (!hasRole) {
      _database.execute(
        "ALTER TABLE users ADD COLUMN role TEXT NOT NULL DEFAULT 'student'",
      );
    }
    _database.execute('''
      CREATE TABLE IF NOT EXISTS orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        total REAL NOT NULL,
        created_at TEXT NOT NULL,
        FOREIGN KEY (user_id) REFERENCES users(id)
      )
    ''');
    _database.execute('''
      CREATE TABLE IF NOT EXISTS order_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        order_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        category TEXT NOT NULL,
        unit_price REAL NOT NULL,
        quantity INTEGER NOT NULL,
        FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE
      )
    ''');
  }

  void _seedSystemUsers() {
    final studentEmail =
        Platform.environment['APP_EMAIL'] ?? 'student@gmail.com';
    final studentPassword = Platform.environment['APP_PASSWORD'] ?? '123456';
    if (findUserId(studentEmail) == null) {
      createUser(studentEmail, studentPassword);
    }

    final adminEmail =
        Platform.environment['ADMIN_EMAIL'] ?? 'admin@campusbite.local';
    final adminPassword = Platform.environment['ADMIN_PASSWORD'] ?? 'Admin123';
    final existingAdminId = findUserId(adminEmail);
    if (existingAdminId == null) {
      createUser(adminEmail, adminPassword, role: 'admin');
    } else {
      _database.execute('UPDATE users SET role = ? WHERE id = ?', [
        'admin',
        existingAdminId,
      ]);
    }
  }

  int? findUserId(String email) {
    final rows = _database.select(
      'SELECT id FROM users WHERE email = ? COLLATE NOCASE LIMIT 1',
      [email.trim()],
    );
    return rows.isEmpty ? null : rows.first['id'] as int;
  }

  int? createUser(String email, String password, {String role = 'student'}) {
    final normalizedEmail = email.trim().toLowerCase();
    if (findUserId(normalizedEmail) != null) return null;

    final salt = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
    final hash = _derivePassword(password, salt);
    _database.execute(
      '''
        INSERT INTO users
          (email, password_hash, password_salt, role, created_at)
        VALUES (?, ?, ?, ?, ?)
      ''',
      [
        normalizedEmail,
        base64Encode(hash),
        base64Encode(salt),
        role,
        DateTime.now().toUtc().toIso8601String(),
      ],
    );
    return _database.lastInsertRowId;
  }

  AuthenticatedUser? authenticate(String email, String password) {
    final rows = _database.select(
      '''
        SELECT id, password_hash, password_salt, role
        FROM users
        WHERE email = ? COLLATE NOCASE
        LIMIT 1
      ''',
      [email.trim()],
    );
    if (rows.isEmpty) return null;

    final row = rows.first;
    final salt = base64Decode(row['password_salt'] as String);
    final expected = base64Decode(row['password_hash'] as String);
    final actual = _derivePassword(password, salt);
    if (!_constantTimeEquals(expected, actual)) return null;
    return AuthenticatedUser(id: row['id'] as int, role: row['role'] as String);
  }

  Map<String, dynamic> getAdminData() {
    final users = _database
        .select('''
      SELECT
        users.id,
        users.email,
        users.role,
        users.created_at,
        COUNT(orders.id) AS order_count
      FROM users
      LEFT JOIN orders ON orders.user_id = users.id
      GROUP BY users.id
      ORDER BY users.id
    ''')
        .map((row) {
          return {
            'id': row['id'],
            'email': row['email'],
            'role': row['role'],
            'createdAt': row['created_at'],
            'orderCount': row['order_count'],
          };
        })
        .toList();

    final orders = _database
        .select('''
      SELECT orders.id, users.email, orders.total, orders.created_at
      FROM orders
      JOIN users ON users.id = orders.user_id
      ORDER BY orders.id DESC
    ''')
        .map((row) {
          final orderId = row['id'] as int;
          final items = _database
              .select(
                '''
              SELECT name, category, unit_price, quantity
              FROM order_items
              WHERE order_id = ?
              ORDER BY id
            ''',
                [orderId],
              )
              .map((item) {
                return {
                  'name': item['name'],
                  'category': item['category'],
                  'unitPrice': item['unit_price'],
                  'quantity': item['quantity'],
                };
              })
              .toList();

          return {
            'id': orderId,
            'email': row['email'],
            'total': row['total'],
            'createdAt': row['created_at'],
            'items': items,
          };
        })
        .toList();

    return {'users': users, 'orders': orders};
  }

  bool deleteOrder(int orderId) {
    _database.execute('DELETE FROM orders WHERE id = ?', [orderId]);
    final changes = _database.select('SELECT changes() AS count');
    return (changes.first['count'] as int) > 0;
  }

  int createOrder(int userId, List<dynamic> rawItems, double total) {
    _database.execute('BEGIN IMMEDIATE');
    try {
      _database.execute(
        'INSERT INTO orders (user_id, total, created_at) VALUES (?, ?, ?)',
        [userId, total, DateTime.now().toUtc().toIso8601String()],
      );
      final orderId = _database.lastInsertRowId;

      for (final rawItem in rawItems) {
        if (rawItem is! Map) continue;
        final quantity = rawItem['quantity'];
        final priceText = rawItem['price']?.toString() ?? '';
        final unitPrice =
            double.tryParse(priceText.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
        _database.execute(
          '''
            INSERT INTO order_items
              (order_id, name, category, unit_price, quantity)
            VALUES (?, ?, ?, ?, ?)
          ''',
          [
            orderId,
            rawItem['name']?.toString() ?? 'Unknown item',
            rawItem['category']?.toString() ?? 'Unknown',
            unitPrice,
            quantity is int ? quantity : 1,
          ],
        );
      }

      _database.execute('COMMIT');
      return orderId;
    } catch (_) {
      _database.execute('ROLLBACK');
      rethrow;
    }
  }

  void close() => _database.close();
}

List<int> _derivePassword(String password, List<int> salt) {
  final hmac = Hmac(sha256, utf8.encode(password));
  var value = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
  final result = List<int>.from(value);

  for (var iteration = 1; iteration < _passwordIterations; iteration++) {
    value = hmac.convert(value).bytes;
    for (var index = 0; index < _derivedKeyLength; index++) {
      result[index] ^= value[index];
    }
  }
  return result;
}

bool _constantTimeEquals(List<int> first, List<int> second) {
  if (first.length != second.length) return false;
  var difference = 0;
  for (var index = 0; index < first.length; index++) {
    difference |= first[index] ^ second[index];
  }
  return difference == 0;
}
