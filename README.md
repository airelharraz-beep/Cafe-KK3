# CampusBite

CampusBite is a Flutter cafe pre-order application with a small Dart API and
SQLite database for local-network development. Users can register or log in,
and authentication middleware protects order submission and logout.

## Run on the local network

1. Connect the development computer and phone to the same Wi-Fi network.
2. Start the API from the project root:

   ```powershell
   dart run bin/server.dart
   ```

3. Find the computer's IPv4 address with `ipconfig` (for example,
   `192.168.1.25`). Allow TCP port `8080` through the computer firewall if
   prompted.
4. Run the Flutter app on a physical phone, replacing the example address:

   ```powershell
   flutter run --dart-define=API_BASE_URL=http://192.168.1.25:8080
   ```

For an Android emulator, the default `http://10.0.2.2:8080` already points to
the development computer, so plain `flutter run` is enough.

The demonstration login is `student@gmail.com` / `123456`. It is inserted into
SQLite the first time the API starts. Its initial credentials can be changed
without editing source code:

```powershell
$env:APP_EMAIL='another@example.com'
$env:APP_PASSWORD='choose-a-strong-password'
dart run bin/server.dart
```

The demonstration administrator login is
`admin@campusbite.local` / `Admin123`. Admin login opens a read-only database
dashboard inside the mobile app. The server independently verifies the admin
role before returning users or orders. Override the initial admin credentials
with the `ADMIN_EMAIL` and `ADMIN_PASSWORD` environment variables.

New users can select **Register** on the login page. Passwords are saved as
salted PBKDF2 hashes rather than plain text. Users, orders, and order items are
stored in `data/campusbite.db`.

To inspect the saved data from the project root, run:

```powershell
dart run bin/view_database.dart
```

You can also open `data/campusbite.db` with DB Browser for SQLite. The API binds
to `0.0.0.0`, exposes `GET /health`, `POST /login`, and `POST /register`
publicly, and protects `POST /orders` and `POST /logout` with bearer-token
middleware. Plain HTTP and Android cleartext traffic are enabled only for local
development; use HTTPS and appropriate production hardening before deployment.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
