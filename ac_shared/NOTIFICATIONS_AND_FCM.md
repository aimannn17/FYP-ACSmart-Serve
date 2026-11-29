# Notifications – what works now and how to add phone push

## What works today
In-app notifications in all three apps:
- Bell with unread count, Notifications page, mark read, mark all read,
  dismiss (swipe or menu), tap to open the request, empty state.
- Written in the same Firestore transaction as the real change (new request,
  assigned, accepted, rejected, cancelled, delayed, appointment confirmed,
  started, completed, rating received, technician applied/approved/rejected),
  so one change = exactly one notification per person.
- Preferences in Settings hide categories you do not want.
- They appear while the app is **open** (live Firestore stream).

## Phone pop-ups (phone app, Android)
`ac_smartserve/lib/services/notification_popups.dart` shows each NEW
notification as a normal Android notification (pop-up + sound), using the
`flutter_local_notifications` package. No server is involved: the app sees the
new notification in its live list and shows it itself.
- Works while the app is **open or in the background**.
- Old notifications do not pop up when the app opens; each one pops up once.
- Categories switched off in Settings do not pop up.
- Android 13+ asks "Allow AC Smart to send you notifications?" once. If the
  user says no, pop-ups can be turned on again in Android Settings → Apps →
  AC Smart → Notifications.

## What does NOT work yet: push when the app is closed
Push = a message on the phone even after the app was swiped closed.
Your project has **no Firebase Cloud Messaging (FCM) set up** (no
`firebase_messaging` package, no Cloud Functions), so nothing arrives while
the app is closed, and nothing in the app claims it does.

## How to add push later (summary)
1. `flutter pub add firebase_messaging` in the customer/technician app.
2. Android: already has `google-services.json` via FlutterFire; on Android 13+
   ask for the notification permission (`FirebaseMessaging.instance.requestPermission()`).
3. Save each phone's token: `users/{uid}.fcmTokens` (array) after login.
4. Sending must happen on a **server**, never in the app (sending needs a
   private service-account key). The usual way is a **Cloud Function**:
   "when a document is created in `notifications`, look up the recipient's
   `fcmTokens` and send the title/body with the Admin SDK".
   Cloud Functions need the **Blaze (pay-as-you-go)** plan – the free quota
   is enough for a student project, but a card is required.
5. Windows desktop (admin app) is not supported by FCM; the admin keeps the
   in-app list.

## Known limitation of the current design
Because the app (not a server) writes notifications, the security rules can
only check that the sender is signed in and is honest about `createdBy`. A
signed-in user could, in theory, write a fake notification to someone. The
Cloud Function from step 4 can also take over creating notifications, after
which you change the `notifications` create rule to `allow create: if false;`.
