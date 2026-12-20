# Contacts Manager 📱

A Flutter-based Contacts Manager application built with Clean Architecture and MVVM. The application follows an offline-first approach using SQLite for local data storage and DummyJSON API for remote data synchronization.

## 🚀 Features

- **Contact Management:** Create, view, edit and delete contacts.
- **Offline-First:** Access and manage contacts without an internet connection.
- **Local Database:** SQLite using sqflite.
- **Search:** Search contacts by name and email.
- **Pagination:** Load contacts incrementally.
- **API Integration:** Fetch remote contacts using DummyJSON API.
- **Background Synchronization:** Synchronize pending local changes when internet connectivity returns.
- **Sync Status:** Track Synced, Pending and Failed operations.
- **Retry Mechanism:** Retry failed synchronization operations with exponential backoff.
- **Search History:** Maintain and clear recent searches.
- **Dialer:** Numeric keypad with contact lookup.

## 🛠️ Tech Stack

| Technology | Purpose |
|---|---|
| Flutter | Cross-platform UI |
| Dart | Programming language |
| Riverpod | State management |
| SQLite / sqflite | Local database |
| Dio | HTTP networking |
| GoRouter | Navigation |
| Connectivity Plus | Network connectivity |
| UUID | Local unique identifiers |
| DummyJSON | Remote API |

## 🏗️ Architecture

The application follows Clean Architecture with MVVM and Repository Pattern.

```text
lib/
├── core/
│   ├── common/
│   ├── constants/
│   ├── database/
│   ├── network/
│   ├── router/
│   ├── services/
│   ├── sync/
│   └── utils/
│
├── data/
│   ├── models/
│   ├── datasources/
│   │   ├── local/
│   │   └── remote/
│   └── repositories/
│
├── domain/
│   ├── entities/
│   ├── repositories/
│   └── usecases/
│
├── presentation/
│   ├── dialer/
│   ├── contacts/
│   └── providers/
│
└── main.dart
```

**Layer responsibilities:**

- Presentation: Screens, reusable widgets and ViewModels.
- Domain: Business entities, repository contracts and use cases.
- Data: Models, data sources and repository implementations.
- Core: Database, networking, routing and synchronization infrastructure.

## 💾 Offline-First Approach

SQLite is the single source of truth for the application.

The UI reads contact information from the local database rather than directly from the API.

When a user creates, edits or deletes a contact:

1. The change is saved locally.
2. A synchronization operation is added to the local sync queue.
3. The UI immediately reflects the local change.
4. When connectivity is available, the Sync Engine processes pending operations.
5. Successful operations are marked as Synced.
6. Failed operations remain in the queue and are retried.

## 🔄 Synchronization Strategy

The application uses a local synchronization queue to manage pending operations.

Supported operations:

- CREATE
- UPDATE
- DELETE

The Sync Engine processes operations sequentially and uses exponential backoff for failed requests.

### Conflict Handling

The local database takes priority for displaying contact information.

Local changes are preserved while synchronization is pending.

Deleted server-backed contacts use tombstones to prevent deleted records from reappearing during API refreshes.

## 🌐 API Integration

**API:** https://dummyjson.com/users

The application uses DummyJSON for:

- Fetching contacts.
- Paginated requests.
- Searching users.
- Fetching individual user details.
- Simulating create, update and delete operations.

**Important:** DummyJSON simulates mutation responses. Remote changes are not permanently stored by the API, so local SQLite remains responsible for preserving application changes.

## 🧪 Testing

Run the test suite:

```bash
flutter test
```

Run static analysis:

```bash
flutter analyze
```

Format the code:

```bash
dart format .
```

Testing should cover:

- Repository operations.
- Local database operations.
- Synchronization success and failure.
- Offline scenarios.
- Widget behavior.

## ⚙️ Installation and Setup

### Prerequisites

- Flutter SDK
- Dart SDK
- Android Studio or VS Code
- Android emulator or physical Android device

### Clone Repository

```bash
git clone YOUR_GITHUB_REPOSITORY_URL
```

### Open Project

```bash
cd contact_manager
```

### Install Dependencies

```bash
flutter pub get
```

### Run Application

```bash
flutter run
```

### Build Debug APK

```bash
flutter build apk --debug
```

APK output:

```text
build/app/outputs/flutter-apk/app-debug.apk
```

## 👨‍💻 Developer

**Flutter Developer**

Developed as part of the Meru Technosoft Flutter Developer Take-Home Assignment.

---

*Built with Flutter and Dart.*