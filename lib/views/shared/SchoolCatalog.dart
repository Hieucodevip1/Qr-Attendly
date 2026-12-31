import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/UserScope.dart';
import 'package:qr_attendly/config/school_countries.dart';
import 'package:qr_attendly/views/shared/AuthSchoolPicker.dart';
import 'package:qr_attendly/services/OrgService.dart';
import 'package:qr_attendly/utils/showAlert.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AuthComponents.dart';

class SchoolCatalog extends StatefulWidget {
  const SchoolCatalog({super.key});

  @override
  State<SchoolCatalog> createState() => _SchoolCatalogState();
}

class _SchoolCatalogState extends State<SchoolCatalog> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _country = TextEditingController();
  final _key = GlobalKey<FormState>();
  late final Future<UserScope> _scope;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final uid = FirebaseAuth.instance.currentUser?.uid;
    _scope = uid == null ? Future.value(const UserScope()) : OrgService.resolveScope(uid);
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _country.dispose();
    super.dispose();
  }

  Future<void> _addSchool() async {
    if (_saving || _key.currentState?.validate() != true) return;
    setState(() => _saving = true);
    try {
      await OrgService.createSchool(code: _code.text, name: _name.text,
        countryCode: _country.text);
      if (!mounted) return;
      _code.clear();
      _name.clear();
      _country.clear();
      showAlert('successTitle'.tr, 'schoolCreated'.tr, Colors.green);
    } catch (error) {
      if (mounted) showAlert('errorTitle'.tr, error.toString(), Colors.red);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return AuthShell(child: FutureBuilder<UserScope>(
      future: _scope,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.data?.isPlatformAdmin != true) {
          return Text('schoolAdminOnly'.tr, style: TextStyle(color: p.ink));
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('schoolCatalog'.tr, style: TextStyle(
              color: p.ink, fontSize: 25, fontWeight: FontWeight.w800)),
            const SizedBox(height: 16),
            StreamBuilder<List<SchoolInfo>>(
              stream: OrgService.watchSchools(),
              builder: (context, schools) {
                if (schools.hasError) return Text('errSomethingWrong'.tr);
                if (!schools.hasData) return const Center(child: CircularProgressIndicator());
                if (schools.data!.isEmpty) return Text('authNoSchools'.tr);
                return Column(children: [
                  for (final school in schools.data!)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.account_balance_outlined, color: p.accent),
                      title: Text(school.name, style: TextStyle(color: p.ink)),
                      subtitle: Text('${schoolCountryLabel(school.countryCode)} · ${school.code}',
                        style: TextStyle(color: p.muted)),
                    ),
                ]);
              },
            ),
            const Divider(height: 24),
            Form(key: _key, child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthTextField(controller: _code, label: 'schoolCodeLabel'.tr,
                  icon: Icons.badge_outlined,
                  validate: (v) => RegExp(r'^[a-z0-9][a-z0-9-]{1,39}$')
                    .hasMatch(v.trim().toLowerCase()) ? null : 'schoolCodeInvalid'.tr),
                const SizedBox(height: 12),
                AuthTextField(controller: _name, label: 'schoolNameLabel'.tr,
                  icon: Icons.school_outlined),
                const SizedBox(height: 12),
                AuthTextField(controller: _country, label: 'schoolCountryCode'.tr,
                  icon: Icons.public_rounded,
                  validate: (value) => SchoolCountries.normalize(value).isEmpty
                    ? 'schoolCountryInvalid'.tr : null),
                const SizedBox(height: 16),
                FilledButton(onPressed: _saving ? null : _addSchool,
                  style: FilledButton.styleFrom(backgroundColor: p.button,
                    foregroundColor: Colors.white, minimumSize: const Size.fromHeight(50)),
                  child: Text('addSchool'.tr),
                ),
              ],
            )),
          ],
        );
      },
    ));
  }
}
