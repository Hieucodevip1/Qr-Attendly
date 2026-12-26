import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/models/ApiSchedule.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

class SchoolSchedulePanel extends StatefulWidget {
  final String uid, schoolId, role;
  final bool todayOnly;
  const SchoolSchedulePanel({super.key, required this.uid, required this.schoolId,
    required this.role, this.todayOnly = false});

  @override
  State<SchoolSchedulePanel> createState() => _SchoolSchedulePanelState();
}

class _SchoolSchedulePanelState extends State<SchoolSchedulePanel> {
  QrApiClient? _client;
  late Future<ApiSchedule> _future = _load();

  Future<ApiSchedule> _load() async {
    final uid = widget.uid;
    final auth = FirebaseAuth.instance;
    if (uid.isEmpty || auth.currentUser?.uid != uid) throw const QrApiException('ACCOUNT_CHANGED');
    _client ??= QrApiClient(baseUrl: RestApiConfig.baseUrl, tokenProvider: (refresh) async {
      final user = auth.currentUser;
      if (user == null || user.uid != uid) throw const QrApiException('ACCOUNT_CHANGED');
      final token = await user.getIdToken(refresh);
      if (auth.currentUser?.uid != uid) throw const QrApiException('ACCOUNT_CHANGED');
      return token;
    });
    final result = await _client!.schedule(schoolId: widget.schoolId, role: widget.role);
    if (auth.currentUser?.uid != uid) throw const QrApiException('ACCOUNT_CHANGED');
    return result;
  }

  @override
  void dispose() {
    _client?.close();
    super.dispose();
  }

  Widget _card(AuthPalette p, Widget child) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(color: p.panel, border: Border.all(color: p.border),
      borderRadius: BorderRadius.circular(18)),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return FutureBuilder<ApiSchedule>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _card(p, const LinearProgressIndicator());
        }
        final data = snapshot.data;
        if (snapshot.hasError || data == null) {
          final error = snapshot.error;
          final denied = error is QrApiException && (error.status == 401 || error.status == 403);
          return _card(p, Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text((denied ? 'apiScheduleDenied' : 'apiScheduleError').tr, style: TextStyle(color: p.muted)),
            TextButton(onPressed: () => setState(() => _future = _load()),
              child: Text('workspaceRefresh'.tr)),
          ]));
        }
        if (!data.connected) {
          return _card(p, Text('dashboardScheduleUnavailable'.tr, style: TextStyle(color: p.muted)));
        }
        final now = DateTime.now();
        final rows = data.sessions.where((s) {
          if (!widget.todayOnly) return true;
          final local = s.startAt.toLocal();
          return local.year == now.year && local.month == now.month && local.day == now.day;
        });
        final fmt = DateFormat('dd/MM/yyyy HH:mm');
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (data.demo) Container(
            margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(12)),
            child: Text('apiScheduleDemo'.tr, style: TextStyle(color: p.accent, fontWeight: FontWeight.w600)),
          ),
          Text('apiScheduleDeviceTime'.tr, style: TextStyle(color: p.muted, fontSize: 12)),
          const SizedBox(height: 9),
          if (rows.isEmpty) _card(p, Text('apiScheduleEmpty'.tr, style: TextStyle(color: p.muted))),
          for (final session in rows) Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _card(p, Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(12)),
                child: Icon(Icons.calendar_month_outlined, color: p.accent)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(session.title, style: TextStyle(color: p.ink, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text(session.room, style: TextStyle(color: p.muted)),
                const SizedBox(height: 4),
                Text('${fmt.format(session.startAt.toLocal())} – ${fmt.format(session.endAt.toLocal())}',
                  style: TextStyle(color: p.muted, fontSize: 12)),
              ])),
            ])),
          ),
          TextButton(onPressed: () => setState(() => _future = _load()),
            child: Text('workspaceRefresh'.tr)),
        ]);
      },
    );
  }
}
