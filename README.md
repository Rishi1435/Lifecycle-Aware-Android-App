# Lifecycle Master - Advanced Android Lifecycle & Process App

A robust Flutter and Android native application designed to master and monitor application lifecycle states, configuration changes, foreground service uptime, exact alarms scheduling, WorkManager background tasks, and full data persistence across process death.

## Demo Video

Watch the demo video: [https://youtu.be/Q6KqNfJtNas](https://youtu.be/Q6KqNfJtNas)

## Features

1. **Dashboard UI**: A premium glassmorphic dashboard showcasing live app states, last pause times, cumulative configuration changes, and foreground service uptime.
2. **Interactive State Persistence Form**: Text input and toggle switch states are persisted in real-time to SQLite database and periodic JSON snapshots.
3. **Foreground Service**: Track cumulative app uptime in seconds, updating an ongoing status notification.
4. **WorkManager Tasks**: Schedules periodic tasks (`syncDataTask`, `cleanupTask`, `healthCheckTask`) and records stats to a JSON file.
5. **Exact Alarms**: Scheduling exact future alarms that wake up a native receiver, trigger user notifications, and update logs.
6. **Log Event Timeline**: Viewable scrollable log timeline showing real-time logs loaded directly from the system log file.

---

## Directory & File Structure

```text
lib/
├── database/
│   └── state_database.dart         # SQLite DB app.db (app_state table)
├── managers/
│   ├── lifecycle_manager.dart      # Flutter WidgetsBindingObserver handler
│   └── state_recovery_manager.dart # Periodically saves/restores state_snapshot.json
├── services/
│   └── alarm_service.dart          # Platform Channel interface for scheduling exact alarms
├── utils/
│   └── configuration_handler.dart  # Tracks theme, orientation, locale, and font changes
├── workers/
│   └── background_workers.dart     # WorkManager callback dispatcher & periodic task scheduler
└── main.dart                       # Dashboard UI, observer registration, and startup recovery
```

---

## Technical Specifications & Schemas

### 1. SQLite State Persistence (`state_database.dart`)
- **Database**: `app.db`
- **Table**: `app_state`
- **Schema**:
  - `id` (INTEGER PRIMARY KEY AUTOINCREMENT)
  - `state_key` (TEXT NOT NULL UNIQUE)
  - `state_value` (TEXT NOT NULL)
  - `last_updated` (INTEGER NOT NULL - Unix timestamp)

### 2. WorkManager Task Log (`app_data/worker_executions.json`)
Tracks background worker executions:
```json
{
  "executions": [
    {
      "taskName": "syncDataTask",
      "timestamp": "2026-05-23T06:40:00.000Z",
      "success": true,
      "duration_ms": 1050
    }
  ]
}
```

### 3. Config Changes Log (`app_data/config_changes.json`)
Tracks orientation, theme, locale, and font changes:
```json
{
  "changes": [
    {
      "type": "orientation",
      "oldValue": "Orientation.portrait",
      "newValue": "Orientation.landscape",
      "timestamp": "2026-05-23T06:42:00.000Z"
    }
  ]
}
```

### 4. Scheduled Alarms Log (`app_data/scheduled_alarms.json`)
Tracks scheduled and triggered exact alarms:
```json
{
  "alarms": [
    {
      "id": "alarm_1",
      "scheduledTime": "2026-05-23T06:45:00.000Z",
      "triggered": true,
      "createdAt": "2026-05-23T06:44:50.000Z"
    }
  ]
}
```

### 5. App State Recovery Snapshot (`app_data/state_snapshot.json`)
Persists session variables to ensure process death recovery:
```json
{
  "navigationStack": ["Dashboard"],
  "formData": {
    "textInput": "Hello Lifecycle",
    "switchState": true
  },
  "scrollPositions": {
    "timelineScrollOffset": 150.0
  }
}
```

### 6. Event Log File (`app_data/lifecycle_events.log`)
Tracks major system events as they happen:
`[ISO8601_timestamp] [event_type] [additional_metadata_json]`

---

## Setup & Running Instructions

### Local Flutter Setup
1. Open a terminal and run `flutter pub get` to download dependencies.
2. Ensure you have an active Android emulator or device connected (`flutter emulators`).
3. Run the application:
   ```bash
   flutter run
   ```

### Containerized Static Analysis
To run static analysis in a container, use Docker Compose:
```bash
docker-compose up analyzer
```

---

## Verification & Testing

### Automated Integration Tests
Runs the UI integration test suite validating state retention on rotation:
```bash
flutter test integration_test/lifecycle_test.dart
```

### Manual Testing
1. **Rotate Screen**: Enter text, scroll the timeline list, and rotate the emulator screen. Observe that text and scroll positions are retained. Check `app_data/config_changes.json` for orientation update records.
2. **Foreground Service**: Press **Start Service** on the UI. The app uptime in seconds will display on the dashboard and update a persistent notification.
3. **Exact Alarms**: Enter an Alarm ID, select a delay (e.g., 10 seconds), and click **Schedule**. After the time passes, an alarm notification will show, and status updates to `triggered: true` in `app_data/scheduled_alarms.json`.
