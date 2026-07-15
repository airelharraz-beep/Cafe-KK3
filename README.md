# CampusBite Pre-Order System

CampusBite is a Flutter-based campus cafe pre-ordering system. It provides
student registration and ordering, secure server-side authentication, SQLite
data persistence, and a role-protected administration dashboard.

## Features

- Student registration and login
- Salted PBKDF2 password hashing
- Eight-hour bearer-token sessions
- Authentication and admin-authorization middleware
- Food categories, menus, quantities, and cart totals
- Persistent users, orders, and order items in SQLite
- Admin dashboard for viewing users and confirmed orders
- Admin-only order deletion with confirmation
- Local-network access from a physical Android device

## Technology Stack

- **Mobile application:** Flutter and Dart
- **API server:** Dart `HttpServer`
- **Database:** SQLite
- **Networking:** HTTP JSON API
- **Authentication:** Bearer tokens and role-based authorization

## Architecture

```mermaid
flowchart LR
    A[Flutter Mobile App] -->|HTTP JSON| B[Dart API Server]
    B --> C[Authentication Middleware]
    C --> D[Role Authorization]
    B --> E[(SQLite Database)]
```

The Flutter application never accesses SQLite directly. All data operations
pass through the API, where middleware validates the session token and, for
administrative operations, the user's role.

## Project Structure

```text
lib/
  main.dart             Flutter screens, navigation, cart, and admin UI
  api_service.dart      HTTP client and bearer-token session handling
bin/
  server.dart           API routes and authentication middleware
  database.dart         SQLite schema, password hashing, and queries
  view_database.dart    Command-line database viewer
android/                Android platform configuration
web/                    Flutter web platform files
data/                   Runtime SQLite database (ignored by Git)
```

## Prerequisites

- Flutter SDK with a compatible Dart SDK
- Android Studio or Android SDK tools
- An Android device with USB debugging enabled, or an Android emulator
- A computer and physical phone connected to the same local network

Verify the development environment:

```powershell
flutter doctor
flutter devices
```

## Installation

Clone the repository and install dependencies:

```powershell
git clone https://github.com/jubz33/campusbite-preorder-system.git
cd campusbite-preorder-system
flutter pub get
```

## Running the API Server

From the project root, start the API:

```powershell
dart run bin/server.dart
```

The server will:

- Listen on `0.0.0.0:8080`
- Create `data/campusbite.db` when needed
- Create or migrate the required tables
- Seed the demonstration student and administrator accounts

Keep this terminal running while using the mobile application.

## Running on a Physical Android Device

1. Enable **Developer options** and **USB debugging** on the phone.
2. Connect the phone by USB and approve the debugging prompt.
3. Find the computer's Wi-Fi IPv4 address:

   ```powershell
   ipconfig
   ```

4. Run the application, replacing the placeholders:

   ```powershell
   flutter run -d <DEVICE_ID> --dart-define=API_BASE_URL=http://<COMPUTER_IP>:8080
   ```

Example:

```powershell
flutter run -d R5CW41XHELP --dart-define=API_BASE_URL=http://192.168.1.25:8080
```

Allow Dart through Windows Firewall if prompted. The phone and computer must be
on the same Wi-Fi network.

### Android Emulator

The default API URL is `http://10.0.2.2:8080`, which points from the Android
emulator to the development computer:

```powershell
flutter run
```

## Demonstration Accounts

| Role | Email | Password |
| --- | --- | --- |
| Student | `student@gmail.com` | `123456` |
| Administrator | `admin@campusbite.local` | `Admin123` |

New registrations always receive the `student` role. Administrator credentials
can be changed through environment variables before the database is created.

```powershell
$env:ADMIN_EMAIL='admin@example.com'
$env:ADMIN_PASSWORD='choose-a-strong-password'
dart run bin/server.dart
```

The equivalent student variables are `APP_EMAIL` and `APP_PASSWORD`. The server
port can be changed with `PORT`, and the SQLite location with `DB_PATH`.

## Application Workflow

### Student

1. Register or log in.
2. Select a food category and menu item.
3. Choose a quantity and add the item to the order.
4. Review the total in the order summary.
5. Confirm the order to save it to SQLite.

### Administrator

1. Log in with an administrator account.
2. View registered users, roles, order counts, and confirmed orders.
3. Expand an order to inspect its items.
4. Delete an order when required. Related order items are deleted automatically.

## API Endpoints

| Method | Endpoint | Access | Purpose |
| --- | --- | --- | --- |
| `GET` | `/health` | Public | Check server availability |
| `POST` | `/register` | Public | Create a student account |
| `POST` | `/login` | Public | Authenticate and issue a token |
| `POST` | `/logout` | Authenticated | Revoke the current token |
| `POST` | `/orders` | Authenticated | Save a confirmed order |
| `GET` | `/admin/database` | Administrator | Retrieve sanitized users and orders |
| `DELETE` | `/admin/orders/{id}` | Administrator | Delete an order and its items |

Protected requests use the following header:

```text
Authorization: Bearer <token>
```

## Database

SQLite stores three main tables:

- `users` - account email, password hash, password salt, role, and creation time
- `orders` - user, total, and confirmation time
- `order_items` - food name, category, unit price, and quantity

To inspect the database from the command line, stop the API server first and
run:

```powershell
dart run bin/view_database.dart
```

Alternatively, open `data/campusbite.db` with DB Browser for SQLite while the
server is running. Password hashes and salts are intentionally excluded from the
admin API and command-line viewer.

## Validation

Run static analysis:

```powershell
flutter analyze
```

Build an Android debug APK:

```powershell
flutter build apk --debug
```

The resulting APK is written to:

```text
build/app/outputs/flutter-apk/app-debug.apk
```

## Security Notes

This project is configured for local-network development. Plain HTTP and
Android cleartext traffic are enabled to simplify testing on a trusted network.
Before deploying publicly, use HTTPS, persistent or centrally managed sessions,
rate limiting, production secrets, database backups, and appropriate monitoring.
