import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

/// The Account V2 workspace is deliberately separate from legacy dashboards.
/// Until school-scoped APIs are connected, academic modules are labelled
/// unavailable rather than showing invented schedules or attendance results.
class SchoolDashboard extends StatelessWidget {
  final SchoolMembership membership;
  final String schoolName;
  final VoidCallback onSwitchSchool;
  const SchoolDashboard({super.key, required this.membership,
    required this.schoolName, required this.onSwitchSchool});

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final modules = <(IconData, String)>[
      (Icons.calendar_month_outlined, 'dashboardSchedule'),
      (membership.lecturer ? Icons.qr_code_rounded : Icons.qr_code_scanner_rounded,
        membership.lecturer ? 'dashboardOpenAttendance' : 'dashboardScan'),
      (Icons.fact_check_outlined, 'dashboardAttendance'),
      (Icons.notifications_none_rounded, 'dashboardNotifications'),
      (Icons.event_busy_outlined, 'dashboardLeave'),
    ];
    return Scaffold(
      backgroundColor: p.background,
      body: SafeArea(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 28), children: [
          Row(children: [
            const AuthBrandMark(size: 42),
            const SizedBox(width: 12),
            Expanded(child: Text('QR Attendly', style: TextStyle(color: p.ink,
              fontSize: 21, fontWeight: FontWeight.w800))),
            IconButton(key: const Key('switch-school'), onPressed: onSwitchSchool,
              tooltip: 'dashboardSwitchSchool'.tr,
              icon: Icon(Icons.swap_horiz_rounded, color: p.accent)),
          ]),
          const SizedBox(height: 24),
          Container(
            decoration: BoxDecoration(color: p.button, borderRadius: BorderRadius.circular(24)),
            padding: const EdgeInsets.all(22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('dashboardTitle'.tr, style: const TextStyle(color: Colors.white,
                fontSize: 14, fontWeight: FontWeight.w500)),
              const SizedBox(height: 10),
              Text(schoolName, style: const TextStyle(color: Colors.white,
                fontSize: 25, fontWeight: FontWeight.w800, height: 1.2)),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _pill(membership.role.tr, Icons.badge_outlined),
                _pill('dashboardActive'.tr, Icons.verified_outlined),
              ]),
            ]),
          ),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onSwitchSchool,
            style: OutlinedButton.styleFrom(foregroundColor: p.accent,
              side: BorderSide(color: p.border), minimumSize: const Size.fromHeight(48),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.swap_horiz_rounded, size: 20),
              const SizedBox(width: 8),
              Flexible(child: Text('dashboardSwitchSchool'.tr, textAlign: TextAlign.center)),
            ])),
          const SizedBox(height: 24),
          Text('dashboardModules'.tr, style: TextStyle(color: p.ink,
            fontSize: 19, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text('dashboardIntegrationNotice'.tr, style: TextStyle(color: p.muted, height: 1.4)),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, constraints) {
            final columns = constraints.maxWidth >= 580 ? 2 : 1;
            final width = (constraints.maxWidth - (columns - 1) * 12) / columns;
            return Wrap(spacing: 12, runSpacing: 12, children: [
              for (final module in modules)
                SizedBox(width: width, child: _module(p, module.$1, module.$2.tr)),
            ]);
          }),
        ]),
      ))),
    );
  }

  Widget _pill(String label, IconData icon) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .17),
      borderRadius: BorderRadius.circular(12)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: Colors.white, size: 16),
      const SizedBox(width: 6),
      Flexible(child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 13))),
    ]),
  );

  Widget _module(AuthPalette p, IconData icon, String label) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: p.panel, border: Border.all(color: p.border),
      borderRadius: BorderRadius.circular(18)),
    child: Row(children: [
      Container(width: 44, height: 44, alignment: Alignment.center,
        decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, color: p.accent)),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: p.ink, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('dashboardNotConnected'.tr, style: TextStyle(color: p.muted, fontSize: 12)),
      ])),
      Icon(Icons.lock_outline_rounded, color: p.muted, size: 18),
    ]),
  );
}
