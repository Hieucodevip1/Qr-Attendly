import 'package:flutter/material.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

/// Shared original workspace components. The caller supplies already-authorized
/// actions; these widgets never discover or grant a role.
class WorkspaceActionCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? description;
  final VoidCallback? onTap;
  final bool primary;
  const WorkspaceActionCard({
    super.key, required this.icon, required this.title, this.description,
    required this.onTap, this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final enabled = onTap != null;
    final background = primary && enabled ? p.button : p.panel;
    final foreground = primary && enabled ? Colors.white : p.ink;
    final muted = primary && enabled ? Colors.white : p.muted;
    return Semantics(
      button: true, enabled: enabled,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(V2Design.cardRadius),
          side: BorderSide(color: primary && enabled ? p.button : p.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(WorkspaceLayout.compactOf(context)?11:V2Design.cardPadding),
            child: Row(children: [
              Container(
                width: 44, height: 44,
                decoration: BoxDecoration(
                  color: primary && enabled ? Colors.white.withValues(alpha: .17) : p.accentSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: primary && enabled ? Colors.white : p.accent),
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(color: enabled ? foreground : p.muted,
                  fontWeight: FontWeight.w700, fontSize: 15)),
                if (description != null && description!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(description!, style: TextStyle(color: muted, fontSize: 12, height: 1.35)),
                ],
              ])),
              const SizedBox(width: 6),
              if (enabled) Icon(Icons.chevron_right_rounded, color: muted, size: 20),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Next lesson card uses actual schedule fields. Attendance and timetable
/// actions are supplied by the workspace, with no synthetic countdown or
/// additional permission grant. The two actions match the approved V2 layout.
class WorkspaceNextLessonCard extends StatelessWidget {
  final String heading, title, attendanceLabel, scheduleLabel;
  final String? time, room, status;
  final IconData attendanceIcon;
  final VoidCallback? onAttendance;
  final VoidCallback onSchedule;
  const WorkspaceNextLessonCard({super.key, required this.heading,
    required this.title, this.time, this.room, this.status, required this.attendanceLabel,
    required this.scheduleLabel, required this.attendanceIcon,
    required this.onAttendance, required this.onSchedule});

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final compact = WorkspaceLayout.compactOf(context);
    final attendance = FilledButton.icon(
      key: const Key('home-primary-attendance'),
      onPressed: onAttendance,
      style: FilledButton.styleFrom(backgroundColor: p.button, foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        minimumSize:const Size(48,48)),
      icon: Icon(attendanceIcon, size: 19),
      label: Text(attendanceLabel, textAlign: TextAlign.center));
    final schedule = OutlinedButton.icon(
      key: const Key('home-view-schedule'),
      onPressed: onSchedule,
      style: OutlinedButton.styleFrom(foregroundColor: p.ink,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        minimumSize:const Size(48,48)),
      icon: const Icon(Icons.calendar_month_outlined, size: 19),
      label: Text(scheduleLabel, textAlign: TextAlign.center));
    Widget detail(IconData icon, String value) => Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(children: [
        Icon(icon, size: 15, color: p.muted), const SizedBox(width: 6),
        Expanded(child: Text(value, style: TextStyle(color: p.muted, fontSize: 13))),
      ]));
    return Container(
      padding: EdgeInsets.all(compact ? 12 : 15),
      decoration: V2Design.of(context).panel().copyWith(
        gradient: LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
          colors:[Color.alphaBlend(p.button.withValues(alpha:.10),p.panel),p.panel],
          stops:const [0,.78]),
        border:Border.all(color:Color.alphaBlend(p.button.withValues(alpha:.28),p.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.schedule_rounded, color: p.accent, size: 17),
          const SizedBox(width: 6),
          Expanded(child: Text(heading, style: TextStyle(color: p.accent,
            fontSize: 13, fontWeight: FontWeight.w700))),
          if(status!=null)V2Badge(label:status!,color:p.success),
        ]),
        const SizedBox(height: 16),
        Text(title, key: const Key('home-next-lesson'),
          style: TextStyle(color: p.ink, fontSize: 22, fontWeight: FontWeight.w800)),
        if (time != null && time!.isNotEmpty) detail(Icons.calendar_today_outlined, time!),
        if (room != null && room!.isNotEmpty) detail(Icons.location_on_outlined, room!),
        const SizedBox(height: 17),
        LayoutBuilder(builder: (context, bounds) {
          if (onAttendance == null) return schedule;
          if (bounds.maxWidth < 260 || MediaQuery.textScalerOf(context).scale(1) > 1.3) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              attendance, const SizedBox(height: 6), schedule,
            ]);
          }
          return Row(children: [
            Expanded(child: attendance), const SizedBox(width: 8),
            Expanded(child: schedule),
          ]);
        }),
      ]),
    );
  }
}

/// Named group keeps related actions together without fixed-height cards.
class WorkspaceActionSection extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const WorkspaceActionSection({super.key, required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(header: true, child: Text(title,
        style: TextStyle(color: p.ink, fontSize: 16, fontWeight: FontWeight.w700))),
      const SizedBox(height: 10),
      WorkspaceActionGrid(children: children),
    ]);
  }
}

class WorkspaceScopeHeader extends StatelessWidget {
  final IconData icon;
  final String title, scope;
  const WorkspaceScopeHeader({super.key, required this.icon, required this.title, required this.scope});
  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(V2Design.cardRadius)),
      child: Row(children: [
        Icon(icon, color: p.accent, size: 32),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Semantics(header: true, child: Text(title, style: TextStyle(
            color: p.ink, fontSize: 19, fontWeight: FontWeight.w800))),
          const SizedBox(height: 4),
          Text(scope, style: TextStyle(color: p.muted, fontSize: 13)),
        ])),
      ]),
    );
  }
}

class WorkspaceDetailSection extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const WorkspaceDetailSection({super.key, required this.title, required this.children});
  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        padding: const EdgeInsets.all(V2Design.cardPadding),
        decoration: V2Design.of(context).panel(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(header: true, child: Text(title, style: TextStyle(
            color: p.ink, fontSize: 17, fontWeight: FontWeight.w700))),
          const SizedBox(height: 12),
          ...children,
        ]),
      ),
    );
  }
}

/// V2 shortcut group. Each tile receives a real, already-authorized action.
/// Flexible widths keep Vietnamese labels readable at larger font scales.
class WorkspaceShortcutGroup extends StatelessWidget {
  final String title;
  final List<WorkspaceShortcut> shortcuts;
  final Widget? trailing;
  final bool quickAccess;
  const WorkspaceShortcutGroup({super.key, required this.title,
    required this.shortcuts, this.trailing, this.quickAccess=false});

  @override
  Widget build(BuildContext context) {
    if (shortcuts.isEmpty) return const SizedBox.shrink();
    final p = AuthPalette.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(title, style: TextStyle(
          color: p.ink, fontSize: 17, fontWeight: FontWeight.w800))),
        if (trailing != null) trailing!,
      ]),
      const SizedBox(height: 6),
      Container(
        padding: EdgeInsets.all(quickAccess?0:8),
        decoration: quickAccess?null:BoxDecoration(color: p.panel,
          border: Border.all(color: p.border),
          borderRadius: BorderRadius.circular(V2Design.cardRadius)),
        child: LayoutBuilder(builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final fourColumns = constraints.maxWidth>=480 ||
            (quickAccess&&shortcuts.length>=4&&constraints.maxWidth>=300&&scale<=1.2);
          final columns = scale > 1.4 ? 2 : fourColumns ? 4 : 3;
          const gap = 6.0;
          final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
          if (!quickAccess) return Wrap(spacing: gap, runSpacing: gap, children: [
            for (final shortcut in shortcuts) SizedBox(width:width,child:shortcut),
          ]);
          // Equal-height tiles per row without a fixed height that could
          // cut off longer localized labels at accessibility text sizes.
          return Column(children: [
            for (var row=0;row<shortcuts.length;row+=columns) ...[
              if (row>0) const SizedBox(height:gap),
              IntrinsicHeight(child:Row(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                for(var column=0;column<columns;column++) ...[
                  if(column>0)const SizedBox(width:gap),
                  SizedBox(width:width,child:row+column>=shortcuts.length?null:
                    Container(decoration:BoxDecoration(color:p.panel,border:Border.all(color:p.border),
                      borderRadius:BorderRadius.circular(14)),child:shortcuts[row+column])),
                ],
              ])),
            ],
          ]);
        }),
      ),
    ]);
  }
}

class WorkspaceShortcut extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  const WorkspaceShortcut({super.key, required this.icon, required this.title,
    required this.onTap});
  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final compact=WorkspaceLayout.compactOf(context);
    return Material(color: Colors.transparent,
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(13),
        child: Padding(padding: EdgeInsets.symmetric(horizontal: 3, vertical: compact?6:8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            V2IconBox(icon:icon,size:compact?36:44,iconSize:23),
            const SizedBox(height: 5),
            Text(title, textAlign: TextAlign.center,
              style: TextStyle(color: p.ink, fontSize: 12,
                fontWeight: FontWeight.w600, height: 1.35)),
          ]))));
  }
}

/// V2 metric tiles take values from the caller's authorized data source.
/// Missing/partial values are represented explicitly instead of invented zeros.
enum WorkspaceTone { blue, green, amber, red, neutral }

Color workspaceToneColor(BuildContext context, WorkspaceTone tone) {
  final p = AuthPalette.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (tone) {
    WorkspaceTone.blue => p.accent,
    WorkspaceTone.green => dark ? const Color(0xFF75E4B5) : const Color(0xFF087B53),
    WorkspaceTone.amber => dark ? const Color(0xFFFFD285) : const Color(0xFF925C09),
    WorkspaceTone.red => dark ? const Color(0xFFFDA4AF) : const Color(0xFFB42318),
    WorkspaceTone.neutral => p.muted,
  };
}

class WorkspaceMetric {
  final String label, value;
  final IconData icon;
  final WorkspaceTone tone;
  const WorkspaceMetric({required this.label, required this.value,
    required this.icon, this.tone = WorkspaceTone.blue});
}

class WorkspaceMetricGrid extends StatelessWidget {
  final List<WorkspaceMetric> metrics;
  const WorkspaceMetricGrid({super.key, required this.metrics});

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return LayoutBuilder(builder: (context, bounds) {
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final columns = bounds.maxWidth >= 650 && scale <= 1.3 ? 4 :
        bounds.maxWidth >= 260 && scale <= 1.6 ? 2 : 1;
      const gap = 10.0;
      final width = (bounds.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(spacing: gap, runSpacing: gap, children: [
        for (final metric in metrics)
          SizedBox(width: width, child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            decoration: V2Design.of(context).panel(),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(metric.icon, size: 18, color: workspaceToneColor(context, metric.tone)),
                const SizedBox(width: 6),
                Expanded(child: Text(metric.label, style: TextStyle(color: p.muted,
                  fontSize: 12, fontWeight: FontWeight.w600))),
              ]),
              const SizedBox(height: 8),
              Text(metric.value, style: TextStyle(color: workspaceToneColor(context, metric.tone),
                fontSize: 23, fontWeight: FontWeight.w700, height: 1.3)),
            ]),
          )),
      ]);
    });
  }
}

/// Grouped, tappable settings rows match the V2 profile and preferences pages.
class WorkspaceMenuGroup extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const WorkspaceMenuGroup({super.key, required this.title, required this.children});
  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final p = AuthPalette.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(title, style: TextStyle(color: p.muted, fontSize: 15, fontWeight: FontWeight.w700)),
      const SizedBox(height: 9),
      Material(color: p.panel, shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(V2Design.cardRadius), side: BorderSide(color: p.border)),
        clipBehavior: Clip.antiAlias, child: Column(children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: p.border, indent: 15, endIndent: 15),
            children[i],
          ],
        ])),
    ]);
  }
}

class WorkspaceMenuRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool destructive;
  const WorkspaceMenuRow({super.key, required this.icon, required this.title,
    this.subtitle, this.onTap, this.destructive = false});
  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final color = destructive ? workspaceToneColor(context, WorkspaceTone.red) : p.ink;
    return ListTile(
      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: WorkspaceLayout.compactOf(context)?0:2),
      minTileHeight: 60,
      leading: V2IconBox(icon:icon,size:38,color:destructive?color:null),
      title: Text(title, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
      subtitle: subtitle == null ? null : Text(subtitle!, style: TextStyle(color: p.muted, fontSize: 12)),
      trailing: onTap == null ? null : Icon(Icons.chevron_right_rounded, color: p.muted),
      onTap: onTap,
    );
  }
}
