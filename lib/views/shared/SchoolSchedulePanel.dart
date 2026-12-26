import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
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
  int _weekOffset = 0;
  static bool _zonesReady = false;
  void _move(int offset) => setState(() { _weekOffset = offset; _future = _load(); });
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
    final result = await _client!.schedule(schoolId: widget.schoolId, role: widget.role, weekOffset: _weekOffset);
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
        if (!_zonesReady) { tzdata.initializeTimeZones(); _zonesReady = true; }
        tz.Location? zone;
        try { if(data.timeZone != null) zone = tz.getLocation(data.timeZone!); } catch (_) {}
        DateTime localTime(DateTime date) => zone == null ? date.toLocal() : tz.TZDateTime.from(date, zone!);
        final now = localTime(DateTime.now());
        final rows = data.sessions.where((s) {
          if (!widget.todayOnly) return true;
          final local = localTime(s.startAt);
          return local.year == now.year && local.month == now.month && local.day == now.day;
        });
        final fmt = DateFormat('dd/MM/yyyy HH:mm');
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (data.demo || data.source == 'manual') Container(
            margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(12)),
            child: Text((data.demo ? 'apiScheduleDemo' : 'ttManual').tr, style: TextStyle(color: p.accent, fontWeight: FontWeight.w600)),
          ),
          if (!widget.todayOnly) _card(p, Row(children: [
            IconButton(tooltip: 'ttPrevious'.tr, onPressed: _weekOffset <= -12 ? null : () => _move(_weekOffset - 1),
              icon: const Icon(Icons.chevron_left)),
            Expanded(child: Column(children: [
              Text(data.weekStart ?? '', textAlign: TextAlign.center, style: TextStyle(color: p.ink, fontWeight: FontWeight.w700)),
              TextButton(onPressed: () => _move(0), child: Text('ttThisWeek'.tr)),
            ])),
            IconButton(tooltip: 'ttNext'.tr, onPressed: _weekOffset >= 12 ? null : () => _move(_weekOffset + 1),
              icon: const Icon(Icons.chevron_right)),
          ])),
          Text(zone == null ? 'apiScheduleDeviceTime'.tr : '${'ttSchoolTime'.tr}: ${data.timeZone}',
            style: TextStyle(color: p.muted, fontSize: 12)),
          if (data.truncated) Text('ttTruncated'.tr, style: TextStyle(color: p.muted)),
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
                Text([session.courseCode, session.room, session.semester].where((v) => v.isNotEmpty).join(' · '), style: TextStyle(color: p.muted)),
                const SizedBox(height: 4),
                Text('${fmt.format(localTime(session.startAt))} – ${fmt.format(localTime(session.endAt))}',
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
