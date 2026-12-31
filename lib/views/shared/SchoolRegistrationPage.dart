import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/school_countries.dart';
import 'package:qr_attendly/models/SchoolRegistration.dart';
import 'package:qr_attendly/services/SchoolRegistrationService.dart';
import 'package:qr_attendly/services/ReviewDecisionResult.dart';
import 'package:qr_attendly/views/shared/AuthSchoolPicker.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/AuthComponents.dart';

class SchoolRegistrationPage extends StatefulWidget {
  final String uid, email;
  const SchoolRegistrationPage({super.key, required this.uid, required this.email});

  @override
  State<SchoolRegistrationPage> createState() => _SchoolRegistrationPageState();
}

class _SchoolRegistrationPageState extends State<SchoolRegistrationPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _code = TextEditingController();
  final _website = TextEditingController();
  final _representative = TextEditingController();
  String _country = '';
  bool _busy = false;
  late Future<List<SchoolRegistrationDoc>> _requests =
      SchoolRegistrationService.listMine(widget.uid);

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    _website.dispose();
    _representative.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _form.currentState?.validate() != true) return;
    final registration = SchoolRegistration(
      schoolId: SchoolRegistration.normalizeId(_code.text),
      name: _name.text.trim(), countryCode: _country,
      website: _website.text.trim(), representativeName: _representative.text.trim(),
    );
    setState(() => _busy = true);
    try {
      await SchoolRegistrationService.submit(widget.uid, registration);
      if (!mounted) return;
      _name.clear();
      _code.clear();
      _website.clear();
      _representative.clear();
      setState(() {
        _country = '';
        _requests = SchoolRegistrationService.listMine(widget.uid);
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('schoolRegistrationSent'.tr)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('schoolRegistrationFailed'.tr)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _status(Object? status) {
    switch (status) {
      case 'approved': return 'schoolRegistrationApproved'.tr;
      case 'pending': return 'workspacePending'.tr;
      case 'rejected': return 'workspaceRejected'.tr;
      default: return 'workspaceUnknownStatus'.tr;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final codes = SchoolCountries.names.keys.toList()
      ..sort((a, b) => schoolCountryLabel(a).compareTo(schoolCountryLabel(b)));
    return PopScope(canPop: !_busy, child: AuthShell(child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('schoolRegister'.tr, style: TextStyle(color: p.ink,
          fontWeight: FontWeight.w800, fontSize: 25)),
        const SizedBox(height: 8),
        Text('schoolRegistrationHint'.tr, style: TextStyle(color: p.muted, height: 1.4)),
        const SizedBox(height: 18),
        Form(key: _form, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AuthTextField(controller: _name, label: 'schoolRegistrationName'.tr,
            icon: Icons.account_balance_outlined,
            validate: (v) => SchoolRegistration.validName(v) ? null : 'schoolRegistrationNameError'.tr),
          const SizedBox(height: 12),
          AuthTextField(controller: _code, label: 'schoolRegistrationCode'.tr,
            icon: Icons.tag_rounded,
            validate: (v) => SchoolRegistration.validId(SchoolRegistration.normalizeId(v))
                ? null : 'schoolRegistrationCodeError'.tr),
          Padding(padding: const EdgeInsets.only(top: 6, bottom: 12),
            child: Text('schoolRegistrationCodeHint'.tr, style: TextStyle(color: p.muted, fontSize: 12))),
          AuthChoiceField(label: 'schoolCountry'.tr, selected: _country,
            icon: Icons.public_rounded,
            options: {for (final code in codes) code: '${schoolCountryLabel(code)} ($code)'},
            changed: (v) => setState(() => _country = v ?? '')),
          const SizedBox(height: 12),
          AuthTextField(controller: _website, label: 'schoolRegistrationWebsite'.tr,
            icon: Icons.language_rounded, keyboard: TextInputType.url,
            validate: (v) => SchoolRegistration.validWebsite(v) ? null : 'schoolRegistrationWebsiteError'.tr),
          const SizedBox(height: 12),
          AuthTextField(controller: _representative, label: 'schoolRepresentative'.tr,
            icon: Icons.badge_outlined,
            validate: (v) => SchoolRegistration.validName(v) ? null : 'schoolRegistrationNameError'.tr),
          const SizedBox(height: 12),
          Text('${'email'.tr}: ${widget.email}', style: TextStyle(color: p.muted)),
          const SizedBox(height: 18),
          FilledButton(onPressed: _busy ? null : _submit,
            style: FilledButton.styleFrom(backgroundColor: p.button, foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(50)),
            child: _busy ? const SizedBox(width: 20, height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text('schoolRegistrationSubmit'.tr)),
        ])),
        const SizedBox(height: 26),
        Text('schoolRegistrationMine'.tr, style: TextStyle(color: p.ink,
          fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        FutureBuilder<List<SchoolRegistrationDoc>>(
          future: _requests,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
            if (snap.hasError) return Text('schoolRegistrationLoadError'.tr, style: TextStyle(color: p.muted));
            final rows = snap.data ?? <SchoolRegistrationDoc>[];
            if (rows.isEmpty) return Text('schoolRegistrationEmpty'.tr, style: TextStyle(color: p.muted));
            return Column(children: [
              for (final row in rows) ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(row.data()['status'] == 'approved' ? Icons.check_circle_outline
                  : Icons.assignment_outlined, color: p.accent),
                title: Text((row.data()['name'] ?? row.id).toString(), style: TextStyle(color: p.ink)),
                subtitle: Text('${row.id} · ${_status(row.data()['status'])}', style: TextStyle(color: p.muted)),
              ),
            ]);
          },
        ),
        TextButton(onPressed: _busy ? null : () => setState(() {
          _requests = SchoolRegistrationService.listMine(widget.uid);
        }), style: TextButton.styleFrom(foregroundColor: p.accent), child: Text('workspaceRefresh'.tr)),
      ],
    )));
  }
}

class SchoolRegistrationReview extends StatefulWidget {
  final String reviewer;
  const SchoolRegistrationReview({super.key, required this.reviewer});
  @override
  State<SchoolRegistrationReview> createState() => _SchoolRegistrationReviewState();
}

class _SchoolRegistrationReviewState extends State<SchoolRegistrationReview> {
  bool _busy = false;
  late Future<List<SchoolRegistrationDoc>> _rows =
      SchoolRegistrationService.listPending(widget.reviewer);

  String _detail(SchoolRegistrationDoc doc) {
    final d = doc.data();
    return '${d['name']} · ${doc.id}\n'
        '${schoolCountryLabel((d['countryCode'] ?? '').toString())}\n'
        '${'schoolRegistrationWebsite'.tr}: ${d['website']}\n'
        '${'schoolRepresentative'.tr}: ${d['representativeName']}\n'
        '${'email'.tr}: ${d['contactEmail']}\n'
        'UID: ${doc.reference.parent.parent!.id}';
  }

  Future<void> _decide(SchoolRegistrationDoc doc, bool approve) async {
    if (_busy || doc.reference.parent.parent!.id == widget.reviewer) return;
    setState(() => _busy = true);
    try {
      final action = (approve ? 'reviewApprove' : 'reviewReject').tr;
      final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: Text(action),
        content: SingleChildScrollView(child: Text(
          approve ? '${'schoolRegistrationReviewHint'.tr}\n\n${_detail(doc)}' : _detail(doc))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ));
      if (!mounted || yes != true) return;
      final result = await resolveReviewDecision(
        approve: approve,
        commit: () => SchoolRegistrationService.decide(widget.reviewer, doc, approve),
        readServerStatus: () async {
          if (FirebaseAuth.instance.currentUser?.uid != widget.reviewer) throw StateError('Account changed.');
          final fresh = await doc.reference.get(const GetOptions(source: Source.server));
          if (FirebaseAuth.instance.currentUser?.uid != widget.reviewer) throw StateError('Account changed.');
          return fresh.data()?['status'] as String?;
        },
      );
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != widget.reviewer) return;
      setState(() => _rows = SchoolRegistrationService.listPending(widget.reviewer));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.messageKey.tr)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return PopScope(canPop: !_busy, child: AuthShell(child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('schoolRegistrationReview'.tr, style: TextStyle(color: p.ink,
          fontWeight: FontWeight.w800, fontSize: 25)),
        const SizedBox(height: 10),
        Text('schoolRegistrationReviewHint'.tr, style: TextStyle(color: p.muted, height: 1.4)),
        const SizedBox(height: 16),
        FutureBuilder<List<SchoolRegistrationDoc>>(
          future: _rows,
          builder: (context, snap) {
            if (_busy || snap.connectionState != ConnectionState.done) return const LinearProgressIndicator();
            if (snap.hasError) return Text('schoolRegistrationLoadError'.tr, style: TextStyle(color: p.muted));
            final docs = snap.data ?? <SchoolRegistrationDoc>[];
            if (docs.isEmpty) return Text('reviewNone'.tr, style: TextStyle(color: p.muted));
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final doc in docs) ...[
                Divider(color: p.border),
                SelectableText(_detail(doc), style: TextStyle(color: p.ink, height: 1.4)),
                const SizedBox(height: 8),
                if (doc.reference.parent.parent!.id == widget.reviewer)
                  Text('reviewSelf'.tr, style: TextStyle(color: p.muted))
                else Wrap(spacing: 10, children: [
                  FilledButton(onPressed: () => _decide(doc, true),
                    style: FilledButton.styleFrom(backgroundColor: p.button, foregroundColor: Colors.white),
                    child: Text('reviewApprove'.tr)),
                  TextButton(onPressed: () => _decide(doc, false), child: Text('reviewReject'.tr),
                    style: TextButton.styleFrom(foregroundColor: Colors.red)),
                ]),
              ],
            ]);
          },
        ),
        TextButton(onPressed: _busy ? null : () => setState(() {
          _rows = SchoolRegistrationService.listPending(widget.reviewer);
        }), style: TextButton.styleFrom(foregroundColor: p.accent), child: Text('workspaceRefresh'.tr)),
      ],
    )));
  }
}
