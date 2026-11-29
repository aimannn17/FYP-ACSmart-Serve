import 'dart:math' as math;

import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

// Display helpers for an air conditioner. They only READ an [AcUnit];
// every change still goes through AcControlService.sendCommand().

/// How the app can talk to this unit right now.
class AcConnection {
  const AcConnection(this.label, this.color, this.icon);

  final String label;
  final Color color;
  final IconData icon;

  factory AcConnection.of(AcUnit u) {
    if (u.simulated) return const AcConnection('Simulated', AppColors.statusRefunded, LucideIcons.flaskConical);
    if (!u.online) return const AcConnection('Offline', AppColors.danger, LucideIcons.wifiOff);
    if (u.deviceLooksConnected) return const AcConnection('Online', AppColors.success, LucideIcons.wifi);
    return const AcConnection('Not connected', AppColors.warning, LucideIcons.wifiOff);
  }

  /// Commands can be sent (a simulated unit always answers).
  static bool canControl(AcUnit u) => u.simulated || u.online;
}

/// "Cooling level" is the set temperature shown in words: the lower the
/// temperature, the stronger the cooling. Nothing extra is saved.
String coolingLevelLabel(int temp) {
  if (temp <= 19) return 'Strong';
  if (temp <= 23) return 'Medium';
  if (temp <= 26) return 'Comfort';
  return 'Light';
}

IconData modeIcon(String mode) {
  switch (mode) {
    case 'Dry':
      return LucideIcons.droplet;
    case 'Fan':
      return LucideIcons.fan;
    case 'Auto':
      return LucideIcons.refreshCw;
    default:
      return LucideIcons.snowflake;
  }
}

IconData fanIcon(String speed) {
  switch (speed) {
    case 'Low':
      return LucideIcons.signalLow;
    case 'Medium':
      return LucideIcons.signalMedium;
    case 'High':
      return LucideIcons.signalHigh;
    default:
      return LucideIcons.fan;
  }
}

/// Values the controls should show: the requested ones while a command
/// is pending, otherwise the confirmed ones.
class AcShownState {
  AcShownState(AcUnit u)
      : power = u.isPending ? (u.desiredPower ?? u.power) : u.power,
        setTemp = ((u.isPending ? (u.desiredSetTemperature ?? u.setTemperature) : u.setTemperature) ?? 24)
            .round()
            .clamp(acMinTemp, acMaxTemp),
        fan = _pick(u.isPending && u.desiredFanSpeed.isNotEmpty ? u.desiredFanSpeed : u.fanSpeed, acFanSpeeds, 'Auto'),
        mode = _pick(u.isPending && u.desiredMode.isNotEmpty ? u.desiredMode : u.mode, acModes, 'Cool');

  final bool power;
  final int setTemp;
  final String fan;
  final String mode;

  static String _pick(String v, List<String> allowed, String fallback) => allowed.contains(v) ? v : fallback;
}

/// The round temperature dial of the IoT screen: an arc from 16 °C to
/// 30 °C with the set temperature in the middle.
class TemperatureDial extends StatelessWidget {
  const TemperatureDial({
    super.key,
    required this.temperature,
    required this.active,
    this.size = 220,
    this.caption = '',
  });

  final int temperature;

  /// false = AC off (grey arc).
  final bool active;
  final double size;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fraction = (temperature - acMinTemp) / (acMaxTemp - acMinTemp);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _DialPainter(
          // Colder = more of the arc filled.
          fraction: 1 - fraction,
          track: p.accentSoft,
          fill: active ? p.accent : p.muted.withValues(alpha: 0.5),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$temperature°',
                style: TextStyle(
                  fontSize: size * 0.27,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -2,
                  height: 1,
                  color: active ? p.text : p.muted,
                ),
              ),
              const SizedBox(height: 6),
              Text(caption, style: TextStyle(color: p.muted, fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({required this.fraction, required this.track, required this.fill});

  final double fraction;
  final Color track;
  final Color fill;

  static const double _start = math.pi * 0.75;
  static const double _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 14.0;
    final rect = Rect.fromLTWH(stroke / 2, stroke / 2, size.width - stroke, size.height - stroke);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, _start, _sweep, false, paint..color = track);
    final f = fraction.clamp(0.02, 1.0);
    canvas.drawArc(rect, _start, _sweep * f, false, paint..color = fill);

    // Knob at the end of the filled part.
    final angle = _start + _sweep * f;
    final r = rect.width / 2;
    final c = rect.center + Offset(math.cos(angle) * r, math.sin(angle) * r);
    canvas.drawCircle(c, stroke * 0.85, Paint()..color = Colors.white);
    canvas.drawCircle(c, stroke * 0.85, Paint()
      ..color = fill
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.fraction != fraction || old.fill != fill || old.track != track;
}
