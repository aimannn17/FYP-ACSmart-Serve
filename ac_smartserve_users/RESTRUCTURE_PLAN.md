# AC SMART SERVE – Step 1 Review and Step 2 Proposed Structure

Status: **done (14 Nov 2026).** See 'What was done' at the end.
Date: 14 Nov 2026

---

## STEP 1 – What I found

### 1. The project is three parts in two places

| Part | Where it is now | What it is |
|---|---|---|
| Phone app | `Desktop\ac_smartserve2(user ui)\ac_smartserve` | Customer **and** technician app (the role decides which home screen opens) |
| Shared package | `Desktop\ac_smartserve2(user ui)\ac_shared` | Theme, widgets, models and **all Firestore services**. Both apps use it. |
| Admin app | `Desktop\AC SMART SERVE\ac_smartserve` | Admin web/desktop app. Also has `firestore.rules`, Cloud Functions (`functions/`, ToyyibPay), `esp32/` and tests. |

Problems:
- The admin app is in a different Desktop folder. It also has the **same name** as the phone app (`ac_smartserve`), which is confusing.
- **None of the three folders uses git**, so there is no history and no easy way to undo changes. This is the biggest risk before a big restructure.

### 2. What is already good (keep it)
- `ac_shared` is a strong base. Every Firestore write goes through one service, uses transactions, and creates the notification in the same transaction. The security rules depend on this, so **the services and field names will not change**.
- `DATA_MODEL.md` documents every collection and field.
- Both apps compile. The analyzer finds **0 errors in the real code** of either app. The 19 errors it reports all come from the old `_backup_before_register_fix` folder that sits inside the phone app.
- IoT already uses the real `airConditioners` collection with a confirmed/desired state and a command status. Units without hardware are marked `simulated: true`, and the screen says so. This is honest, not fake data.

### 3. Dead or duplicate files

| File(s) | Problem |
|---|---|
| Admin app `lib/screens/**` (17 files, about 2,800 lines) | An old copy of customer/technician screens. **Nothing imports it.** |
| Phone app `lib/screens/admin_home_screen.dart` | An old admin screen. Not used (admins are told to use the admin app). |
| Phone app `service_history_screen.dart`, `service_status_screen.dart`, `profile_screen.dart` | Stubs marked "OLD SCREEN (kept so nothing breaks)". |
| Admin app `admin/app_theme.dart`, `admin/glass_widgets.dart`, `admin/sales_pages.dart` | 3–13-line files that only re-export other files. |
| `ac_smartserve/_backup_before_register_fix/`, `_backup_tracking_2026-10-21/`, `request_widgets.dart.bak` | Backups inside the project. They cause the analyzer errors. |
| Admin `sample_data.dart` | A "Add sample data" button in Settings. Should be kept out of the normal admin menu. |

### 4. Oversized files with mixed jobs

| File | Lines | Mixed together |
|---|---|---|
| admin `report_details.dart` | 1,092 | report view + photos + quotation + actions |
| admin `care_widgets.dart` | 1,046 | many unrelated plan/care widgets |
| shared `request_service.dart` | 1,022 | every request action in one class |
| admin `subscriptions_page.dart` | 994 | list + details + manual payment + units |
| admin `settings_page.dart` | 839 | settings + plan editor + data tools + sample data |
| phone `subscription_screen.dart` | 776 | plan cards + checkout + covered units |
| admin `request_widgets.dart` | 737 | many request widgets |
| phone `customer_widgets.dart` | 687 | menu names, helpers, request card, lifecycle, **rating dialog**, chips |
| admin `main.dart` | 484 | app + **login page** + **sidebar shell** in one file |

### 5. Navigation and UI
- **Customer app:** 11 sidebar/drawer pages (Dashboard, My ACs, IoT, Book, Requests, Subscription, Payments, History, Notifications, Ratings, Settings). That is too many for a phone. There is no bottom navigation.
- **Admin app:** 13 sidebar items. There is **no Customers page**. Ratings, Quotations, Scheduling and System Ops each have their own top-level item.
- **Look:** a "glass" style (blurred see-through cards, blue gradient background with blobs) using Material icons and the default font. `GlassCard` is used about 45 times in the phone app and 18 times in the admin app. This is the main reason it looks less like a commercial product.
- Naming is mixed: `...Page`, `...Screen`, `...View` and `...Form` are all used for the same kind of thing.

### 6. Things that need your decision
1. **"Cooling level" does not exist in the database.** An AC has `power`, `setTemperature`, `fanSpeed` and `mode` (Cool/Dry/Fan/Auto). A new field would need changes to the security rules and the ESP32 code. **My suggestion:** show `mode` as "Cooling mode" and the temperature as the cooling level. No database change.
2. **Technician app:** you did not list it, but it is inside the phone app. I will keep it working and give it the new look, but not redesign its layout.
3. **Dark mode:** both apps have it. Keep it in the new design (more work), or light only?

---

## STEP 2 – Proposed structure

Rules I will follow:
- **Feature folders.** Each feature has `screens/` (full pages) and `widgets/` (pieces of that page).
- **Keep the current state management:** Firestore streams and the existing `ThemeController`/`LanguageController`. No Provider/Riverpod/Bloc. The app is real-time from Firestore already, so a new library would only add complexity.
- **Repositories:** the `ac_shared/services` classes already are the data layer (screens never write to Firestore directly). I will **not** add a second, duplicate repository layer. Instead I will split the large services into smaller files.
- **New packages (small):** `lucide_icons_flutter` (icons) and `fl_chart` (admin charts). The **Inter** font will be bundled as a font file, so it works offline and needs no extra package.

### Folder layout

```
ac_smartserve2(user ui)/
├─ ac_shared/                         shared by both apps
│  └─ lib/src/
│     ├─ design/                      NEW design system
│     │  ├─ app_colors.dart           #142D4E, #2678D8, #EAF3FF, #F6F8FB, #16A36A, #E99A24
│     │  ├─ app_typography.dart       Inter, text sizes
│     │  ├─ app_spacing.dart          4/8/12/16/24 spacing, radius 10–12 / 14–18
│     │  ├─ app_theme.dart            ThemeData (replaces glass theme)
│     │  └─ components/               AppButton, AppCard, AppTextField, StatusBadge,
│     │                               AppDialog, LoadingView, EmptyState, ErrorState,
│     │                               SectionHeader, StatCard, AppIcon
│     ├─ models/                      unchanged
│     ├─ services/                    unchanged behaviour; big files split:
│     │  └─ requests/                 request_booking / assignment / work /
│     │                               schedule / cancel _service.dart
│     ├─ i18n/  utils/                unchanged (+ validators.dart)
│     └─ widgets/                     shared feature widgets (notifications,
│                                     chat, photos, quote view, address view)
│
├─ ac_smartserve/  (phone app)
│  └─ lib/
│     ├─ main.dart                    only starts the app
│     ├─ app/                         app.dart, auth_gate.dart, routes.dart
│     ├─ features/
│     │  ├─ auth/                     login, register, finish account
│     │  └─ customer/
│     │     ├─ shell/                 bottom navigation (5 tabs)
│     │     ├─ home/                  dashboard
│     │     ├─ my_ac/                 AC list + IoT control
│     │     ├─ services/              booking, questionnaire, my requests,
│     │     │                         request details, tracking card
│     │     ├─ history/               service history, reports, receipts
│     │     ├─ subscription/          plans, checkout
│     │     ├─ payments/              payment flow, payment history, receipt PDF
│     │     ├─ ratings/               rate technician
│     │     ├─ notifications/
│     │     └─ profile/               profile, address, settings
│     │  └─ technician/               same folders as now, moved here
│     ├─ location/                    address form, map picker, lookup
│     └─ tracking/                    unchanged (live technician location)
│
└─ ac_admin/   (admin app – moved here and renamed)
   ├─ firestore.rules, functions/, esp32/, tests   (moved with it, unchanged)
   └─ lib/
      ├─ main.dart
      ├─ app/                         app.dart, admin_gate.dart, login, sidebar shell
      └─ modules/
         ├─ dashboard/                stat cards, charts, recent activity
         ├─ service_requests/         list, filters, details, assign, quotations
         ├─ customers/                NEW (list + details: ACs, requests, plan)
         ├─ technicians/              list, approval, schedule
         ├─ service_reports/          report list + report details, ratings
         ├─ iot_monitoring/
         ├─ subscriptions/            list, details, plan editor
         ├─ payments/                 list, refunds, report/CSV
         ├─ notifications/
         └─ settings/                 app settings, data tools (sample data moved here)
```

### Customer navigation (bottom bar, 5 tabs)
| Tab | Contains (today's pages) |
|---|---|
| Home | Dashboard: welcome, AC status, temperature, quick IoT control, plan summary, "Book a service", recent activity, notifications |
| My AC | My ACs + full IoT control screen |
| Services | Book a service, My service requests, request details/tracking |
| History | Service history, reports, payment history, ratings |
| Profile | Profile, address, subscription, notifications settings, language, theme, logout |

### Admin sidebar (10 items, as you asked)
Dashboard · Service Requests · Customers · Technicians · Service Reports · IoT Monitoring · Subscriptions · Payments · Notifications · Settings

The current extra items are moved, not removed:
- Quotations → Service Requests (a tab)
- Scheduling → Technicians (a tab)
- Ratings & Feedback → Service Reports (a tab)
- System Ops → Settings

### Status badges (one shared component)
Pending · Approved · Rejected · Assigned · In Progress · On Hold · Completed · Cancelled.
These are the existing status values. Nothing new is saved.

### Database promise
- No collection or field is renamed or deleted. `firestore.rules`, Cloud Functions and the ESP32 code are not changed.
- IoT keeps reading and writing `airConditioners` through `AcControlService`.
- All status, payment and subscription logic stays in the existing services.

---

## Proposed order of work (after you approve)
0. **Safety first:** turn on git in all three folders and save the current code as the first commit. Move the backup folders out of the projects (not delete).
1. Move the admin app into this folder as `ac_admin`, and check that it still builds.
2. Remove the dead files listed above (they stay in the git history).
3. Build the design system in `ac_shared` (colours, Inter font, components).
4. Restructure and redesign the customer app (bottom nav, Home, IoT screen first).
5. Restructure and redesign the admin app (sidebar, dashboard, requests, Customers page, IoT monitoring).
6. Give the technician screens the new look.
7. Test: `flutter analyze`, build both apps, run them and click through each flow. I will clearly say what I tested myself and what you need to test on the phone and with real Firebase data.

Each step is checked with `flutter analyze` before the next one starts.

---

## What was done (14 Nov 2026)

- Backups: git history in both projects, plus a plain copy of the original code in
  `Desktop\AC_SMART_SERVE_backup_2026-11-14`.
- Design system in `ac_shared/lib/src/design` (colours, Inter, Lucide icons, AppCard,
  SectionCard, AppButton, AppTextField, StatusBadge, StatCard, Loading/Empty/Error states,
  dialogs, sidebar item). Light and dark mode.
- Phone app: `lib/app`, `lib/features/{auth,customer,technician,location,tracking}`.
  Customer bottom tabs Home, My AC, Services, History, Profile. New Home, IoT Control and
  Profile pages. Technician screens have the new look.
- Admin app (not moved): `lib/app`, `lib/modules/<10 modules>`, `lib/shared`. New Customers
  module, new dashboard, IoT monitoring table. Quotations, Scheduling, Ratings and System Ops
  are tabs inside other modules.
- No collection or field was renamed or deleted. firestore.rules, Cloud Functions and ESP32
  code were not changed. Only new read: the admin lists customer profiles (already allowed).
- "Cooling level" = the set temperature shown in words; "Cooling mode" = the saved `mode`.
- Removed: unused old screens and the labelled demo data (empty states instead).
- Tests: ac_shared 118, phone app 51, admin app 23 – all pass. Local emulator click-through:
  see tools/local_preview.

Not done (later, if wanted): splitting the remaining big files (report_details,
subscriptions_page, settings_page, request_service, subscription_screen) into smaller ones.