import 'package:flutter/material.dart';

/// Local design system for authentication. It deliberately does not replace
/// the global theme (older screens still depend on its color semantics).
class AuthPalette {
  final Color background;
  final Color panel;
  final Color ink;
  final Color muted;
  final Color border;
  final Color field;
  final Color accent;
  final Color accentSoft;
  final Color button;
  const AuthPalette({
    required this.background, required this.panel, required this.ink,
    required this.muted, required this.border, required this.field,
    required this.accent, required this.accentSoft, required this.button,
  });

  factory AuthPalette.of(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return dark
        ? const AuthPalette(
            background: Color(0xFF142033), panel: Color(0xFF1F2C40),
            ink: Color(0xFFE7EFFB), muted: Color(0xFFA8B8CE),
            border: Color(0xFF364861), field: Color(0xFF18263A),
            accent: Color(0xFFA3BCFF), accentSoft: Color(0xFF283E65),
            button: Color(0xFF2858DF),
          )
        : const AuthPalette(
            background: Color(0xFFF1F5FA), panel: Colors.white,
            ink: Color(0xFF13263D), muted: Color(0xFF54657A),
            border: Color(0xFFDFE7F1), field: Color(0xFFF7F9FC),
            accent: Color(0xFF2858DF), accentSoft: Color(0xFFE9EFFF),
            button: Color(0xFF2858DF),
          );
  }
}

class AuthShell extends StatelessWidget {
  final Widget child;
  final bool showBack;
  final bool workspace;
  final Widget? trailing;
  final Future<void> Function()? onRefresh;
  const AuthShell({super.key, required this.child, this.showBack = true, this.trailing,this.workspace=false,this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return Scaffold(
      backgroundColor: p.background,
      body: SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          final content=SingleChildScrollView(
            physics:onRefresh==null?null:const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(constraints.maxWidth<380?12:24, 12, constraints.maxWidth<380?12:24, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 36).clamp(0.0, double.infinity).toDouble(),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: workspace?1040:480),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showBack) Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                          onPressed: () { Navigator.maybePop(context); },
                          icon: Icon(Icons.arrow_back_rounded, color: p.ink),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(children: [
                        const AuthBrandMark(),
                        const SizedBox(width: 12),
                        Expanded(child: Text('QR Attendly',
                          style: TextStyle(color: p.ink, fontSize: 21,
                            fontWeight: FontWeight.w800, letterSpacing: -.5))),
                        if (trailing != null) trailing!,
                      ]),
                      const SizedBox(height: 28),
                      Container(
                        padding: EdgeInsets.all(constraints.maxWidth<380?16:workspace&&constraints.maxWidth>=768?28:24),
                        decoration: BoxDecoration(
                          color: p.panel,
                          border: Border.all(color: p.border),
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [BoxShadow(
                            color: Colors.black.withValues(alpha: .035),
                            blurRadius: 24, offset: const Offset(0, 10),
                          )],
                        ),
                        child: child,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          return onRefresh==null?content:RefreshIndicator(onRefresh:onRefresh!,color:p.accent,child:content);
        }),
      ),
    );
  }
}

/// Approved QR Attendly V2 mark (logo 02), shared with the launcher.
class AuthBrandMark extends StatelessWidget {
  final double size;
  const AuthBrandMark({super.key, this.size = 48});

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .24),
    child: Image.asset('assets/icons/logos/appLogo.png',
      key: const Key('qr-attendly-logo-02'),
      width: size, height: size, fit: BoxFit.cover,
      excludeFromSemantics: true),
  );
}

/// Compact, persistent form feedback, accessible without a global snackbar.
class AuthInlineFeedback extends StatelessWidget {
  final String message;
  final bool success;
  final VoidCallback? onDismiss;
  const AuthInlineFeedback({super.key, required this.message, this.success = false, this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final foreground = success
        ? (dark ? const Color(0xFF86EFAC) : const Color(0xFF166534))
        : (dark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B));
    final background = success
        ? (dark ? const Color(0xFF163529) : const Color(0xFFF0FDF4))
        : (dark ? const Color(0xFF3B2330) : const Color(0xFFFEF2F2));
    return Semantics(liveRegion: true, child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(12),
        border: Border.all(color: foreground.withValues(alpha: .25))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(success ? Icons.check_circle_outline : Icons.error_outline, color: foreground, size: 20),
        const SizedBox(width: 9),
        Expanded(child: Text(message, style: TextStyle(color: foreground, fontSize: 13, height: 1.4))),
        if (onDismiss != null) IconButton(
          onPressed: onDismiss, tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          icon: Icon(Icons.close, color: foreground, size: 18),
          visualDensity: VisualDensity.compact,
        ),
      ]),
    ));
  }
}

/// Scrolls with the keyboard and caps the form width on desktop.
class AuthFormBody extends StatelessWidget {
  final List<Widget> children;
  const AuthFormBody({super.key, required this.children});
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 540),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      ),
    )),
  );
}
