import 'package:ac_smartserve/i18n/ms_customer.dart';
import 'package:ac_smartserve/i18n/ms_customer_home.dart';
import 'package:ac_smartserve/i18n/ms_general.dart';
import 'package:ac_smartserve/i18n/ms_location_photos.dart';
import 'package:ac_smartserve/i18n/ms_technician.dart';
import 'package:ac_smartserve/i18n/ms_technician_ui.dart';

/// Every Malay text of this app (the shared package adds its own).
/// Added once in main() with Translations.addMalay(malayApp).
/// (Joined at run time, so the same word may appear in more than one
/// file; the later file wins.)
final Map<String, String> malayApp = {
  // First, so an older translation of the same word wins.
  ...malayCustomerHome,
  ...malayGeneral,
  ...malayCustomer,
  ...malayTechnician,
  ...malayTechnicianUi,
  ...malayLocationPhotos,
};
