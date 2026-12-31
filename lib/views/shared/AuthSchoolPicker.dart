import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/school_countries.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

const allSchoolCountries = '*';

/// Match names/codes without Vietnamese accents. Country choices come from
/// the actual catalogue; missing metadata is never silently assigned a country.
String normalizeSchoolSearch(String input) {
  var value = input.toLowerCase().trim();
  const groups = {
    'a': 'àáạảãâầấậẩẫăằắặẳẵ',
    'e': 'èéẹẻẽêềếệểễ',
    'i': 'ìíịỉĩ',
    'o': 'òóọỏõôồốộổỗơờớợởỡ',
    'u': 'ùúụủũưừứựửữ',
    'y': 'ỳýỵỷỹ',
    'd': 'đ',
  };
  for (final group in groups.entries) {
    value = value.replaceAll(RegExp('[${group.value}]'), group.key);
  }
  return value.replaceAll(RegExp(r'\s+'), ' ');
}

List<SchoolInfo> filterSchools(List<SchoolInfo> schools, {
  String query = '', String country = allSchoolCountries,
}) {
  final terms = normalizeSchoolSearch(query).split(' ').where((s) => s.isNotEmpty);
  final matches = schools.where((school) {
    if (country != allSchoolCountries && school.countryCode != country) return false;
    final text = normalizeSchoolSearch('${school.name} ${school.code} ${school.id}');
    return terms.every(text.contains);
  }).toList();
  matches.sort((a, b) => a.name.compareTo(b.name));
  return matches;
}

String schoolCountryLabel(String code) => code.isEmpty
    ? 'schoolUnknownCountry'.tr
    : SchoolCountries.displayName(code, vietnamese: Get.locale?.languageCode == 'vi');

/// Result of a catalogue reload performed from the school picker sheet.
class SchoolCatalogueResult {
  final List<SchoolInfo> schools;
  final String? errorKey;
  const SchoolCatalogueResult(this.schools, [this.errorKey]);
}

/// Opens the Design Studio V2 "Tìm trường của bạn" bottom sheet and returns the
/// selected school id (or null when dismissed).
Future<String?> showSchoolPicker(
  BuildContext context, {
  required List<SchoolInfo> schools,
  String? selectedId,
  bool loading = false,
  String? errorKey,
  Future<SchoolCatalogueResult> Function()? onRefresh,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    barrierColor: const Color(0x7C081224),
    backgroundColor: Colors.transparent,
    constraints: const BoxConstraints(maxWidth: 450),
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
      child: _SchoolPickerSheet(
        schools: schools, selectedId: selectedId, loading: loading,
        errorKey: errorKey, onRefresh: onRefresh,
      ),
    ),
  );
}

class AuthSchoolField extends StatelessWidget {
  final List<SchoolInfo> schools;
  final String selectedId;
  final ValueChanged<String?> onChanged;
  final bool enabled;
  final bool loading;
  final String? errorKey;
  final Future<SchoolCatalogueResult> Function()? onRefresh;
  const AuthSchoolField({
    super.key, required this.schools, required this.selectedId,
    required this.onChanged, this.enabled = true, this.loading = false,
    this.errorKey, this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final validId = schools.any((s) => s.id == selectedId) ? selectedId : null;
    return FormField<String>(
      key: ValueKey('school:$validId'),
      initialValue: validId,
      validator: (id) => schools.any((s) => s.id == id)
          ? null : 'pleaseSelectSchool'.tr,
      builder: (field) {
        SchoolInfo? selected;
        for (final s in schools) {
          if (s.id == field.value) selected = s;
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Text('schoolLabel'.tr, style: TextStyle(color: p.ink,
                fontSize: 12.5, fontWeight: FontWeight.w600)),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(13),
              onTap: !enabled ? null : () async {
                final id = await showSchoolPicker(
                  context,
                  schools: schools, selectedId: field.value,
                  loading: loading, errorKey: errorKey, onRefresh: onRefresh,
                );
                if (id == null) return;
                if (field.mounted) field.didChange(id);
                if (context.mounted) onChanged(id);
              },
              child: Container(
                constraints: const BoxConstraints(minHeight: 46),
                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                decoration: BoxDecoration(
                  color: p.panel,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: field.hasError ? p.danger : p.border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.business_outlined, color: p.ink, size: 19),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        selected?.name ?? 'schoolSearchAction'.tr,
                        maxLines: 2, overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: selected == null ? p.muted : p.ink,
                          fontSize: 14,
                          fontWeight: selected == null ? FontWeight.w400 : FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.expand_more_rounded, color: p.muted, size: 22),
                  ],
                ),
              ),
            ),
            if (field.hasError)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Text(field.errorText!, style: TextStyle(color: p.danger, fontSize: 12)),
              ),
          ],
        );
      },
    );
  }
}

class _SchoolPickerSheet extends StatefulWidget {
  final List<SchoolInfo> schools;
  final String? selectedId;
  final bool loading;
  final String? errorKey;
  final Future<SchoolCatalogueResult> Function()? onRefresh;
  const _SchoolPickerSheet({
    required this.schools, this.selectedId, this.loading = false,
    this.errorKey, this.onRefresh,
  });
  @override
  State<_SchoolPickerSheet> createState() => _SchoolPickerSheetState();
}

class _SchoolPickerSheetState extends State<_SchoolPickerSheet> {
  late List<SchoolInfo> _schools = widget.schools;
  late bool _loading = widget.loading;
  late String? _errorKey = widget.errorKey;
  final _search = TextEditingController();
  String _query = '';
  String _country = allSchoolCountries;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    if (widget.loading && widget.onRefresh != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
    }
  }

  @override
  void dispose() { _search.dispose(); super.dispose(); }

  Future<void> _reload() async {
    final refresh = widget.onRefresh;
    if (!mounted || refresh == null || _refreshing) return;
    setState(() { _refreshing = true; _errorKey = null; });
    try {
      final result = await refresh();
      if (!mounted) return;
      setState(() {
        if (result.errorKey != 'authSchoolCatalogueUnavailable') {
          _schools = result.schools;
          _country = allSchoolCountries;
          _query = '';
          _search.clear();
        }
        _errorKey = result.errorKey;
        _loading = false;
        _refreshing = false;
        if (_country != allSchoolCountries &&
            !_schools.any((s) => s.countryCode == _country)) {
          _country = allSchoolCountries;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _errorKey = 'authSchoolCatalogueUnavailable';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final maxHeight = MediaQuery.of(context).size.height * 0.90;
    final countries = _schools.map((s) => s.countryCode).toSet().toList()
      ..sort((a, b) => schoolCountryLabel(a).compareTo(schoolCountryLabel(b)));
    final matches = filterSchools(_schools, query: _query, country: _country);
    return Container(
      key: const Key('v2-school-picker-sheet'),
      constraints: BoxConstraints(maxHeight: maxHeight),
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 34, height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                decoration: BoxDecoration(color: p.border,
                  borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      Expanded(child: Text('schoolSearchAction'.tr,
                        style: TextStyle(color: p.ink, fontWeight: FontWeight.w800,
                          fontSize: 20, letterSpacing: -.4))),
                      IconButton(
                        key: const Key('school-picker-close'),
                        tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(Icons.close_rounded, color: p.muted),
                      ),
                    ]),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text('schoolPickerSubtitle'.tr,
                        style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.5)),
                    ),
                    _label(p, 'schoolNameFieldLabel'.tr),
                    TextField(
                      key: const Key('school-search-field'),
                      controller: _search,
                      onChanged: (value) => setState(() => _query = value),
                      style: TextStyle(color: p.ink, fontSize: 14),
                      cursorColor: p.accent,
                      decoration: _inputDecoration(p, 'schoolNameFieldHint'.tr),
                    ),
                    const SizedBox(height: 14),
                    _label(p, 'schoolCountry'.tr),
                    DropdownButtonFormField<String>(
                      key: ValueKey('school-country:$_country'),
                      initialValue: _country,
                      isExpanded: true,
                      dropdownColor: p.panel,
                      style: Theme.of(context).textTheme.bodyLarge
                          ?.copyWith(color: p.ink, fontSize: 14),
                      icon: Icon(Icons.expand_more_rounded, color: p.muted),
                      decoration: _inputDecoration(p, null),
                      items: [
                        DropdownMenuItem(value: allSchoolCountries,
                          child: Text('schoolAllCountries'.tr)),
                        for (final code in countries)
                          DropdownMenuItem(value: code, child: Text(
                            schoolCountryLabel(code), overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (value) =>
                          setState(() => _country = value ?? allSchoolCountries),
                    ),
                    const SizedBox(height: 14),
                    if (_loading || _refreshing)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(child: CircularProgressIndicator(color: p.accent)),
                      )
                    else if (_errorKey != null && _schools.isEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: AuthInlineFeedback(message: _errorKey!.tr),
                      )
                    else if (matches.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 22),
                        child: Text(
                          _schools.isEmpty ? 'authSchoolCatalogueEmpty'.tr : 'schoolNoMatches'.tr,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.muted, fontSize: 13, height: 1.5)),
                      )
                    else
                      Container(
                        decoration: BoxDecoration(
                          color: p.panel,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: p.border),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(children: [
                          for (var i = 0; i < matches.length; i++) ...[
                            if (i > 0) Divider(color: p.border, height: 1),
                            _schoolRow(p, matches[i]),
                          ],
                        ]),
                      ),
                    if (_errorKey != null && _schools.isNotEmpty) Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: AuthInlineFeedback(message: _errorKey!.tr),
                    ),
                    if (widget.onRefresh != null) ...[
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        key: const ValueKey('refresh-school-catalogue'),
                        onPressed: _refreshing ? null : _reload,
                        icon: _refreshing
                            ? const SizedBox(width: 16, height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.refresh_rounded, size: 18),
                        label: Text('schoolRefreshList'.tr,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.ink,
                          backgroundColor: p.panel,
                          minimumSize: const Size.fromHeight(48),
                          side: BorderSide(color: p.border),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _label(AuthPalette p, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Text(text, style: TextStyle(color: p.ink, fontSize: 12.5,
      fontWeight: FontWeight.w600)),
  );

  InputDecoration _inputDecoration(AuthPalette p, String? hint) {
    OutlineInputBorder border(Color color, {double width = 1}) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: color, width: width));
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: p.muted, fontSize: 14),
      filled: true, fillColor: p.panel,
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
      border: border(p.border), enabledBorder: border(p.border),
      focusedBorder: border(p.accent, width: 1.6),
    );
  }

  Widget _schoolRow(AuthPalette p, SchoolInfo school) => InkWell(
    key: ValueKey('school-option-${school.id}'),
    onTap: () => Navigator.pop(context, school.id),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
      child: Row(children: [
        Container(
          width: 36, height: 36,
          decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(12)),
          child: Icon(Icons.business_outlined, color: p.accent, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(school.name, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.ink, fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(schoolCountryLabel(school.countryCode),
              maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.muted, fontSize: 12)),
          ],
        )),
        const SizedBox(width: 8),
        Icon(Icons.chevron_right_rounded, color: p.muted, size: 20),
      ]),
    ),
  );
}
