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
            background: Color(0xFF0B1220), panel: Color(0xFF151F31),
            ink: Color(0xFFF1F5F9), muted: Color(0xFFB5C3D6),
            border: Color(0xFF334155), field: Color(0xFF111A2B),
            accent: Color(0xFF91B7FF), accentSoft: Color(0xFF233A5D),
            button: Color(0xFF2563EB),
          )
        : const AuthPalette(
            background: Color(0xFFF2F5FA), panel: Colors.white,
            ink: Color(0xFF15243A), muted: Color(0xFF52657D),
            border: Color(0xFFDCE4EF), field: Color(0xFFF8FAFD),
            accent: Color(0xFF1D4ED8), accentSoft: Color(0xFFE8F0FF),
            button: Color(0xFF2458D8),
          );
  }
}

class AuthShell extends StatelessWidget {
  final Widget child;
  const AuthShell({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return Scaffold(
      backgroundColor: p.background,
      body: SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 36).clamp(0.0, double.infinity).toDouble(),
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: IconButton(
                          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                          onPressed: () { Navigator.maybePop(context); },
                          icon: Icon(Icons.arrow_back_rounded, color: p.ink),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(children: [
                        Container(
                          width: 48, height: 48,
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: p.panel,
                            border: Border.all(color: p.border),
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Image.asset('assets/icons/logos/appLogo.png',
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => Icon(
                              Icons.qr_code_scanner_rounded, color: p.accent)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: Text('QR Attendly',
                          style: TextStyle(color: p.ink, fontSize: 21,
                            fontWeight: FontWeight.w800, letterSpacing: -.5))),
                      ]),
                      const SizedBox(height: 28),
                      Container(
                        padding: const EdgeInsets.all(24),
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
        }),
      ),
    );
  }
}
