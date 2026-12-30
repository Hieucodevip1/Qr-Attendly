import 'package:qr_attendly/services/WorkspaceRefresh.dart';
import 'package:qr_attendly/models/IndependentTerm.dart';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:qr_attendly/views/shared/SchoolWeekSchedule.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/models/ApiSchedule.dart';
import 'package:qr_attendly/services/QrApiClient.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';

class SchoolSchedulePanel extends StatefulWidget {
  final String uid, schoolId, role, schoolName;
  final bool todayOnly;
  final HomeScheduleHeaderBuilder? homeHeaderBuilder;
  final WorkspaceRefresh? refresh;
  final String? focusLessonId;
  final DateTime? focusStartAt;
  const SchoolSchedulePanel({super.key, required this.uid, required this.schoolId,
    required this.role, this.todayOnly = false, this.schoolName = '',this.focusLessonId,this.focusStartAt,this.refresh,this.homeHeaderBuilder});

  @override
  State<SchoolSchedulePanel> createState() => _SchoolSchedulePanelState();
}

class _SchoolSchedulePanelState extends State<SchoolSchedulePanel> {
  QrApiClient? _client;
  int _weekOffset = 0, _generation=0;
  bool _loading=false,_quiet=false,_focusPending=true,_archived=false;
  int? _currentTermWeek;
  Timer? _poll;
  ApiSchedule? _lastData;
  DateTime? _selectedDate;
  TimetableView _view = TimetableView.day;
  late Future<ApiSchedule> _future;

  @override
  void initState(){
    super.initState();
    widget.refresh?.add(_refresh);
    _future=_load();
    // Refresh the current-week student status while the route is visible;
    // other weeks and lecturer views retain their manual refresh.
    _poll=Timer.periodic(Duration(seconds:RestApiConfig.localDemo?20:60),(_){
      if(mounted&&widget.role=='student'&&!_archived&&(_currentTermWeek==null?_weekOffset==0:_weekOffset==_currentTermWeek)&&ModalRoute.of(context)?.isCurrent==true){
        _refresh();
      }
    });
  }

  void _move(int offset)=>setState((){
    _weekOffset=offset;_selectedDate=null;_quiet=false;_lastData=null;_future=_load();
  });

  void _selectDate(DateTime date,ApiSchedule data){
    final monday=DateTime.tryParse(data.weekStart??'');
    if(monday==null)return;
    final offset=academicWeekOffsetForDay(monday,date,_weekOffset);
    final weeks=data.termWeeks;
    if(weeks==null?offset.abs()>12:offset<0||offset>=weeks)return;
    setState((){
      _selectedDate=date;
      if(offset!=_weekOffset){_weekOffset=offset;_quiet=false;_lastData=null;_future=_load();}
    });
  }

  Future<void> _refresh()async{
    if(!mounted)return;
    if(!_loading)setState((){_quiet=true;_future=_load();});
    try{await _future;}catch(_){}
  }

  Future<ApiSchedule> _load()async{
    final generation=++_generation;
    _loading=true;
    try{
      final data=await _request(generation);
      if(mounted&&generation==_generation)_lastData=data;
      return data;
    }catch(e){
      if(generation==_generation&&workspaceAccessDenied(e))_lastData=null;
      rethrow;
    }
    finally{if(generation==_generation)_loading=false;}
  }

  Future<ApiSchedule> _request(int generation) async {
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
    final client=_client!,schoolId=widget.schoolId,role=widget.role;
    var result = await client.schedule(schoolId:schoolId,role:role,weekOffset:hasFixedTermCalendar(schoolId)&&(_focusPending||widget.todayOnly)?null:_weekOffset);
    if(mounted&&generation==_generation&&identical(client,_client)){
      if(result.termWeek!=null)_weekOffset=result.termWeek!;
      _archived=result.archived;_currentTermWeek=result.currentTermWeek;
    }
    if(_focusPending&&mounted&&generation==_generation&&identical(client,_client)){
      _focusPending=false;
      final target=widget.focusStartAt,week=DateTime.tryParse(result.weekStart??'');
      if(target!=null&&week!=null&&result.timeZone!=null){
        int? targetOffset;
        try{
          tzdata.initializeTimeZones();
          final local=tz.TZDateTime.from(target,tz.getLocation(result.timeZone!));
          final day=DateTime.utc(local.year,local.month,local.day);
          final monday=DateTime.utc(week.year,week.month,week.day);
          final offset=(day.difference(monday).inDays/7).floor();
          final candidate=_weekOffset+offset;
          if(offset!=0&&(result.termWeeks!=null?candidate>=0&&candidate<result.termWeeks!:candidate.abs()<=12))targetOffset=candidate;
        }catch(_){}
        if(targetOffset!=null){
          _weekOffset=targetOffset;
          result=await client.schedule(schoolId:schoolId,role:role,weekOffset:targetOffset);
        }
      }
    }
    if (auth.currentUser?.uid != uid) throw const QrApiException('ACCOUNT_CHANGED');
    return result;
  }

  @override
  void didUpdateWidget(covariant SchoolSchedulePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if(oldWidget.refresh!=widget.refresh){oldWidget.refresh?.remove(_refresh);widget.refresh?.add(_refresh);}
    if (oldWidget.uid != widget.uid || oldWidget.schoolId != widget.schoolId ||
        oldWidget.role != widget.role || oldWidget.todayOnly != widget.todayOnly) {
      _client?.close();
      _client = null;
      _weekOffset = 0;_lastData=null;_selectedDate=null;_view=TimetableView.day;
      _quiet=false;_focusPending=true;_archived=false;_currentTermWeek=null;
      _future = _load();
    }
  }

  @override
  void dispose() {
    widget.refresh?.remove(_refresh);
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

  Widget _withHomeHeader(Widget child) => widget.homeHeaderBuilder == null ? child :
    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      widget.homeHeaderBuilder!(null, null, null, false), child,
    ]);

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    return FutureBuilder<ApiSchedule>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done && (!_quiet || !snapshot.hasData)) {
          return _withHomeHeader(_card(p, const LinearProgressIndicator()));
        }
        final stale=snapshot.hasError&&!workspaceAccessDenied(snapshot.error)&&_quiet&&_lastData!=null;
        final data = stale?_lastData:snapshot.data;
        if ((snapshot.hasError&&!stale) || data == null) {
          final error = snapshot.error;
          final denied = error is QrApiException && (error.status == 401 || error.status == 403);
          return _withHomeHeader(_card(p, Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text((denied ? 'apiScheduleDenied' : 'apiScheduleError').tr, style: TextStyle(color: p.muted)),
            TextButton(onPressed: _refresh,style:TextButton.styleFrom(foregroundColor:p.accent),
              child: Text('workspaceRefresh'.tr)),
          ])));
        }
        if (!data.connected) {
          return _withHomeHeader(_card(p, Text('dashboardScheduleUnavailable'.tr, style: TextStyle(color: p.muted))));
        }
        final panel=SchoolWeekSchedule(
          key: ValueKey('${widget.schoolId}:${widget.role}:${data.weekStart ?? _weekOffset}'),
          schedule: data, schoolName: widget.schoolName, accountUid:widget.uid, todayOnly: widget.todayOnly,
          weekOffset: _weekOffset, onWeekChanged: _move,focusLessonId:widget.focusLessonId,
          showManualRefresh:widget.refresh==null||MediaQuery.sizeOf(context).width>=700,
          homeHeaderBuilder: widget.homeHeaderBuilder,
          view: _view, onViewChanged: (view) => setState(() => _view = view),
          onRefresh: _refresh,selectedDate:_selectedDate,onDateSelected:(date)=>_selectDate(date,data),
        );
        if(!stale)return panel;
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          _card(p,Text(Get.locale?.languageCode=='vi'?'Chưa cập nhật được. Đang hiển thị lịch đã tải trước đó.':
            'Could not refresh. Showing the previously loaded timetable.')),
          panel,
        ]);
      },
    );
  }
}
