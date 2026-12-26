import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/views/shared/SchoolWeekSchedule.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/models/ApiSchedule.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

class SchoolSchedulePanel extends StatefulWidget {
  final String uid, schoolId, role, schoolName;
  final bool todayOnly;
  const SchoolSchedulePanel({super.key, required this.uid, required this.schoolId,
    required this.role, this.todayOnly = false, this.schoolName = ''});

  @override
  State<SchoolSchedulePanel> createState() => _SchoolSchedulePanelState();
}

class _SchoolSchedulePanelState extends State<SchoolSchedulePanel> {
  QrApiClient? _client;
  int _weekOffset = 0;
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
  void didUpdateWidget(covariant SchoolSchedulePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid || oldWidget.schoolId != widget.schoolId ||
        oldWidget.role != widget.role || oldWidget.todayOnly != widget.todayOnly) {
      _client?.close();
      _client = null;
      _weekOffset = 0;
      _future = _load();
    }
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
        return SchoolWeekSchedule(
          key: ValueKey('${widget.schoolId}:${widget.role}:${data.weekStart ?? _weekOffset}'),
          schedule: data, schoolName: widget.schoolName, accountUid:widget.uid, todayOnly: widget.todayOnly,
          weekOffset: _weekOffset, onWeekChanged: _move,
          onRefresh: () => setState(() => _future = _load()),
        );
      },
    );
  }
}
