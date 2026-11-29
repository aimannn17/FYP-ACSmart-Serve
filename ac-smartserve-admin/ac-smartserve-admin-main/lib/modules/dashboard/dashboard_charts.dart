import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:ac_shared/ac_shared.dart';
import 'package:flutter/material.dart';

// =====================================================
// PIE CHART (drawn by hand with CustomPainter, so no extra
// package is needed). Hover a slice or a legend row to see
// its details in the middle of the chart.
// =====================================================

class ChartColors {
  ChartColors._();
  static const Color blue = AppColors.primary;
  static const Color green = AppColors.success;
  static const Color orange = AppColors.warning;
  static const Color red = AppColors.danger;
  static const Color purple = AppColors.statusRefunded;
  static const Color teal = AppColors.statusApproved;
  static const Color grey = AppColors.statusCancelled;
}

class PieSlice {
  const PieSlice(this.label, this.value, this.color);
  final String label;
  final int value;
  final Color color;
}

class PieChartCard extends StatefulWidget {
  const PieChartCard({
    super.key,
    required this.title,
    required this.totalLabel,
    required this.slices,
    this.icon = LucideIcons.chartPie,
    this.isLoading = false,
    this.errorText,
    this.footnote,
  });

  final String title;
  final String totalLabel; // e.g. "Total users"
  final List<PieSlice> slices;
  final IconData icon;
  final bool isLoading;
  final String? errorText;
  final String? footnote;

  @override
  State<PieChartCard> createState() => _PieChartCardState();
}

class _PieChartCardState extends State<PieChartCard> {
  static const double _size = 190;
  static const double _thickness = 34;
  static const double _margin = 10;

  int? _hover;

  int get _total => widget.slices.fold<int>(0, (total, s) => total + s.value);

  String _percent(int value) {
    final total = _total;
    if (total == 0) return '0%';
    return '${(value / total * 100).toStringAsFixed(value / total * 100 >= 10 ? 0 : 1)}%';
  }

  // Works out which slice the mouse is over.
  void _onHover(Offset p) {
    final total = _total;
    if (total == 0) {
      if (_hover != null) setState(() => _hover = null);
      return;
    }
    const c = _size / 2;
    final dx = p.dx - c;
    final dy = p.dy - c;
    final dist = math.sqrt(dx * dx + dy * dy);
    final outer = _size / 2 - _margin + 5;
    final inner = outer - _thickness - 10;

    int? found;
    if (dist >= inner && dist <= outer) {
      var angle = math.atan2(dy, dx) + math.pi / 2; // 0 = top, clockwise
      if (angle < 0) angle += 2 * math.pi;
      var start = 0.0;
      for (var i = 0; i < widget.slices.length; i++) {
        final sweep = widget.slices[i].value / total * 2 * math.pi;
        if (widget.slices[i].value > 0 && angle >= start && angle < start + sweep) {
          found = i;
          break;
        }
        start += sweep;
      }
    }
    if (found != _hover) setState(() => _hover = found);
  }

  Widget _centerText(BuildContext context) {
    final g = context.palette;
    final h = _hover;
    if (h != null && h < widget.slices.length && widget.slices[h].value > 0) {
      final s = widget.slices[h];
      return SizedBox(
        width: 96,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${s.value}', style: TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: s.color)),
            Text(
              s.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
            Text(_percent(s.value), style: TextStyle(fontSize: 11, color: g.muted)),
          ],
        ),
      );
    }
    return SizedBox(
      width: 96,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$_total', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
          Text(
            widget.totalLabel,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: g.muted),
          ),
        ],
      ),
    );
  }

  Widget _legend(BuildContext context) {
    final g = context.palette;
    return Column(
      children: [
        for (var i = 0; i < widget.slices.length; i++)
          Tooltip(
            message: '${widget.slices[i].label}: ${widget.slices[i].value} (${_percent(widget.slices[i].value)})',
            child: MouseRegion(
              onEnter: (_) => setState(() => _hover = i),
              onExit: (_) => setState(() => _hover = null),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                margin: const EdgeInsets.symmetric(vertical: 2),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: _hover == i ? widget.slices[i].color.withValues(alpha: 0.12) : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(color: widget.slices[i].color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(widget.slices[i].label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    Text('${widget.slices[i].value}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    SizedBox(
                      width: 46,
                      child: Text(
                        _percent(widget.slices[i].value),
                        textAlign: TextAlign.right,
                        style: TextStyle(color: g.muted, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _body(BuildContext context) {
    final g = context.palette;

    if (widget.isLoading) {
      return const SizedBox(height: 300, child: Center(child: CircularProgressIndicator()));
    }
    if (widget.errorText != null) {
      return SizedBox(
        height: 300,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons.circleAlert, color: ChartColors.red, size: 32),
              const SizedBox(height: 8),
              Text(widget.errorText!, textAlign: TextAlign.center, style: TextStyle(color: g.muted)),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        const SizedBox(height: 4),
        SizedBox(
          width: _size,
          height: _size,
          child: MouseRegion(
            onHover: (e) => _onHover(e.localPosition),
            onExit: (_) {
              if (_hover != null) setState(() => _hover = null);
            },
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: const Duration(milliseconds: 800),
              curve: Curves.easeOutCubic,
              builder: (context, t, _) {
                return CustomPaint(
                  painter: _PiePainter(
                    slices: widget.slices,
                    total: _total,
                    hover: _hover,
                    progress: t,
                    trackColor: g.border,
                    thickness: _thickness,
                    margin: _margin,
                  ),
                  child: Center(child: _centerText(context)),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 14),
        _legend(context),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final g = context.palette;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(widget.icon, size: 20, color: g.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _body(context),
          if (widget.footnote != null) ...[
            const SizedBox(height: 10),
            Text(widget.footnote!, style: TextStyle(fontSize: 11, color: g.muted, fontStyle: FontStyle.italic)),
          ],
        ],
      ),
    );
  }
}

class _PiePainter extends CustomPainter {
  _PiePainter({
    required this.slices,
    required this.total,
    required this.hover,
    required this.progress,
    required this.trackColor,
    required this.thickness,
    required this.margin,
  });

  final List<PieSlice> slices;
  final int total;
  final int? hover;
  final double progress;
  final Color trackColor;
  final double thickness;
  final double margin;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - margin - thickness / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    if (total == 0) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = thickness
          ..color = trackColor,
      );
      return;
    }

    final visible = slices.where((s) => s.value > 0).length;
    final gap = visible > 1 ? 0.045 : 0.0;
    var start = -math.pi / 2;

    for (var i = 0; i < slices.length; i++) {
      final s = slices[i];
      if (s.value <= 0) continue;
      final sweep = s.value / total * 2 * math.pi * progress;
      final isHover = hover == i;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness + (isHover ? 10 : 0)
        ..strokeCap = StrokeCap.butt
        ..color = s.color.withValues(alpha: (hover == null || isHover) ? 1 : 0.5);

      final drawSweep = (sweep - gap).clamp(0.001, 2 * math.pi).toDouble();
      canvas.drawArc(rect, start + gap / 2, drawSweep, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _PiePainter old) => true;
}

// =====================================================
// THE THREE DASHBOARD CHARTS
// =====================================================

/// Chart 2 - Technicians
/// Off Duty            -> Inactive
/// has an In Progress job -> On Service
/// has an Assigned job    -> Assigned
/// status "Busy" (no job) -> On Service
/// everyone else          -> Available
/// pending / rejected     -> Not approved
class TechniciansPieChartCard extends StatelessWidget {
  const TechniciansPieChartCard({super.key});

  @override
  Widget build(BuildContext context) {
    final db = FirebaseFirestore.instance;
    return StreamBuilder<QuerySnapshot>(
      stream: db.collection('technicians').snapshots(),
      builder: (context, techSnap) {
        return StreamBuilder<QuerySnapshot>(
          stream: db.collection('serviceRequests').snapshots(),
          builder: (context, reqSnap) {
            const title = 'Technicians';
            const totalLabel = 'Total technicians';
            if (techSnap.hasError || reqSnap.hasError) {
              return const PieChartCard(
                title: title,
                totalLabel: totalLabel,
                slices: [],
                errorText: 'Could not load technicians.',
              );
            }
            if (!techSnap.hasData || !reqSnap.hasData) {
              return const PieChartCard(title: title, totalLabel: totalLabel, slices: [], isLoading: true);
            }

            final inProgress = <String>{};
            final assigned = <String>{};
            for (final d in reqSnap.data!.docs) {
              final m = d.data() as Map<String, dynamic>;
              final tid = (m['technicianId'] ?? '').toString();
              if (tid.isEmpty) continue;
              // normalize() also reads the old "Approved" as Assigned.
              final st = RequestStatus.normalize(m['status']);
              if (st == RequestStatus.inProgress) {
                inProgress.add(tid);
              } else if (st == RequestStatus.assigned) {
                assigned.add(tid);
              }
            }

            var available = 0, assignedCount = 0, onService = 0, inactive = 0, notApproved = 0;
            for (final d in techSnap.data!.docs) {
              final m = d.data() as Map<String, dynamic>;
              final status = (m['status'] ?? 'Available').toString();
              // Same rule as TechnicianProfile: no approvalStatus = approved.
              final approved = TechnicianProfile.fromDoc(d).isApproved;
              if (!approved) {
                notApproved++;
              } else if (status == 'Off Duty') {
                inactive++;
              } else if (inProgress.contains(d.id) || status == 'Busy') {
                onService++;
              } else if (assigned.contains(d.id)) {
                assignedCount++;
              } else {
                available++;
              }
            }

            return PieChartCard(
              title: title,
              totalLabel: totalLabel,
              icon: LucideIcons.hardHat,
              slices: [
                PieSlice('Available', available, ChartColors.green),
                PieSlice('Assigned', assignedCount, ChartColors.blue),
                PieSlice('On Service', onService, ChartColors.orange),
                PieSlice('Inactive', inactive, ChartColors.grey),
                PieSlice('Not approved', notApproved, ChartColors.purple),
              ],
              footnote: 'Live data from technicians + service requests.',
            );
          },
        );
      },
    );
  }
}

/// Chart 3 - Air Conditioners
/// Reads the optional collection "airConditioners" (field: status =
/// Operational / Needs Maintenance / Under Repair / Offline).
/// No units yet = an empty chart (0), never sample numbers.
class AirConditionersPieChartCard extends StatelessWidget {
  const AirConditionersPieChartCard({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('airConditioners').snapshots(),
      builder: (context, snap) {
        const title = 'Air Conditioners';
        const totalLabel = 'Total units';
        if (snap.hasError) {
          return const PieChartCard(
            title: title,
            totalLabel: totalLabel,
            slices: [],
            errorText: 'Could not load air conditioners.',
          );
        }
        if (!snap.hasData) {
          return const PieChartCard(title: title, totalLabel: totalLabel, slices: [], isLoading: true);
        }

        final docs = snap.data!.docs;
        var operational = 0, maintenance = 0, repair = 0, offline = 0;
        for (final d in docs) {
          final m = d.data() as Map<String, dynamic>;
          final s = (m['status'] ?? 'operational').toString().toLowerCase();
          if (s.contains('maint')) {
            maintenance++;
          } else if (s.contains('repair')) {
            repair++;
          } else if (s.contains('offline')) {
            offline++;
          } else {
            operational++;
          }
        }

        return PieChartCard(
          title: title,
          totalLabel: totalLabel,
          icon: LucideIcons.snowflake,
          slices: [
            PieSlice('Operational', operational, ChartColors.green),
            PieSlice('Needs Maintenance', maintenance, ChartColors.orange),
            PieSlice('Under Repair', repair, ChartColors.blue),
            PieSlice('Offline', offline, ChartColors.red),
          ],
          footnote: docs.isEmpty ? 'No AC units registered yet.' : 'Live data from the "airConditioners" collection.',
        );
      },
    );
  }
}