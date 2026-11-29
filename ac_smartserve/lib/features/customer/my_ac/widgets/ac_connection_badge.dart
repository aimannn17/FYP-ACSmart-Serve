import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';


// -----------------------------------------------------
// AC CHIPS
// -----------------------------------------------------

/// "Simulated" (no real AC yet) or "Real device" chip.
class AcConnectionBadge extends StatelessWidget {
  const AcConnectionBadge(this.unit, {super.key});
  final AcUnit unit;

  @override
  Widget build(BuildContext context) {
    return unit.simulated
        ? StatusBadge(tr('Simulated'), color: AppColors.statusRefunded, icon: LucideIcons.flaskConical)
        : StatusBadge(
            unit.deviceLooksConnected ? tr('Device connected') : tr('Device not seen'),
            color: unit.deviceLooksConnected ? AppColors.success : AppColors.danger,
            icon: LucideIcons.router,
          );
  }
}
