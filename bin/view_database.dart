import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

import 'database.dart';

void main() {
  final file = File(databasePath);
  if (!file.existsSync()) {
    stderr.writeln(
      'Database not found at ${file.absolute.path}. Start the API first.',
    );
    exitCode = 1;
    return;
  }

  final database = sqlite3.open(file.path, mode: OpenMode.readOnly);
  try {
    stdout.writeln('USERS');
    final users = database.select(
      'SELECT id, email, role, created_at FROM users ORDER BY id',
    );
    if (users.isEmpty) stdout.writeln('  No users');
    for (final user in users) {
      stdout.writeln(
        '  #${user['id']}  ${user['email']}  '
        '[${user['role']}]  ${user['created_at']}',
      );
    }

    stdout.writeln('\nORDERS');
    final orders = database.select('''
      SELECT orders.id, users.email, orders.total, orders.created_at
      FROM orders
      JOIN users ON users.id = orders.user_id
      ORDER BY orders.id
    ''');
    if (orders.isEmpty) stdout.writeln('  No orders');
    for (final order in orders) {
      stdout.writeln(
        '  #${order['id']}  ${order['email']}  '
        'RM ${(order['total'] as num).toStringAsFixed(2)}  '
        '${order['created_at']}',
      );
      final items = database.select(
        '''
          SELECT name, category, unit_price, quantity
          FROM order_items WHERE order_id = ? ORDER BY id
        ''',
        [order['id']],
      );
      for (final item in items) {
        stdout.writeln(
          '      ${item['quantity']} x ${item['name']} (${item['category']}) '
          '@ RM ${(item['unit_price'] as num).toStringAsFixed(2)}',
        );
      }
    }
  } finally {
    database.close();
  }
}
