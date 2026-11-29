/// Everything the AC SMART SERVE apps share.
/// Import with:  import 'package:ac_shared/ac_shared.dart';
library;

// Design system (colours, theme, components) and the Lucide icon set.
export 'src/design/design.dart';
export 'package:lucide_icons_flutter/lucide_icons.dart' show LucideIcons;

export 'src/utils/formatters.dart';
export 'src/i18n/translator.dart';

// Data models (one class per Firestore collection).
export 'src/models/service_request.dart';
export 'src/models/ac_unit.dart';
export 'src/models/app_notification.dart';
export 'src/models/feedback_entry.dart';
export 'src/models/technician_profile.dart';
export 'src/models/service_address.dart';
export 'src/models/service_photo.dart';
export 'src/models/care_plan.dart';
export 'src/models/subscription.dart';
export 'src/models/quotation.dart';
export 'src/models/service_visit.dart';
export 'src/models/payment_record.dart';
export 'src/models/customer_account.dart';

// Firestore services: every write goes through these.
export 'src/services/actor.dart';
export 'src/services/request_service.dart';
export 'src/services/notification_service.dart';
export 'src/services/ac_control_service.dart';
export 'src/services/feedback_service.dart';
export 'src/services/technician_service.dart';
export 'src/services/account_service.dart';
export 'src/services/chat_service.dart';
export 'src/services/maintenance_service.dart';
export 'src/services/photo_service.dart';
export 'src/services/care_service.dart';
export 'src/services/billing_service.dart';
export 'src/services/local_emulators.dart';

// Navigation frame for the phone app's roles.
export 'src/navigation/app_page.dart';
export 'src/navigation/role_shell.dart';

// Feature widgets used by more than one app.
export 'src/widgets/action_feedback.dart';
export 'src/widgets/date_time_picker.dart';
export 'src/widgets/request_info.dart';
export 'src/widgets/reason_dialogs.dart';
export 'src/widgets/notifications_view.dart';
export 'src/widgets/account_dialogs.dart';
export 'src/widgets/language_setting.dart';
export 'src/widgets/request_chat.dart';
export 'src/widgets/address_view.dart';
export 'src/widgets/service_photos_view.dart';
export 'src/widgets/quote_view.dart';
