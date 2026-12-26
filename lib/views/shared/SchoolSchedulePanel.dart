import 'dart:async';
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
  int _weekOffset = 0, _generation=0;
  bool _loading=false,_quiet=false;
  Timer? _poll;
  late Future<ApiSchedule> _future;

  @override
  void initState(){
    super.initState();
    _future=_load();
    // Refresh the current-week student status while the route is visible;
    // other weeks and lecturer views retain their manual refresh.
    _poll=Timer.periodic(Duration(seconds:RestApiConfig.localDemo?20:60),(_){
      if(mounted&&widget.role=='student'&&_weekOffset==0&&ModalRoute.of(context)?.isCurrent==true){
        _refresh();
      }
    });
  }

  void _move(int offset)=>setState((){
    _weekOffset=offset;_quiet=false;_future=_load();
  });

  void _refresh(){
    if(!mounted||_loading)return;
    setState((){_quiet=true;_future=_load();});
  }

  Future<ApiSchedule> _load()async{
    final generation=++_generation;
    _loading=true;
    try{return await _request();}
    finally{if(generation==_generation)_loading=false;}
  }

  Future<ApiSchedule> _request() async {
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
      _quiet=false;
      _future = _load();
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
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
        if (snapshot.connectionState != ConnectionState.done && (!_quiet || !snapshot.hasData)) {
          return _card(p, const LinearProgressIndicator());
        }
        final data = snapshot.data;
        if (snapshot.hasError || data == null) {
          final error = snapshot.error;
          final denied = error is QrApiException && (error.status == 401 || error.status == 403);
          return _card(p, Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text((denied ? 'apiScheduleDenied' : 'apiScheduleError').tr, style: TextStyle(color: p.muted)),
            TextButton(onPressed: _refresh,style:TextButton.styleFrom(foregroundColor:p.accent),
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
          onRefresh: _refresh,
        );
      },
    );
  }
}
