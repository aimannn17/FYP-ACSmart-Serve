# AC SMART SERVE – Admin app

The admin desktop / web app of AC SMART SERVE (Flutter + Firebase).

## Needs the user repository next to it

This app uses the shared package `ac_shared` from the user / phone app
repository, by relative path (`../../ac_smartserve2(user ui)/ac_shared` in
`pubspec.yaml`). Clone both like this:

    Desktop\
      AC SMART SERVE\ac_smartserve        <- this repository (admin)
      ac_smartserve2(user ui)\            <- the user repository (ac_shared + phone app)

Then:

    flutter pub get
    flutter run -d windows

## Folders

- `lib/app` – app start, login, admin check, sidebar shell
- `lib/modules` – one folder per sidebar item (dashboard, service_requests,
  customers, technicians, service_reports, iot_monitoring, subscriptions,
  payments, notifications, settings)
- `lib/shared` – helpers used by several modules
- `firestore.rules`, `functions/` (ToyyibPay payment server), `esp32/` (AC firmware)

## Private values (not in this repository)

- `esp32/<sketch>/secrets.h` – Wi-Fi, Firebase API key and device login.
  Copy `secrets.example.h` to `secrets.h` and fill it in.
- ToyyibPay keys – Firebase secrets (`firebase functions:secrets:set`), see
  `PAYMENT_SETUP.md` and `functions/env.example.txt`.
