import 'package:flutter/material.dart';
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
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: primary && enabled ? p.button : p.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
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
      decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(18)),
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
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: p.panel,
          border: Border.all(color: p.border), borderRadius: BorderRadius.circular(18)),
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
  const WorkspaceShortcutGroup({super.key, required this.title,
    required this.shortcuts, this.trailing});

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
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: p.panel,
          border: Border.all(color: p.border),
          borderRadius: BorderRadius.circular(18)),
        child: LayoutBuilder(builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final columns = scale > 1.4 ? 2 : constraints.maxWidth >= 480 ? 4 : 3;
          const gap = 6.0;
          final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
          return Wrap(spacing: gap, runSpacing: gap, children: [
            for (final shortcut in shortcuts)
              SizedBox(width: width, child: shortcut),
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
    return Material(color: Colors.transparent,
      child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(13),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 44, height: 44,
              decoration: BoxDecoration(color: p.accentSoft,
                borderRadius: BorderRadius.circular(15)),
              child: Icon(icon, color: p.accent, size: 23)),
            const SizedBox(height: 8),
            Text(title, textAlign: TextAlign.center,
              style: TextStyle(color: p.ink, fontSize: 12.5,
                fontWeight: FontWeight.w600, height: 1.35)),
          ]))));
  }
}
