import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/school_countries.dart';
import 'package:qr_attendly/config/app_contact.dart';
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

class AuthSchoolField extends StatelessWidget {
  final List<SchoolInfo> schools;
  final String selectedId;
  final ValueChanged<String?> onChanged;
  final bool enabled;
  const AuthSchoolField({
    super.key, required this.schools, required this.selectedId,
    required this.onChanged, this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final validId = schools.any((s) => s.id == selectedId) ? selectedId : null;
    final entry=AuthEntryShell.active(context);
    OutlineInputBorder border(Color color) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: color),
    );
    final picker=FormField<String>(
      key: ValueKey('school:$validId'),
      initialValue: validId,
      validator: (id) => schools.any((s) => s.id == id)
          ? null : 'pleaseSelectSchool'.tr,
      builder: (field) {
        SchoolInfo? selected;
        for (final s in schools) {
          if (s.id == field.value) selected = s;
        }
        return InkWell(
          borderRadius: BorderRadius.circular(13),
          onTap: !enabled ? null : () async {
            final id = await showDialog<String>(
              context: context,
              builder: (_) => _SchoolDialog(schools: schools, selectedId: field.value),
            );
            if (id == null || !field.mounted) return;
            field.didChange(id);
            onChanged(id);
          },
          child: InputDecorator(
            isEmpty: selected == null,
            decoration: InputDecoration(
              labelText: entry?null:'schoolLabel'.tr,
              floatingLabelBehavior: FloatingLabelBehavior.always,
              labelStyle: TextStyle(color: p.muted),
              prefixIcon: Icon(Icons.account_balance_outlined, color: p.muted),
              suffixIcon: Icon(entry?Icons.keyboard_arrow_down_rounded:Icons.search, color: entry?p.ink:p.accent),
              filled: true, fillColor: entry?p.panel:p.field, border: border(p.border),
              enabledBorder: border(p.border),
              enabled: enabled, errorText: field.errorText,
              contentPadding: EdgeInsets.symmetric(horizontal:entry?11:14,vertical:entry?10:14),
              isDense:entry,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(selected?.name ?? 'schoolSearchAction'.tr,
                  maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: selected == null ? p.muted : p.ink, fontSize: entry?13:15,fontWeight:entry?FontWeight.w600:null)),
                if (selected != null&&!entry) Text(
                  '${schoolCountryLabel(selected.countryCode)} · ${selected.code}',
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.muted, fontSize: 12)),
              ],
            ),
          ),
        );
      },
    );
    if(!entry)return picker;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('schoolLabel'.tr,style:TextStyle(color:p.ink,fontWeight:FontWeight.w600,fontSize:12)),
      const SizedBox(height:7),
      picker,
    ]);
  }
}

class _SchoolDialog extends StatefulWidget {
  final List<SchoolInfo> schools;
  final String? selectedId;
  const _SchoolDialog({required this.schools, this.selectedId});
  @override
  State<_SchoolDialog> createState() => _SchoolDialogState();
}

class _SchoolDialogState extends State<_SchoolDialog> {
  String _query = '';
  String _country = allSchoolCountries;

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final countries = widget.schools.map((s) => s.countryCode).toSet().toList()
      ..sort((a, b) => schoolCountryLabel(a).compareTo(schoolCountryLabel(b)));
    final matches = filterSchools(widget.schools, query: _query, country: _country);
    return Dialog(
      backgroundColor: p.panel,
      insetPadding: const EdgeInsets.all(14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: SizedBox(width: 460, height: 510, child: Padding(
        padding: const EdgeInsets.all(16),
        child: ListView.builder(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: matches.length + 2,
          itemBuilder: (context, index) {
            if (index == 0) return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(child: Text('schoolSearchAction'.tr,
                    style: TextStyle(color: p.ink, fontWeight: FontWeight.w800, fontSize: 20))),
                  IconButton(tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close_rounded, color: p.muted)),
                ]),
                const SizedBox(height: 8),
                TextField(
                  onChanged: (value) => setState(() => _query = value),
                  style: TextStyle(color: p.ink),
                  decoration: InputDecoration(
                    hintText: 'schoolSearchHint'.tr, hintStyle: TextStyle(color: p.muted),
                    prefixIcon: Icon(Icons.search, color: p.muted),
                    filled: true, fillColor: p.field,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _country,
                  isExpanded: true,
                  dropdownColor: p.panel,
                  style: TextStyle(color: p.ink, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: 'schoolCountry'.tr,
                    prefixIcon: Icon(Icons.public_rounded, color: p.muted),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  items: [
                    DropdownMenuItem(value: allSchoolCountries, child: Text('schoolAllCountries'.tr)),
                    for (final code in countries)
                      DropdownMenuItem(value: code, child: Text(
                        schoolCountryLabel(code), overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (value) => setState(() => _country = value ?? allSchoolCountries),
                ),
                const SizedBox(height: 12),
                if (matches.isEmpty) Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Text('schoolNoMatches'.tr, textAlign: TextAlign.center,
                    style: TextStyle(color: p.ink, fontWeight: FontWeight.w700)),
                ),
              ],
            );
            if (index == matches.length + 1) return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('schoolMissingHint'.trArgs([AppContact.email]),
                style: TextStyle(color: p.muted, fontSize: 12)),
            );
            final school = matches[index - 1];
            return Column(children: [
              Divider(color: p.border, height: 1),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                leading: Icon(Icons.account_balance_outlined, color: p.accent),
                title: Text(school.name, style: TextStyle(color: p.ink)),
                subtitle: Text('${schoolCountryLabel(school.countryCode)} · ${school.code}',
                  style: TextStyle(color: p.muted)),
                trailing: Icon(school.id == widget.selectedId
                    ? Icons.check_circle : Icons.chevron_right, color: p.accent),
                onTap: () => Navigator.pop(context, school.id),
              ),
            ]);
          },
        ),
      )),
    );
  }
}
