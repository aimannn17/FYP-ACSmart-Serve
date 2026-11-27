# ac_shared

Shared code for the AC SMART SERVE apps. Both apps load it with a
`path:` dependency, so a change here shows up in both after
`flutter pub get`.

- `lib/src/theme`    light/dark theme, glass colours, ThemeController
- `lib/src/widgets`  GlassCard, sidebar shell, notification bell/page, status chips
- `lib/src/models`   ServiceRequest, AcUnit, AppNotification, FeedbackEntry, TechnicianProfile
- `lib/src/services` every Firestore write that changes a request, an AC,
                     a rating or a notification goes through here, so all
                     three apps follow the same rules.

See `DATA_MODEL.md` for every Firestore field.
