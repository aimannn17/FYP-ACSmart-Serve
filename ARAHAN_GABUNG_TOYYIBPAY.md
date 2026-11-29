# AC Smart Serve: Customer UI + Technician UI + ToyyibPay Sandbox (Single ZIP)

This ZIP file contains the complete `ac_smartserve` app (customer and technician UI in one app), the `ac_shared` package, and the ToyyibPay sandbox demo.

## UI Changes (16 Nov)

### Technician

- Notifications were removed from the sidebar, and the notification bell was also removed from the top bar.
- Notifications and Language sections were removed from Settings. The technician app now uses English only.
- Quick links are now limited to three: Scheduling, My Jobs, and Payments.
- The "Waiting for my answer" card was removed from the dashboard.
- The Scheduling page is no longer empty. It now includes:
  - **This week**: A 7-day view showing the number of tasks for each day.
  - **Today / Upcoming / Not yet confirmed**: These sections are always displayed.
  - **Recently completed**: A new section showing the last 3 completed tasks.

### Customer

- The Notifications section was removed from the dashboard (Home).
- The top-right ⋮ menu now contains only two options: Profile and Settings, and History. Logout remains at the bottom.
- The History timeline was removed from the request details page, below the rating section.

## Updates on 17 Nov (Based on ZIP v2)

- **Notification bell** was added back to the technician's top bar. It is not included in the sidebar.
- **Dark / Light mode** is now available in the top-right ⋮ menu for both customer and technician apps. The sun/moon button was removed from the top bar.
- **My rating** on the technician dashboard now opens the Customer Feedback page. Customer Feedback in Settings is still available.

## ToyyibPay Changes

### What Was Added

| File | Changes |
|---|---|
| `ac_smartserve/lib/features/customer/payments/toyyib_demo.dart` | New file. Connects directly to the ToyyibPay sandbox and saves payment records in the Firestore `payments` collection. |
| `ac_smartserve/lib/features/customer/payments/payment_webview.dart` | New file. Opens the ToyyibPay page inside the app and closes automatically after Success or Failed. |
| `ac_smartserve/lib/features/customer/payments/payment_flow.dart` | Includes the same 5 changes as before. Uses the demo and WebView, and checks the payment status when the user returns. |
| `ac_smartserve/pubspec.yaml` | Added `webview_flutter`. |
| `ac_smartserve/test/toyyib_demo_test.dart` | Test file for the demo. |
| `ac_smartserve/.gitignore` | Added `toyyib.json` to prevent the keys from being uploaded to GitHub. |

**Firestore rules do not need to be changed.** The demo rules published yesterday are still valid.

## Installation Guide

1. Close VS Code. Open Task Manager and end all **OpenJDK Platform binary / Java** tasks.

2. Make a backup of the old folder first. Rename:

   `C:\dev\ac-smartserve-user`

   to:

   `C:\dev\ac-smartserve-user_LAMA`

3. Create a new folder named `C:\dev\ac-smartserve-user`, then extract this ZIP file into it.

   Make sure the following folders exist:

   ```text
   C:\dev\ac-smartserve-user\ac_shared
   C:\dev\ac-smartserve-user\ac_smartserve
   ```

4. **Copy `toyyib.json`** from:

   `C:\dev\ac-smartserve-user_LAMA\ac_smartserve\`

   to:

   `C:\dev\ac-smartserve-user\ac_smartserve\`

   This file is not included in the ZIP because it contains your keys.

5. Open PowerShell and run:

   ```powershell
   cd C:\dev\ac-smartserve-user\ac_smartserve
   flutter pub get
   flutter run -d 3d618e80 --dart-define-from-file=toyyib.json
   ```

## Testing

- **Customer:** Subscription → Pay → Complete the payment in the app → Success → The app shows **Payment Successful**.
- **Technician:** Log in as a technician → Open the Payments page → The payment appears and is marked as Test payment.
- **Service:** The technician completes the job → Customer opens Final quotation → Pay → Success.
- **Failed payment:** Press Failed in the bank simulator → The payment status becomes Failed, and the customer can try again.

The `_LAMA` folder can be deleted after everything is working correctly.
