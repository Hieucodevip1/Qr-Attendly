import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

OutlineInputBorder _authBorder(Color color, {double width = 1}) =>
    OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: BorderSide(color: color, width: width),
    );

/// Shared input decoration for the Design Studio V2 form fields.
InputDecoration authFieldDecoration(AuthPalette p, String label, IconData icon,
    {Widget? suffix, String? hint, String? helper}) {
  return InputDecoration(
    hintText: hint,
    helperText: helper,
    helperMaxLines: 3,
    errorMaxLines: 3,
    hintStyle: TextStyle(color: p.muted, fontSize: 14),
    helperStyle: TextStyle(color: p.muted, fontSize: 12),
    errorStyle: TextStyle(color: p.danger, fontSize: 12),
    suffixIcon: suffix,
    suffixIconConstraints: const BoxConstraints(minWidth: 46, minHeight: 46),
    filled: true,
    fillColor: p.panel,
    contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 14),
    border: _authBorder(p.border),
    enabledBorder: _authBorder(p.border),
    focusedBorder: _authBorder(p.accent, width: 1.6),
    disabledBorder: _authBorder(p.border),
    errorBorder: _authBorder(p.danger),
    focusedErrorBorder: _authBorder(p.danger, width: 1.6),
  );
}

/// Label-above text field matching the design (`field` block in Studio V2).
class AuthTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint, helper;
  final IconData icon;
  final bool obscure;
  final VoidCallback? toggle;
  final TextInputType? keyboard;
  final List<String>? autofill;
  final String? Function(String)? validate;
  final ValueChanged<String>? onChanged;
  final bool enabled;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Key? fieldKey;
  final bool v2Label;
  const AuthTextField({
    super.key, required this.controller, required this.label,
    this.icon = Icons.person_outline, this.obscure = false, this.toggle,
    this.keyboard, this.autofill, this.validate, this.onChanged,
    this.enabled = true, this.hint, this.helper, this.textInputAction,
    this.onSubmitted, this.fieldKey, this.v2Label = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Text(label, style: TextStyle(color: p.ink, fontSize: 12.5,
              fontWeight: FontWeight.w600)),
          ),
        TextFormField(
          key: fieldKey,
          controller: controller, enabled: enabled, onChanged: onChanged,
          onFieldSubmitted: onSubmitted,
          style: TextStyle(color: enabled ? p.ink : p.muted, fontSize: 14),
          cursorColor: p.accent, keyboardType: keyboard,
          textInputAction: textInputAction ?? TextInputAction.next,
          obscureText: obscure, autocorrect: toggle == null,
          enableSuggestions: toggle == null, autofillHints: autofill,
          smartDashesType: toggle == null ? null : SmartDashesType.disabled,
          smartQuotesType: toggle == null ? null : SmartQuotesType.disabled,
          validator: (value) {
            if (value == null || value.trim().isEmpty) return 'required'.tr;
            return validate?.call(value);
          },
          decoration: authFieldDecoration(p, label, icon, hint: hint, helper: helper,
            suffix: toggle == null ? null : IconButton(
              onPressed: enabled ? toggle : null,
              tooltip: (obscure ? 'authShowPassword' : 'authHidePassword').tr,
              icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                color: p.muted, size: 20),
            )),
        ),
      ],
    );
  }
}

class AuthChoiceField extends StatelessWidget {
  final String label, selected;
  final IconData icon;
  final Map<String, String> options;
  final ValueChanged<String?> changed;
  const AuthChoiceField({
    super.key, required this.label, required this.selected,
    required this.icon, required this.options, required this.changed,
  });
  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final value = options.containsKey(selected) ? selected : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Text(label, style: TextStyle(color: p.ink, fontSize: 12.5,
              fontWeight: FontWeight.w600)),
          ),
        DropdownButtonFormField<String>(
          key: ValueKey('$label:$value:${options.length}'),
          initialValue: value, isExpanded: true, dropdownColor: p.panel,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: p.ink, fontSize: 14),
          decoration: authFieldDecoration(p, label, icon),
          icon: Icon(Icons.expand_more_rounded, color: p.muted),
          items: options.entries.map((item) => DropdownMenuItem(
            value: item.key, child: Text(item.value, overflow: TextOverflow.ellipsis),
          )).toList(),
          onChanged: options.isEmpty ? null : changed,
          validator: (value) => value == null || value.isEmpty
              ? 'pleaseSelectHint'.trArgs([label]) : null,
        ),
      ],
    );
  }
}

/// A new/current/confirmation password field with independent visibility.
class AuthPasswordField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final String? helper, hint;
  final bool enabled, isNew;
  final String? Function(String)? validate;
  final ValueChanged<String>? onChanged;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final bool v2Label;

  const AuthPasswordField({super.key, required this.controller, required this.label,
    this.enabled = true, this.isNew = false, this.helper, this.hint,
    this.validate, this.onChanged, this.textInputAction, this.onSubmitted, this.v2Label = false});

  @override
  State<AuthPasswordField> createState() => _AuthPasswordFieldState();
}

class _AuthPasswordFieldState extends State<AuthPasswordField> {
  bool _obscure = true;
  @override
  Widget build(BuildContext context) => AuthTextField(
    controller: widget.controller, label: widget.label, icon: Icons.lock_outline,
    helper: widget.helper, hint: widget.hint, enabled: widget.enabled,
    obscure: _obscure,
    autofill: widget.isNew ? const [AutofillHints.newPassword] : const [AutofillHints.password],
    validate: widget.validate, onChanged: widget.onChanged,
    textInputAction: widget.textInputAction, onSubmitted: widget.onSubmitted,
    toggle: () => setState(() => _obscure = !_obscure),
  );
}

/// "hoặc" separator used between password sign-in and Google sign-in.
class AuthSeparator extends StatelessWidget {
  final String text;
  const AuthSeparator({super.key, required this.text});
  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 17),
      child: Row(children: [
        Expanded(child: Divider(color: p.border, height: 1)),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Text(text, style: TextStyle(color: p.muted, fontSize: 12))),
        Expanded(child: Divider(color: p.border, height: 1)),
      ]),
    );
  }
}

/// Centered footer prompt, e.g. "Chưa có tài khoản? Tạo tài khoản".
class AuthFooterPrompt extends StatelessWidget {
  final String prompt;
  final String action;
  final VoidCallback? onPressed;
  final Key? actionKey;
  const AuthFooterPrompt({super.key, required this.prompt, required this.action,
    this.onPressed, this.actionKey});
  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(prompt, style: TextStyle(color: p.muted, fontSize: 13)),
          TextButton(
            key: actionKey,
            onPressed: onPressed,
            style: TextButton.styleFrom(
              foregroundColor: p.accent,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(action, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
