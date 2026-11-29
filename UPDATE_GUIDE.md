# AC SMART SERVE – Full system update guide

This update touches all three apps (admin, customer, technician).
Read this once from top to bottom, then follow **Part 3** step by step.

> **New (17 Oct 2026):** the AC Care update has its own guide, `AC_CARE_GUIDE.md` (same folder). Do its steps after this one. The test numbers below are from the earlier update; the new numbers are in `AC_CARE_GUIDE.md`.

---

## Part 1 – What was done (and what was NOT)

| # | Feature | Status |
|---|---|---|
| 1 | Same blue glass design + light/dark mode in customer and technician screens, role menus | ✅ Done |
| 2 | IoT control on `airConditioners` (owner check, validation, desired vs confirmed, pending/success/failed, live admin view) | ✅ Done in **Simulated** mode. ❌ No real AC is controlled – needs hardware, see `ac_shared/IOT_SETUP.md` |
| 3 | Friendly request numbers `SR-1042` (transaction counter, never changes, shown in all 3 apps, old requests migrated by a button) | ✅ Done |
| 4 | Customer cancel (optional reason), technician reject (required reason), technician delay (reason + new ETA), history kept, notifications | ✅ Done |
| 5 | Technician approval (pending → approved/rejected with reason), enforced by security rules | ✅ Done |
| 6 | Real Settings for every role (profile, password with re-login, notification preferences, dark mode, availability, skills, areas, service categories, users & roles, system info) | ✅ Done |
| 7 | Ratings and feedback (completed jobs only, owner only, one per job, editable, technician + admin views with averages) | ✅ Done |
| 8 | In-app notifications (badge, mark read, mark all read, dismiss, open request, empty state, no duplicates) | ✅ Done. ❌ Phone **push** notifications are not set up (no FCM in your project) – see `ac_shared/NOTIFICATIONS_AND_FCM.md` |
| 9 | Preferred date **and** time at booking (no past times, local time zone), confirmed separately by admin or technician, customer notified | ✅ Done |
| 10 | ToyyibPay payment for AC Care plans (server checks the payment, then switches the plan on) | ✅ Code done and tested with a fake ToyyibPay. ❌ Not live until you do the steps in `AC SMART SERVE\ac_smartserve\PAYMENT_SETUP.md` (ToyyibPay sandbox account + Blaze plan + deploy) |
| 11 | **Forgot password?** on the login screen (Firebase sends a reset e-mail) | ✅ Done |
| 12 | Real automatic tests instead of the old counter test | ✅ Done – 76 tests in `ac_shared`, 32 in the phone app, 3 in the admin app |
| 13 | **Chat** between customer and technician for each job (only while the job is Assigned or In Progress; read-only history after) | ✅ Done, protected by the security rules |
| 14 | **Bahasa Melayu** in the phone app (Settings → Language) | ✅ Done for every screen. Some saved texts stay English, see Part 5 |
| 15 | **Maintenance reminders**: dashboard card + one notification 7 days before the next service is due | ✅ Done (pops up on the phone too, see row 16) |
| 16 | **Phone pop-ups** for new notifications (Android), using `flutter_local_notifications` | ✅ Done while the app is open or in the background. ❌ Nothing arrives after the app is swiped closed – that needs FCM + Blaze, see `ac_shared/NOTIFICATIONS_AND_FCM.md` |
| 17 | **Service location**: address in parts (house no., street, area, postcode, city, state) at sign-up, in Settings and at booking; **Use my current location** (GPS) and **Choose on map** (OpenStreetMap); shown to the technician and the admin with **Open in Google Maps**; the customer can change a booking's address until the work starts | ✅ Done – see `LOCATION_AND_PHOTOS.md` |
| 18 | **Before / After Service photos** in the technician's report (camera or gallery, preview, upload progress), required before the report can be submitted, shown side by side to the customer, the technician and the admin (tap to enlarge) | ✅ Done – saved in Firestore (free Spark plan), see `LOCATION_AND_PHOTOS.md` |
| 19 | **AC Care update** (Oct 2026): Basic / Standard / Premium plans with working benefits, final quotation + payment after the job, technician **Complete / Incomplete Service**, return visits, new admin dashboard cards, Back / Home / ⋮ navigation | ✅ Done – read **`AC_CARE_GUIDE.md`** first (setup steps, test list A–G, full report). Online payment still needs Blaze, see `PAYMENT_SETUP.md` |

**How it was checked**
- `flutter analyze`: shared package and phone app → *No issues found*. Admin app → 0 errors, 0 warnings, only the 20 old "info" lines from the old unused files.
- Security rules: **187 automatic tests pass** on the Firebase emulator (`firestore_rules_test` folder in the admin project), including 17 for chat and 71 for the service location and Before / After photos (one of them a whole job from sign-up to the customer opening the report).
- `flutter test`: **76 pass** in `ac_shared`, **32 pass** in the phone app, **3 pass** in the admin app. One phone-app test checks that every text in `tr('...')` has a Malay translation, so a missing one is caught.
- Service location and photos were also run end to end in a browser against a test database (16 steps: sign-up with address → booking → change address → assign → photos → submit report → customer, admin and technician views → log in again). Details in `LOCATION_AND_PHOTOS.md`.
- **Not checked yet:** the apps have not been clicked through on a real phone/PC against your Firebase project. Please do the test list in Part 4 and tell me anything that looks wrong.

---

## Part 2 – How the code is organised now

```
Desktop
├── AC SMART SERVE\ac_smartserve          ← ADMIN app (Windows)
│     ├── firestore.rules                  ← NEW rules (paste into Firebase)
│     ├── firestore_rules_test\            ← optional rules tests
│     └── lib\admin\*.dart                 ← each admin page in its own file
└── ac_smartserve2(user ui)
      ├── ac_shared\                       ← NEW shared package (both apps use it)
      │     ├── DATA_MODEL.md              ← every Firestore field explained
      │     ├── IOT_SETUP.md               ← what real IoT still needs
      │     ├── NOTIFICATIONS_AND_FCM.md   ← how to add push later
      │     └── lib\src\ theme, widgets, models, services
      └── ac_smartserve\                   ← CUSTOMER + TECHNICIAN app
            └── lib\screens\customer\…, technician\…
```

**Why a shared package?** Before, the admin app and the phone app each had
their own way of changing a request. Now every action (book, assign, accept,
reject, delay, confirm, cancel, complete, rate, notify) lives ONCE in
`ac_shared/lib/src/services/`. All three apps call the same code, so they can
never disagree. Each action runs in a Firestore **transaction**: it reads the
latest data, checks the action is still allowed, writes the change + a history
line + the notifications together, all or nothing.

**pubspec.yaml changes** (no new packages from the internet):
- admin: `ac_shared: path: "../../ac_smartserve2(user ui)/ac_shared"`
- phone app: `ac_shared: path: ../ac_shared`
- `ac_shared` itself uses `cloud_firestore`, `firebase_auth`, `shared_preferences` (already used by the admin app).
- phone app (payment): `cloud_functions`, `url_launcher`.
- phone app (Malay): `flutter_localizations` – part of Flutter itself, nothing downloaded. It makes the date picker and buttons like "OK/Cancel" Malay too.
- phone app (pop-ups): `flutter_local_notifications`. It needs one Android setting, already added in `android/app/build.gradle.kts` ("desugaring"), plus the white snowflake icon `android/app/src/main/res/drawable/ic_notification.xml`.
- `ac_shared` (tests only): `flutter_test` – also part of Flutter.
- phone app (service location): `geolocator` (GPS + permission), `flutter_map` + `latlong2` (the OpenStreetMap map), `http` (turns the map pin into an address). `path_provider_android` / `path_provider_foundation` are only given a version limit: their newest versions break the Android build on Windows when a folder name has a space (`'C:\Users\End' is not recognized`). Android needs the 2 location lines added to `android/app/src/main/AndroidManifest.xml`.
- phone app (photos): `image` (makes photos smaller and removes their hidden GPS details), `shared_preferences` (remembers which photo the camera was opened for). `image_picker` was already there.
- `ac_shared` (address view): `url_launcher` – opens Google Maps.

---

## Part 3 – Steps to do on your PC (in this order)

### Step 1 – Get the packages
Open **Command Prompt**:
```
cd "C:\Users\End User\Desktop\ac_smartserve2(user ui)\ac_shared"
flutter pub get
flutter test

cd "C:\Users\End User\Desktop\ac_smartserve2(user ui)\ac_smartserve"
flutter pub get
flutter analyze
flutter test

cd "C:\Users\End User\Desktop\AC SMART SERVE\ac_smartserve"
flutter pub get
flutter analyze
flutter test
```
`flutter analyze` should show no errors (the admin app shows 20 "info" lines from old files – that is fine).
`flutter test` should end with **All tests passed!**

### Step 2 – Publish the new security rules (IMPORTANT – do it again after every update)
1. Open `C:\Users\End User\Desktop\AC SMART SERVE\ac_smartserve\firestore.rules` in VS Code, select all, copy.
2. Firebase console → **Firestore Database → Rules** → delete everything → paste → **Publish**.

Without this step new features fail with "permission denied", and the old
open rules stay in place (anyone signed in could change anything).
The latest rules add **chat**, lock `payments` / `subscriptions`, and add the
**service address** checks and the **Before / After photos**. Pasting
them in the console works on the free Spark plan (no Blaze needed).

### Step 3 – Start the admin app and migrate old data
```
cd "C:\Users\End User\Desktop\AC SMART SERVE\ac_smartserve"
flutter run -d windows
```
Then in the admin app → **Settings → Data tools**:
1. **Give old requests a number** – old requests get SR-1001, SR-1002 … (oldest first). Requests that already have a number are never changed. Safe to press twice.
2. **Link old reports to customers** – copies `customerId` onto old service reports so customers can still open them.

Nothing else needs migrating:
- Old technicians (no `approvalStatus`) count as **approved** and keep working.
- Old requests without a preferred time show "no time given".
- Nobody's role is changed.

### Step 4 – Start the customer/technician app
Android emulator or phone (recommended):
```
cd "C:\Users\End User\Desktop\ac_smartserve2(user ui)\ac_smartserve"
flutter devices
flutter run
```
(Chrome does not work for this app yet: its `firebase_options.dart` has no
web settings. Run `flutterfire configure` and tick "web" if you want it.)

### Step 5 – (Optional) run the rules tests
Needs Node.js and Java. See `AC SMART SERVE\ac_smartserve\firestore_rules_test\README.md`.

---

## Part 4 – Test list (please try these)

**Technician approval**
1. Register a NEW technician in the phone app → you see "Waiting for admin approval".
2. Admin → Notifications shows "New technician application"; Admin → Technicians → **Approve**.
3. The phone switches to the technician menu by itself.
4. Try **Reject** with a reason on another account → it sees the reason and can "Apply again".

**Booking and request numbers**
5. Customer → **Book Service**: try a time in the past (refused), then a future time → you get **SR-xxxx**.
6. Admin → Service Requests shows the same SR number and the preferred time.

**Assign, accept, reject, delay**
7. Admin assigns the technician → the technician gets a notification and sees **Accept / Reject**.
8. Reject with a reason → the job returns to Pending in admin with "Rejected by … : reason". The customer is told it is being reassigned.
9. Assign again → Accept → **Confirm appointment** → the customer sees "Confirmed" next to "Preferred".
10. **Report delay** with a new ETA → the customer sees the delay and the new time.

**Cancel**
11. The customer cancels a Pending/Assigned request (confirmation + optional reason). Once the technician presses Start service, Cancel disappears.

**Complete and rate**
12. Technician: On The Way → Start service → Create digital service report → Submit → status Completed.
13. The customer opens the report, then **Rate** 1–5 stars. Rating again edits the same rating ("Edited").
14. Technician → Customer Feedback and Admin → Ratings & Feedback show the average.

**IoT (Simulated)**
15. Customer → My Air Conditioners → Add.
16. IoT Control → change the temperature → "pending" for about 1.5 s, then "success". Admin → IoT Monitoring updates live.
17. Turn on "Test a failed command" → you see a failed message.

**Settings and theme**
18. Dark mode in each app, change name, change password (asks for the current one), notification switches.

**Forgot password**
19. Log out → type your e-mail → **Forgot password?** → **Send reset link** → open the e-mail (check Spam) → set a new password → log in with it.
20. Type a wrong e-mail like `abc` → you see "Please enter a valid e-mail address." and nothing is sent.

**Unfinished sign-up**
- If a login exists but its profile was never saved (the sign-up was cut off), the app no longer loads forever. After a few seconds it shows **Finish setting up your account** (name, phone, Customer/Technician) and a **Sign out** button. It never overwrites a profile that already exists.

**Chat**
21. Admin assigns a job → customer opens the request → **Chat with technician**; technician opens the job → **Chat with customer**. Messages appear on both phones live, and each side gets a notification.
22. After the job is Completed or Cancelled, the chat shows **View chat history** (read-only, no typing box).
23. Admin → request details → **Chat** shows the same messages.

**Bahasa Melayu**
24. Phone app → Settings → Language → **Bahasa Melayu**. The app reloads at the home page in Malay (menus, buttons, statuses, dates such as "15 Okt 2026").
25. Book a service in Malay → in the admin app the status is still "Pending" (saved values stay English, so all apps agree).

**Phone pop-ups**
- The first time you log in after this update, Android asks **"Allow AC Smart to send you notifications?"** → tap **Allow**.
- Leave the app open (or press Home so it is in the background). From another device, assign a job or send a chat message → a pop-up with a snowflake icon appears.
- Turn a category off in Settings → Notifications → that kind no longer pops up.

**Service location** (more detail in `LOCATION_AND_PHOTOS.md`)
- Create a new customer account: the **Service Location** boxes are required (postcode = 5 numbers). Try **Use my current location** → allow the location permission → move the pin → **Use this spot**.
- Book Service → **My saved address** is chosen; pick **A different address for this booking** to type another one.
- Request details → **Change address** (only until the technician starts).
- Technician → Job Details and Admin → request details show the address with **Open in Google Maps** and **Copy**.

**Before / After Service photos**
- Technician: Start service → Create digital service report → **Take photo** for Before Service and After Service (or **Upload from gallery**). **Submit** stays grey until both say **Saved**.
- Customer → the digital report shows both photos side by side; tap one to enlarge. Admin → Service Reports and the request details show them too.

**Maintenance reminder**
26. Customer with a Completed job (or an active AC Care plan) → the dashboard shows **Next AC service** with the due date.
27. When it is 7 days or less away (or overdue, red), you get one notification "AC service reminder". It does not repeat for the same date.

---

## Part 5 – Things to know

- **No Firestore indexes needed.** All lists are sorted inside the app.
- **Old unused files** (safe to delete later, nothing imports them):
  - Admin: `lib\admin\admin_home_screen.dart`, `admin_management_screen.dart`, `service_request_screen.dart`, and the `lib\screens\` folder.
  - Phone app: `lib\screens\admin_home_screen.dart`, `lib\screens\technician\technician_profile_screen.dart`.
  - `service_status_screen.dart`, `service_history_screen.dart` and `profile_screen.dart` are now tiny wrappers around the new pages.
- **Secrets:** nothing secret was added. `firebase_options.dart` keys are public by design; the security rules are what protect the data.
- **Notification limitation:** the apps (not a server) create notifications, so a signed-in user could in theory write a fake one. A Cloud Function would fix this (explained in `NOTIFICATIONS_AND_FCM.md`).
- **The data model** for your report is in `ac_shared\DATA_MODEL.md`.
- **Malay: what stays English.** Things saved in Firestore are not translated: notification messages and history notes written with a name or number in them, reasons the user typed, service types the admin added, and old "(no time given)" labels. The admin app stays English only.
- **Malay dictionaries:** `ac_shared\lib\src\i18n\ms_shared.dart` and `ac_smartserve\lib\i18n\ms_*.dart`. To add a new screen text, write `tr('English text')` and add the Malay line there; `flutter test` tells you if you forgot.
- **Maintenance rule:** next service = the AC Care plan's next service date, otherwise the last Completed job + 90 days. The reminder is shown when the app is opened (no server), so a customer who never opens the app gets no reminder.
- **Chat** uses `serviceRequests/{id}/messages`. Messages are limited to 1000 characters; only the admin can delete them.
- **Before / After photos** use `serviceRequests/{id}/reportPhotos/before|after`, the same way the request photo is saved (Firestore, free plan). Moving them to Firebase Storage later needs the Blaze plan; see `LOCATION_AND_PHOTOS.md`.
