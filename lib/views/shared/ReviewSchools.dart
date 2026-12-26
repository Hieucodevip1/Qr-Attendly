import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

typedef RequestDoc = QueryDocumentSnapshot<Map<String, dynamic>>;

class ReviewEntry extends StatefulWidget {
  final String uid;
  const ReviewEntry({super.key, required this.uid});
  @override
  State<ReviewEntry> createState() => _ReviewEntryState();
}

class _ReviewEntryState extends State<ReviewEntry> {
  late final permission = FirebaseFirestore.instance.collection('admins')
      .doc(widget.uid).get(const GetOptions(source: Source.server));

  @override
  Widget build(BuildContext context) => FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
    future: permission,
    builder: (context, snapshot) {
      final data = snapshot.data?.data();
      final platform = data?['role'] == 'platform_admin';
      final school = data?['schoolId'];
      if (!platform && (data?['role'] != 'admin' || school is! String || school.isEmpty)) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: OutlinedButton.icon(
          icon: const Icon(Icons.fact_check_outlined),
          label: Text('reviewSchools'.tr),
          style: OutlinedButton.styleFrom(foregroundColor: AuthPalette.of(context).accent),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => _ReviewSchools(school: platform ? null : school as String))),
        ),
      );
    },
  );
}

class _ReviewSchools extends StatefulWidget {
  final String? school;
  const _ReviewSchools({this.school});
  @override
  State<_ReviewSchools> createState() => _ReviewSchoolsState();
}

class _ReviewSchoolsState extends State<_ReviewSchools> {
  bool busy = false;
  late Future<List<RequestDoc>> rows = loadRows();

  Future<List<RequestDoc>> loadRows() async {
    Query<Map<String, dynamic>> query =
        FirebaseFirestore.instance.collectionGroup('membership_requests');
    if (widget.school != null) {
      query = query.where('schoolId', isEqualTo: widget.school);
    }
    final snapshot = await query.get(const GetOptions(source: Source.server));
    return snapshot.docs.where((doc) {
      final parts = doc.reference.path.split('/');
      return parts.length == 4 && parts.first == 'users' &&
          doc.data()['status'] == 'pending' &&
          ['lecturer','student'].contains(doc.data()['requestedRole']);
    }).toList();
  }

  String description(RequestDoc doc) {
    final data = doc.data();
    final role = data['requestedRole'] as String;
    return '${data['schoolId']} · ${role.tr}\nUID: ${doc.reference.parent.parent!.id}';
  }

  Future<void> decide(RequestDoc doc, bool approve) async {
    if (busy) return;
    final reviewer = FirebaseAuth.instance.currentUser?.uid;
    final owner = doc.reference.parent.parent!;
    if (reviewer == null || reviewer == owner.id) return;
    final action = (approve ? 'reviewApprove' : 'reviewReject').tr;
    final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(action),
      content: SelectableText(description(doc)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('cancel'.tr)),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
      ],
    ));
    if (!mounted || yes != true || busy) return;
    setState(() => busy = true);
    try {
      final batch = FirebaseFirestore.instance.batch();
      batch.update(doc.reference, {
        'status': approve ? 'approved' : 'rejected',
        'reviewedBy': reviewer, 'reviewedAt': FieldValue.serverTimestamp(),
      });
      if (approve) {
        batch.set(owner.collection('memberships').doc(doc.id), {
          'schoolId': doc.data()['schoolId'], 'role': doc.data()['requestedRole'],
          'status': 'active', 'approvedBy': reviewer,
          'approvedAt': FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
      if (mounted) setState(() => rows = loadRows());
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('workspaceActionFailed'.tr)));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return AuthShell(child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('reviewSchools'.tr, style: TextStyle(color: p.ink,
          fontWeight: FontWeight.w800, fontSize: 24)),
        const SizedBox(height: 12),
        Text('reviewUidHint'.tr, style: TextStyle(color: p.muted)),
        const SizedBox(height: 16),
        FutureBuilder<List<RequestDoc>>(
          future: rows,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done || busy) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) return Text('reviewLoadError'.tr);
            final docs = snapshot.data ?? <RequestDoc>[];
            if (docs.isEmpty) return Text('reviewNone'.tr);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final doc in docs) ...[
                Divider(color: p.border),
                SelectableText(description(doc), style: TextStyle(color: p.ink)),
                if (doc.reference.parent.parent!.id == FirebaseAuth.instance.currentUser?.uid)
                  Text('reviewSelf'.tr, style: TextStyle(color: p.muted))
                else Wrap(spacing: 10, children: [
                  FilledButton(onPressed: () => decide(doc, true),
                    style: FilledButton.styleFrom(backgroundColor: p.button, foregroundColor: Colors.white),
                    child: Text('reviewApprove'.tr)),
                  TextButton(onPressed: () => decide(doc, false),
                    style: TextButton.styleFrom(foregroundColor: Colors.red),
                    child: Text('reviewReject'.tr)),
                ]),
              ],
            ]);
          },
        ),
        TextButton.icon(onPressed: busy ? null : () => setState(() => rows = loadRows()),
          style: TextButton.styleFrom(foregroundColor: p.accent),
          icon: const Icon(Icons.refresh), label: Text('workspaceRefresh'.tr)),
      ],
    ));
  }
}
