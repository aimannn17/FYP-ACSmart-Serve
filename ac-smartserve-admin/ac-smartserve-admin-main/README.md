
# AC SMART SERVE – Admin App

The admin desktop and web application for AC SMART SERVE, built with Flutter and Firebase.

## Required User App Repository

This app uses the shared package `ac_shared` from the user app repository. The package is linked through a relative path in `pubspec.yaml`:

`../../ac_smartserve2(user ui)/ac_shared`

Clone both repositories using the following folder structure:

```text
Desktop/
├── AC SMART SERVE/
│   └── ac_smartserve/          # Admin repository
└── ac_smartserve2(user ui)/    # User repository
    ├── ac_shared/
    └── ...
```

After cloning both repositories, run:

```bash
flutter pub get
flutter run -d windows
```

## Project Structure

- `lib/app` – Handles app startup, login, admin access checks, and the sidebar layout.
- `lib/modules` – Contains one folder for each sidebar module:
  - Dashboard
  - Service Requests
  - Customers
  - Technicians
  - Service Reports
  - IoT Monitoring
  - Subscriptions
  - Payments
  - Notifications
  - Settings
- `lib/shared` – Contains helper functions and components used by multiple modules.
- `firestore.rules` – Contains Firestore security rules.
- `functions/` – Contains the ToyyibPay payment server.
- `esp32/` – Contains the AC firmware.

## Private Configuration

The following private values are not included in this repository.

### ESP32 Configuration

The file `esp32/<sketch>/secrets.h` contains Wi-Fi details, the Firebase API key, and device login information.

1. Copy `secrets.example.h` and rename the copy to `secrets.h`.
2. Add the required configuration values.

### ToyyibPay Configuration

ToyyibPay keys are stored as Firebase secrets using:

```bash
firebase functions:secrets:set
```

For more information, refer to `PAYMENT_SETUP.md` and `functions/env.example.txt`.
