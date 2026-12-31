import 'dart:async';
import 'package:qr_attendly/models/AttendanceSession.dart';
import 'package:flutter/material.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:qr_attendly/models/ApiSchedule.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/views/shared/AttendancePages.dart';
import 'package:qr_attendly/views/shared/AttendanceRecordsPage.dart';
import 'package:qr_attendly/views/shared/LeaveRequestsPage.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';
import 'package:qr_attendly/services/SchoolInboxService.dart';
import 'package:qr_attendly/views/shared/LessonReminderTile.dart';
import 'package:qr_attendly/views/shared/LessonChangePages.dart';

/// Calendar navigation uses civil dates in the school's timezone; academic
/// week offsets are zero-based for fixed terms and relative otherwise.
int academicWeekOffsetForDay(DateTime monday,DateTime selected,int currentOffset){
  final base=DateTime.utc(monday.year,monday.month,monday.day);
  final day=DateTime.utc(selected.year,selected.month,selected.day);
  return currentOffset+(day.difference(base).inDays/7).floor();
}

String _attendanceLessonContext(ApiScheduleSession session,DateTime start,DateTime end,String schoolName){
  final date=DateFormat('dd/MM HH:mm'),sameDay=start.year==end.year&&start.month==end.month&&start.day==end.day;
  final time='${date.format(start)} – ${sameDay?DateFormat('HH:mm').format(end):date.format(end)}';
  return [session.sectionCode,session.room,time,schoolName].where((value)=>value.isNotEmpty).join(' · ');
}

enum TimetableView { day, week, month }

typedef HomeScheduleHeaderBuilder = Widget Function(ApiScheduleSession? next,
    DateTime? localStart, DateTime? localEnd, bool available);

/// Renders only the timetable returned by the authorized REST endpoint.
/// This widget has no Firestore or Auth dependency, so navigation and layout
/// can be tested without a Firebase instance.
class SchoolWeekSchedule extends StatefulWidget {
  final ApiSchedule schedule;
  final String schoolName, accountUid;
  final bool todayOnly,showManualRefresh;
  final String? focusLessonId;
  final int weekOffset;
  final ValueChanged<int> onWeekChanged;
  final VoidCallback onRefresh;
  final DateTime? now, selectedDate;
  final ValueChanged<DateTime>? onDateSelected;
  final HomeScheduleHeaderBuilder? homeHeaderBuilder;
  final TimetableView? view;
  final ValueChanged<TimetableView>? onViewChanged;

  const SchoolWeekSchedule({super.key, required this.schedule,
    this.schoolName = '', this.accountUid = '', this.todayOnly = false,this.showManualRefresh=true, required this.weekOffset,
    required this.onWeekChanged, required this.onRefresh, this.now,this.focusLessonId,this.selectedDate,this.onDateSelected,this.view,this.onViewChanged,this.homeHeaderBuilder});

  @override
  State<SchoolWeekSchedule> createState() => _SchoolWeekScheduleState();
}

class _SchoolWeekScheduleState extends State<SchoolWeekSchedule> {
  static bool zonesReady = false;
  static const dayKeys = ['ttMon', 'ttTue', 'ttWed', 'ttThu', 'ttFri', 'ttSat', 'ttSun'];
  late DateTime? selectedDay=widget.selectedDate==null?null:_day(widget.selectedDate!);
  TimetableView _localView = TimetableView.day;
  TimetableView get _view => widget.view ?? _localView;
  void _switchView(TimetableView view) {
    if (widget.onViewChanged != null) {
      widget.onViewChanged!(view);
    } else {
      setState(() => _localView = view);
    }
  }
  String _localized(String vi, String en) => Get.locale?.languageCode == 'vi' ? vi : en;
  void _selectCalendarDay(DateTime day, DateTime monday) {
    day = _day(day);
    if (widget.onDateSelected != null) {
      widget.onDateSelected!(day);
    } else if (academicWeekOffsetForDay(monday, day, widget.weekOffset) == widget.weekOffset) {
      setState(() => selectedDay = day);
    } else {
      widget.onWeekChanged(academicWeekOffsetForDay(monday, day, widget.weekOffset));
    }
  }
  final _serverClock = Stopwatch()..start();
  Timer? _attendanceTimer;
  DateTime get _attendanceNow => widget.now ??
    widget.schedule.serverNow?.add(_serverClock.elapsed) ?? DateTime.now().toUtc();

  @override
  void initState() {
    super.initState();
    if (widget.now == null) {
      _attendanceTimer = Timer.periodic(const Duration(seconds: 10), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void didUpdateWidget(covariant SchoolWeekSchedule oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.schedule != widget.schedule) _serverClock.reset();
    if(widget.selectedDate!=oldWidget.selectedDate)selectedDay=widget.selectedDate==null?null:_day(widget.selectedDate!);
  }

  @override
  void dispose() {
    _attendanceTimer?.cancel();
    _serverClock.stop();
    super.dispose();
  }

  Future<void> _openAttendance(ApiScheduleSession row) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
      AttendanceLecturerPage(uid: widget.accountUid, schoolId: widget.schedule.schoolId,
        lessonId: row.id, lessonTitle: row.title,lessonContext:_attendanceLessonContext(row,
          _schoolTime(row.startAt,_zone()),_schoolTime(row.endAt,_zone()),widget.schoolName))));
    if (mounted) widget.onRefresh();
  }

  Widget? _attendanceAction(AuthPalette p, ApiScheduleSession row) {
    if (widget.schedule.archived || row.cancelled || row.pendingReview || widget.schedule.role != 'lecturer' || widget.accountUid.isEmpty ||
        widget.schedule.serverNow == null || row.attendance == null) return null;
    final phase = row.attendance!.phase(_attendanceNow);
    final key = switch (phase) {
      AttendancePhase.active => 'attShowQr',
      AttendancePhase.ready => 'attOpen',
      AttendancePhase.supplemental => 'attOpenSupplemental',
      AttendancePhase.early => 'attTooEarly',
      AttendancePhase.ended => 'attEnded',
    };
    if (phase == AttendancePhase.early || phase == AttendancePhase.ended) {
      return Text(key.tr, style: TextStyle(color: p.muted, fontSize: 12));
    }
    return FilledButton(
      key: ValueKey('tt-attendance-${row.id}'),
      onPressed: () => _openAttendance(row),
      style: FilledButton.styleFrom(backgroundColor: p.button, foregroundColor: Colors.white),
      child: Text(key.tr, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
    );
  }

  DateTime _day(DateTime value) => DateTime.utc(value.year, value.month, value.day);
  DateTime _calendarDate(DateTime value) => DateTime(value.year, value.month, value.day);
  DateTime _schoolTime(DateTime instant, tz.Location? zone) =>
      zone == null ? instant.toLocal() : tz.TZDateTime.from(instant, zone);
  tz.Location? _zone() {
    if (!zonesReady) {
      tzdata.initializeTimeZones();
      zonesReady = true;
    }
    final name = widget.schedule.timeZone;
    if (name == null) return null;
    try { return tz.getLocation(name); } catch (_) { return null; }
  }

  Future<void> _pickWeek(int weeks)async{
    final selected=await showModalBottomSheet<int>(context:context,showDragHandle:true,builder:(ctx)=>SafeArea(
      child:Padding(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
          Text(Get.locale?.languageCode=='vi'?'Chọn tuần học':'Choose academic week',
            style:Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height:12),
          Flexible(child:SingleChildScrollView(child:Wrap(spacing:8,runSpacing:8,children:[
            for(var week=0;week<weeks;week++)_calendarChip(AuthPalette.of(ctx),
              label:'${week+1}',selected:week==widget.weekOffset,
              onSelected:(_)=>Navigator.pop(ctx,week)),
          ]))),
        ],
      )),
    ));
    if(mounted&&selected!=null)widget.onWeekChanged(selected);
  }

  Future<void> _pickDay(DateTime monday,DateTime activeDay)async{
    final weeks=widget.schedule.termWeeks,offset=widget.weekOffset;
    final first=monday.add(Duration(days:7*((weeks==null?-12:0)-offset)));
    final last=monday.add(Duration(days:7*((weeks==null?12:weeks-1)-offset)+6));
    DateTime civil(DateTime d)=>DateTime(d.year,d.month,d.day);
    final chosen=await showDatePicker(context:context,initialDate:civil(activeDay),
      firstDate:civil(first),lastDate:civil(last),
      helpText:Get.locale?.languageCode=='vi'?'Chọn ngày học':'Choose timetable date');
    if(!mounted||chosen==null)return;
    final day=_day(chosen);
    if(widget.onDateSelected!=null){widget.onDateSelected!(day);return;}
    if(academicWeekOffsetForDay(monday,day,offset)==offset)setState(()=>selectedDay=day);
    else widget.onWeekChanged(academicWeekOffsetForDay(monday,day,offset));
  }

  Widget _panel(AuthPalette p, Widget child, {EdgeInsets padding = const EdgeInsets.all(14)}) =>
      V2Panel(padding:padding,child:child);

  Widget _banner(AuthPalette p, String text) => Container(
    margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: p.accentSoft, borderRadius: BorderRadius.circular(12)),
    child: Text(text, style: TextStyle(color: p.accent, fontWeight: FontWeight.w600)));

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final schedule = widget.schedule;
    final zone = _zone();
    DateTime local(DateTime value) => _schoolTime(value, zone);
    final today = _day(local(widget.now ?? DateTime.now()));
    final parsed = DateTime.tryParse(schedule.weekStart ?? '');
    final monday = parsed == null
      ? today.subtract(Duration(days: today.weekday - DateTime.monday)).add(Duration(days: 7 * widget.weekOffset))
      : _day(parsed);
    final days = List.generate(7, (i) => monday.add(Duration(days: i)));
    final rows = schedule.displaySessions..sort((a,b) => a.startAt.compareTo(b.startAt));
    final byDay = <DateTime, List<ApiScheduleSession>>{
      for (final date in days) date: rows.where((row) => _day(local(row.startAt)) == date).toList(),
    };
    DateTime? focusedDay;
    if(widget.focusLessonId!=null){
      for(final row in rows){if(row.id==widget.focusLessonId){focusedDay=_day(local(row.startAt));break;}}
    }
    final activeDay = widget.todayOnly ? today :
      (days.contains(selectedDay) ? selectedDay! : days.contains(focusedDay)?focusedDay!:
        days.contains(today) ? today :
        days.firstWhere((date) => byDay[date]!.isNotEmpty, orElse: () => monday));
    final visibleRows = rows.where((row) => _day(local(row.startAt)) == activeDay).toList();
    // A home preview uses only authorized sessions in the school's civil day.
    // A missing or ended lesson must not produce a fictional countdown.
    ApiScheduleSession? nextLesson;
    if (widget.homeHeaderBuilder != null) {
      for (final row in visibleRows) {
        if (!row.cancelled && !row.pendingReview && row.startAt.isAfter(_attendanceNow)) {
          nextLesson = row;
          break;
        }
      }
    }
    final years = rows.map((row) => row.academicYear).where((s) => s.isNotEmpty).toSet();
    final terms = rows.map((row) => row.semester).where((s) => s.isNotEmpty).toSet();
    final weeks = rows.map((row) => row.academicWeek).whereType<int>().toSet();
    final term = [
      if (years.length == 1) years.single,
      if (terms.length == 1) terms.single,
      if (weeks.length == 1) '${'ttAcademicWeek'.tr} ${weeks.single}',
      if (years.length > 1 || terms.length > 1) 'ttMultipleTerms'.tr,
    ].join(' · ');
    final timeLabel = zone == null ? 'apiScheduleDeviceTime'.tr :
      '${'ttSchoolTime'.tr}: ${schedule.timeZone}';

    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= 650 && MediaQuery.textScalerOf(context).scale(1) <= 1.5;
      final showWeek = _view == TimetableView.week && !widget.todayOnly;
    final showMonth = _view == TimetableView.month && !widget.todayOnly;
    final showGrid = wide && showWeek;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.homeHeaderBuilder != null)
          widget.homeHeaderBuilder!(nextLesson, nextLesson == null ? null : local(nextLesson.startAt),
            nextLesson == null ? null : local(nextLesson.endAt), true),
        if(schedule.demo) ...[
          _banner(p,'apiScheduleDemo'.tr),
          if(schedule.archived)_banner(p,'independentArchived'.tr),
        ]else if(schedule.termWeeks!=null)
          _banner(p,(schedule.archived?'independentArchived':'independentDisclaimer').tr)
        else if (schedule.source == 'manual')
          _banner(p,'ttManual'.tr),
        if (!widget.todayOnly)...[
          V2Panel(child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            V2Heading(title:_localized('Học kỳ','Semester'),subtitle:term.isEmpty?null:term,
              leading:const V2IconBox(icon:Icons.calendar_month_outlined)),
            if(schedule.termWeeks!=null)...[
              const SizedBox(height:7),
              Text('${'ttAcademicWeek'.tr} ${widget.weekOffset+1}/${schedule.termWeeks}',
                style:TextStyle(color:p.muted,fontSize:12,fontWeight:FontWeight.w600)),
            ],
            const SizedBox(height:10),
            V2Tabs(tabs:[
              V2Tab(key:const Key('tt-view-day'),label:_localized('Ngày','Day'),
                selected:_view==TimetableView.day,onTap:()=>_switchView(TimetableView.day)),
              V2Tab(key:const Key('tt-toggle-grid'),label:_localized('Tuần','Week'),
                selected:showWeek,onTap:()=>_switchView(showWeek?TimetableView.day:TimetableView.week)),
              V2Tab(key:const Key('tt-view-month'),label:_localized('Tháng','Month'),
                selected:showMonth,onTap:()=>_switchView(TimetableView.month)),
            ]),
          ])),
          const SizedBox(height:10),
          _panel(p, Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children: [
            IconButton(key: const Key('tt-prev-week'), tooltip: 'ttPrevious'.tr,
              onPressed: widget.weekOffset <= (schedule.termWeeks!=null?0:-12) ? null : () => widget.onWeekChanged(widget.weekOffset - 1),
              icon: Icon(Icons.chevron_left, color: p.accent)),
            Expanded(child:TextButton(key:const Key('tt-date-range'),onPressed:()=>_pickDay(monday,activeDay),child:Text(
              '${DateFormat('dd/MM').format(monday)} – ${DateFormat('dd/MM/yyyy').format(days.last)}',
              textAlign:TextAlign.center,style:TextStyle(color:p.ink,fontWeight:FontWeight.w800)))),
            IconButton(key: const Key('tt-next-week'), tooltip: 'ttNext'.tr,
              onPressed: widget.weekOffset >= (schedule.termWeeks!=null?schedule.termWeeks!-1:12) ? null : () => widget.onWeekChanged(widget.weekOffset + 1),
              icon: Icon(Icons.chevron_right, color: p.accent)),
          ]),
          Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
            TextButton(key: const Key('tt-this-week'), onPressed: () {
              setState(() => selectedDay = null);
              widget.onWeekChanged(schedule.currentTermWeek??0);
            }, style:TextButton.styleFrom(foregroundColor:p.accent),child: Text('ttThisWeek'.tr)),
            TextButton.icon(key:const Key('tt-pick-date'),onPressed:()=>_pickDay(monday,activeDay),
              icon:const Icon(Icons.calendar_today_outlined),
              label:Text(Get.locale?.languageCode=='vi'?'Chọn ngày':'Choose date')),
            if(schedule.termWeeks!=null)TextButton.icon(key:const Key('tt-choose-week'),
              onPressed:()=>_pickWeek(schedule.termWeeks!),icon:const Icon(Icons.date_range_outlined),
              label:Text('${'ttAcademicWeek'.tr} ${widget.weekOffset+1}')),
          ]),
          if (showMonth)
            CalendarDatePicker(
              key: ValueKey('tt-month-${activeDay.year}-${activeDay.month}'),
              initialDate: DateTime(activeDay.year, activeDay.month, activeDay.day),
              firstDate: _calendarDate(monday.add(Duration(days: 7 *
                ((schedule.termWeeks == null ? -12 : 0) - widget.weekOffset)))),
              lastDate: _calendarDate(monday.add(Duration(days: 7 *
                ((schedule.termWeeks == null ? 12 : schedule.termWeeks! - 1) - widget.weekOffset) + 6))),
              onDateChanged: (date) => _selectCalendarDay(date, monday),
            )
          else if (!showWeek) LayoutBuilder(builder: (context, bounds) {
            // Seven 44px targets with 3px gaps fit the V2 phone layout.
            // At higher text scales or very narrow widths use two safe rows.
            final columns = WorkspaceLayout.weekDayColumns(
              bounds.maxWidth, MediaQuery.textScalerOf(context).scale(1));
            const gap = 3.0;
            final width = (bounds.maxWidth - gap * (columns - 1)) / columns;
            return Wrap(spacing: gap, runSpacing: gap, children: [
              for (var i=0; i<days.length; i++) SizedBox(width: width,
                child: _dayTile(p, days[i], dayKeys[i].tr, byDay[days[i]]!.length,
                  activeDay == days[i], today == days[i])),
            ]);
          }),
        ]), padding: const EdgeInsets.all(9)),
          const SizedBox(height:12),
        ],
        Text(timeLabel, style: TextStyle(color: p.muted, fontSize: 12)),
        if (schedule.truncated) Padding(padding: const EdgeInsets.only(top: 4),
          child: Text('ttTruncated'.tr, style: TextStyle(color: p.muted))),
        if(schedule.schoolSyncStale)
          _banner(p,'schoolApiStale'.tr),
        if(schedule.reviewTruncated||schedule.reviewUnavailable)
          _banner(p,(schedule.reviewUnavailable?'ttReviewUnavailable':'ttReviewTruncated').tr),
        const SizedBox(height: 12),
        if (showGrid)
          _weekGrid(p, days, byDay, today, local, timeLabel)
        else if (showWeek) ...[
          for (final day in days) ...[
            Padding(padding: const EdgeInsets.only(top: 10, bottom: 8),
              child: Text('${dayKeys[day.weekday - 1].tr}, ${DateFormat('dd/MM').format(day)}',
                style: TextStyle(color: p.ink, fontWeight: FontWeight.w800))),
            if (byDay[day]!.isEmpty)
              _panel(p, Text('ttNoDaySessions'.tr, style: TextStyle(color: p.muted))),
            for (final row in byDay[day]!)
              Padding(padding: const EdgeInsets.only(bottom: 10),
                child: _sessionTile(p, row, local, timeLabel)),
          ],
        ]
        else ...[
          if (!widget.todayOnly) Row(children: [
            Expanded(child: Text('${dayKeys[activeDay.weekday - 1].tr}, ${DateFormat('dd/MM/yyyy').format(activeDay)}',
              style: TextStyle(color: p.ink, fontSize: 17, fontWeight: FontWeight.w800))),
            Text('${visibleRows.length} ${'ttSessions'.tr}', style: TextStyle(color: p.muted, fontSize: 12)),
          ]),
          if (!widget.todayOnly) const SizedBox(height: 10),
          if (visibleRows.isEmpty) V2DataState(icon:Icons.event_available_outlined,title:'ttNoDaySessions'.tr),
          for (final row in visibleRows) Padding(padding: const EdgeInsets.only(bottom: 10),
            child: _sessionTile(p, row, local, timeLabel)),
        ],
        if(widget.showManualRefresh)TextButton.icon(onPressed: widget.onRefresh,style:TextButton.styleFrom(foregroundColor:p.accent), icon: const Icon(Icons.refresh),
          label: Text('workspaceRefresh'.tr)),
      ]);
    });
  }

  // Week-picker buttons use the same V2 palette; independent real week
  // numbers stay selectable via the original bottom sheet flow.
  ChoiceChip _calendarChip(AuthPalette p,{required String label,
      required bool selected,required ValueChanged<bool> onSelected})=>ChoiceChip(
    label:Text(label),selected:selected,onSelected:onSelected,
    selectedColor:p.accentSoft,backgroundColor:p.panel,
    labelStyle:TextStyle(color:selected?p.accent:p.muted,fontWeight:FontWeight.w600),
    showCheckmark:false,side:BorderSide(color:p.border),
    shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(8)));

  Widget _dayTile(AuthPalette p, DateTime day, String label, int count, bool selected, bool today) {
    final color = selected ? Colors.white : p.ink;
    return Semantics(button: true, selected: selected,
      label: '$label ${DateFormat('dd/MM/yyyy').format(day)}, $count ${'ttSessions'.tr}',
      child: Material(color: selected ? p.button : today ? p.accentSoft : p.field,
        borderRadius: BorderRadius.circular(12), clipBehavior: Clip.antiAlias,
        child: InkWell(key: ValueKey('tt-day-${day.weekday}'),
          onTap: () => setState(() => selectedDay = day),
          child: Padding(padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 1),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(color: selected ? Colors.white : p.muted, fontSize: 10)),
              const SizedBox(height: 4),
              Text('${day.day}', style: TextStyle(color: color, fontWeight: FontWeight.w800)),
              const SizedBox(height: 5),
              Container(width: 5, height: 5, decoration: BoxDecoration(
                color: count == 0 ? Colors.transparent : selected ? Colors.white : p.accent,
                shape: BoxShape.circle)),
            ]),
          )),
      ));
  }

  Widget _sessionTile(AuthPalette p, ApiScheduleSession row, DateTime Function(DateTime) local,
      String timeLabel, {bool compact = false}) {
    final start = local(row.startAt), end = local(row.endAt);
    final peers=widget.schedule.conflictingTitles(row);
    final hasConflict=row.pendingReview||peers.isNotEmpty;
    final fmt = DateFormat('HH:mm');
    final period = _period(row);
    final metadata = [row.room, if (period.isNotEmpty) period].where((s) => s.isNotEmpty).join(' · ');
    final title = Text(row.title, style: TextStyle(color: p.ink, fontWeight: FontWeight.w800,
      fontSize: compact ? 13 : 15));
    final info = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      title,
      if (metadata.isNotEmpty) ...[const SizedBox(height: 5), Text(metadata, style: TextStyle(color: p.muted, fontSize: 12))],
      if (row.lecturerName.isNotEmpty) ...[const SizedBox(height: 5),
        Text(row.lecturerName, style: TextStyle(color: p.muted, fontSize: 12))],
      if (!compact && row.sectionCode.isNotEmpty) ...[const SizedBox(height: 5),
        Text(row.sectionCode, style: TextStyle(color: p.accent, fontSize: 11, fontWeight: FontWeight.w600))],
      if(row.cancelled||row.isMakeup)...[
        const SizedBox(height:5),Text((row.cancelled?'lessonCancelled':'lessonMakeup').tr,
          style:TextStyle(color:row.cancelled?Colors.red:p.accent,fontWeight:FontWeight.w700)),
      ],
      if(hasConflict)...[
        const SizedBox(height:6),
        Text(peers.isNotEmpty?"⚠ ${'ttConflictWith'.tr} ${peers.join(', ')}":"⚠ ${'ttConflictGeneric'.tr}",
          key:ValueKey('tt-conflict-${row.id}'),style:TextStyle(color:Theme.of(context).colorScheme.error,fontWeight:FontWeight.w700,fontSize:12)),
        if(row.pendingReview)Text('ttConflictPending'.tr,style:TextStyle(color:p.muted,fontSize:11)),
      ],
      if(widget.schedule.role=='student'&&!row.cancelled&&!row.pendingReview)...[
        const SizedBox(height:7),
        _StudentStatusBadge(key:ValueKey('tt-student-status-${row.id}'),attendance:row.studentAttendance,
          now:_attendanceNow,startAt:row.startAt,endAt:row.endAt),
      ],
    ]);
    final clock = Container(padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(color: p.field, borderRadius: BorderRadius.circular(11)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(fmt.format(start), style: TextStyle(color: p.ink,fontSize:14,fontWeight:FontWeight.w700)),
        const SizedBox(height: 3), Text(fmt.format(end), style: TextStyle(color: p.muted, fontSize: 11)),
        if (_day(start) != _day(end)) Text(DateFormat('dd/MM').format(end),
          style: TextStyle(color: p.muted, fontSize: 10)),
      ]));
    final detail = InkWell(key: ValueKey('tt-session-${row.id}'),
        onTap: row.pendingReview?null:() async {
          await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
            SchoolSessionDetail(session: row, archived:widget.schedule.archived, schoolName: widget.schoolName, role: widget.schedule.role,
              schoolId:widget.schedule.schoolId,accountUid:widget.accountUid,
              start: start, end: end, timeLabel: timeLabel,timeZone:widget.schedule.timeZone??'',
              serverNow: widget.schedule.serverNow == null ? null : _attendanceNow, now: widget.now,weekOffset:widget.weekOffset,currentTermWeek:widget.schedule.currentTermWeek)));
          if (mounted) widget.onRefresh();
        },
        child: Padding(padding: EdgeInsets.all(compact ? 9 : 12),
          child: widget.homeHeaderBuilder!=null ? Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[
              Icon(Icons.schedule_rounded,color:p.muted,size:14),const SizedBox(width:6),
              Expanded(child:Text('${fmt.format(start)} – ${fmt.format(end)}',style:TextStyle(color:p.muted,fontSize:12))),
              if(row.cancelled)V2Badge(label:'lessonCancelled'.tr,color:p.danger)
              else if(row.pendingReview)V2Badge(label:'ttConflictPending'.tr,color:p.warning)
              else V2Badge(label:row.startAt.isAfter(_attendanceNow)?_localized('Sắp tới','Upcoming'):
                row.endAt.isBefore(_attendanceNow)?_localized('Đã học','Ended'):_localized('Đang diễn ra','In progress'),
                color:row.endAt.isBefore(_attendanceNow)?p.success:p.accent),
            ]),
            const SizedBox(height:10),title,
            if(row.room.isNotEmpty)...[
              const SizedBox(height:8),Row(children:[Icon(Icons.location_on_outlined,color:p.muted,size:15),
                const SizedBox(width:6),Expanded(child:Text(row.room,style:TextStyle(color:p.muted,fontSize:12)))]),
            ],
            if(hasConflict)Text(peers.isNotEmpty?'⚠ ${'ttConflictWith'.tr} ${peers.join(', ')}':'ttConflictGeneric'.tr,
              key:ValueKey('tt-conflict-${row.id}'),style:TextStyle(color:p.danger,fontSize:12)),
            if(widget.schedule.role=='student'&&row.studentAttendance!=null&&!row.cancelled&&!row.pendingReview)
              Padding(padding:const EdgeInsets.only(top:7),child:Align(alignment:Alignment.centerLeft,child:
                _StudentStatusBadge(key:ValueKey('tt-student-status-${row.id}'),attendance:row.studentAttendance,
                  now:_attendanceNow,startAt:row.startAt,endAt:row.endAt))),
          ]) : compact || MediaQuery.textScalerOf(context).scale(1) > 1.5
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            clock, const SizedBox(height: 8), info,
            if(!row.pendingReview)Align(alignment: Alignment.centerRight, child: Icon(Icons.chevron_right, color: p.accent, size: 18)),
          ]) : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            clock, const SizedBox(width: 11), Expanded(child: info),
            if(!row.pendingReview)Icon(Icons.chevron_right_rounded, color: p.accent, size: 20),
          ])));
    final action = _attendanceAction(p, row);
    final courseColors = [p.accent, const Color(0xFF188D79), const Color(0xFFBB7A24),
      const Color(0xFF7B61C8), const Color(0xFF0785BA)];
    final courseKey = row.courseCode.isEmpty ? row.title : row.courseCode;
    final stripe = hasConflict ? Theme.of(context).colorScheme.error :
      courseColors[courseKey.codeUnits.fold<int>(0, (sum, unit) => sum + unit) % courseColors.length];
    return Material(color: p.panel, shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(V2Design.cardRadius), side: BorderSide(color: p.border)),
      clipBehavior: Clip.antiAlias,
      child: Container(decoration: BoxDecoration(border: Border(left: BorderSide(color: stripe, width: 4))),
        child: action == null ? detail : LayoutBuilder(builder: (context, bounds) {
        final trailing = Padding(padding: const EdgeInsets.fromLTRB(10, 0, 12, 8), child: action);
        if (!compact && bounds.maxWidth >= 520) {
          return Row(children: [Expanded(child: detail), trailing]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          detail, Align(alignment: Alignment.centerRight, child: trailing),
        ]);
      })));
  }

  Widget _weekGrid(AuthPalette p, List<DateTime> days,
      Map<DateTime, List<ApiScheduleSession>> byDay, DateTime today,
      DateTime Function(DateTime) local, String timeLabel) =>
    SingleChildScrollView(scrollDirection: Axis.horizontal,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i=0; i<days.length; i++) SizedBox(width: 150, child: Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(
              color: days[i] == today ? p.accentSoft : p.panel, borderRadius: BorderRadius.circular(10)),
              child: Column(children: [
                Text(dayKeys[i].tr, style: TextStyle(color: p.ink, fontWeight: FontWeight.w700)),
                Text(DateFormat('dd/MM').format(days[i]), style: TextStyle(color: p.muted)),
              ])),
            const SizedBox(height: 8),
            if (byDay[days[i]]!.isEmpty) Text('ttNoDaySessions'.tr,
              textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 12)),
            for (final row in byDay[days[i]]!) Padding(padding: const EdgeInsets.only(bottom: 8),
              child: _sessionTile(p, row, local, timeLabel, compact: true)),
          ]),
        )),
      ]));
}

String _period(ApiScheduleSession session) {
  final first = session.periodStart, last = session.periodEnd;
  if (first == null || last == null) return '';
  return '${'ttPeriod'.tr} ${first == last ? first : '$first–$last'}';
}

/// Explicit colors instead of the legacy global outlined/text theme. Text
/// alone conveys the status, so color is not required to understand it.
class _StudentStatusBadge extends StatelessWidget {
  final StudentLessonAttendance? attendance;
  final DateTime now,startAt,endAt;
  const _StudentStatusBadge({super.key,required this.attendance,required this.now,required this.startAt,required this.endAt});
  @override
  Widget build(BuildContext context){
    final p=AuthPalette.of(context),dark=Theme.of(context).brightness==Brightness.dark;
    final state=attendance?.displayStatus(now,startAt:startAt,endAt:endAt)??'unknown';
    final (foreground,background)=switch(state){
      'open'||'present'=>(dark?const Color(0xFF86EFAC):const Color(0xFF166534),
        dark?const Color(0xFF163529):const Color(0xFFDCFCE7)),
      'late'||'closed'||'awaiting'=>(dark?const Color(0xFFFCD34D):const Color(0xFF92400E),
        dark?const Color(0xFF423018):const Color(0xFFFEF3C7)),
      'absent'=>(dark?const Color(0xFFFCA5A5):const Color(0xFF991B1B),
        dark?const Color(0xFF3B2330):const Color(0xFFFEE2E2)),
      'excused'=>(p.accent,p.accentSoft),
      _=>(p.muted,p.field),
    };
    final label=StudentLessonAttendance.statuses.contains(state)?'recStatus_$state':'ttStudentStatus_$state';
    Widget badge(String text,Color fg,Color bg)=>Container(
      padding:const EdgeInsets.symmetric(horizontal:9,vertical:5),
      decoration:BoxDecoration(color:bg,borderRadius:BorderRadius.circular(8)),
      child:Text(text,style:TextStyle(color:fg,fontSize:12,fontWeight:FontWeight.w700)));
    final leave=attendance?.leaveStatus;
    return Wrap(spacing:6,runSpacing:6,children:[
      badge(label.tr,foreground,background),
      if(leave!=null)badge('ttLeaveStatus'.trArgs([('leaveStatus_'+leave).tr]),p.accent,p.accentSoft),
    ]);
  }
}

class SchoolSessionDetail extends StatefulWidget {
  final ApiScheduleSession session;
  final String schoolName, role, timeLabel, schoolId, accountUid,timeZone;
  final DateTime start, end;
  final DateTime? serverNow, now;
  final int weekOffset;
  final int? currentTermWeek;
  final bool archived;
  const SchoolSessionDetail({super.key, required this.session, required this.schoolName,
    required this.role, required this.timeLabel, required this.start, required this.end,
    this.schoolId = '', this.accountUid = '',this.timeZone='', this.serverNow, this.now,this.weekOffset=0,this.archived=false,this.currentTermWeek});

  @override
  State<SchoolSessionDetail> createState() => _SchoolSessionDetailState();
}

class _SchoolSessionDetailState extends State<SchoolSessionDetail> {
  final _clock = Stopwatch()..start();
  late ApiScheduleSession _session=widget.session;
  late DateTime? _anchor = widget.serverNow;
  late AttendanceAvailability? _availability = _session.attendance;
  late StudentLessonAttendance? _studentAttendance=_session.studentAttendance;
  Timer? _ticker;
  bool _loading = false;
  bool get _lecturer => widget.role == 'lecturer';
  bool get _hasScope => widget.accountUid.isNotEmpty && widget.schoolId.isNotEmpty;
  bool get _connected => _hasScope &&
      (RestApiConfig.configured || (_anchor != null && (_lecturer?_availability!=null:_studentAttendance!=null)));
  DateTime get _now => widget.now ?? _anchor?.add(_clock.elapsed) ?? DateTime.now().toUtc();

  @override
  void initState() {
    super.initState();
    if (_connected && widget.now == null) {
      _ticker = Timer.periodic(const Duration(seconds: 10), (timer) {
        if (!mounted) return;
        setState(() {});
        final interval=RestApiConfig.localDemo?2:6;
        if(!_lecturer&&!widget.archived&&RestApiConfig.configured&&widget.weekOffset==(widget.currentTermWeek??0)&&
          timer.tick%interval==0&&ModalRoute.of(context)?.isCurrent==true){
          _refreshStudent();
        }
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _clock.stop();
    super.dispose();
  }

  Future<void> _openAttendance() async {
    if (_loading) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) =>
      AttendanceLecturerPage(uid: widget.accountUid, schoolId: widget.schoolId,
        lessonId: _session.id, lessonTitle: _session.title,lessonContext:_attendanceLessonContext(
          _session,widget.start,widget.end,widget.schoolName))));
    if (!mounted) return;
    // Re-read authoritative status after an open/close so the header label
    // doesn't continue showing the old QR state.
    setState(() => _loading = true);
    try {
      requireAttendanceAccount(widget.accountUid);
      final client = attendanceClient(widget.accountUid);
      try {
        final json = await client.attendance(schoolId: widget.schoolId, action: 'status',
          data: {'lessonId': _session.id});
        requireAttendanceAccount(widget.accountUid);
        final round = AttendanceRound.fromJson(json, expectedLesson: _session.id);
        if (mounted) setState(() {
          _availability = round.availability;
          _anchor = round.serverNow;
          _clock.reset();
        });
      } finally {
        client.close();
      }
    } catch (_) {
      // The session screen still checks membership and time on every action.
      // Do not present a stale active/closed label after a failed refresh.
      if (mounted) setState(() => _availability = null);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _lecturerAction(AuthPalette p) {
    final phase = _availability?.phase(_now);
    if (!_connected) {
      return Text('ttLecturerAttendancePending'.tr,
        style: const TextStyle(color: Colors.white70, fontSize: 12));
    }
    final label = switch (phase) {
      AttendancePhase.active => 'attShowQr',
      AttendancePhase.supplemental => 'attOpenSupplemental',
      AttendancePhase.early => 'attTooEarly',
      AttendancePhase.ended => 'attEnded',
      _ => 'attOpen',
    };
    final unavailable = phase == AttendancePhase.early || phase == AttendancePhase.ended;
    return FilledButton.icon(
      key: const Key('att-from-lesson'),
      onPressed: unavailable || _loading ? null : _openAttendance,
      style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: p.button,
        disabledBackgroundColor: Colors.white24, disabledForegroundColor: Colors.white70,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12)),
      icon: Icon(unavailable ? Icons.schedule : Icons.qr_code_scanner, size: 19),
      label: Text(label.tr, textAlign: TextAlign.center),
    );
  }

  Future<void> _refreshStudent()async{
    if(_lecturer||!RestApiConfig.configured||!_hasScope||_loading||!mounted)return;
    _loading=true;
    try{
      requireAttendanceAccount(widget.accountUid);
      final client=attendanceClient(widget.accountUid);
      try{
        final schedule=await client.schedule(schoolId:widget.schoolId,role:'student',weekOffset:widget.weekOffset);
        requireAttendanceAccount(widget.accountUid);
        ApiScheduleSession? fresh;
        for(final lesson in schedule.sessions){
          if(lesson.id==_session.id){fresh=lesson;break;}
        }
        if(mounted)setState((){
          if(fresh!=null)_session=fresh;
          _studentAttendance=fresh?.studentAttendance;_anchor=schedule.serverNow;_clock.reset();
        });
      }finally{client.close();}
    }catch(_){if(mounted)setState(()=>_studentAttendance=null);}
    finally{_loading=false;}
  }

  Future<void> _openStudentScan()async{
    await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>AttendanceStudentPage(
      uid:widget.accountUid,schoolId:widget.schoolId,lessonId:_session.id,lessonTitle:_session.title,lessonContext:_attendanceLessonContext(
        _session,widget.start,widget.end,widget.schoolName))));
    if(mounted)await _refreshStudent();
  }

  Widget _studentAction(AuthPalette p){
    if(!_connected)return Text('ttStudentAttendancePending'.tr,
      style:const TextStyle(color:Colors.white70,fontSize:12));
    return FilledButton.icon(key:const Key('att-from-lesson'),
      onPressed:_openStudentScan,
      style:FilledButton.styleFrom(backgroundColor:Colors.white,foregroundColor:p.button,
        iconColor:p.button,padding:const EdgeInsets.symmetric(horizontal:14,vertical:12)),
      icon:const Icon(Icons.qr_code_scanner_rounded,size:19),
      label:Text('attStudentTitle'.tr,textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.w700)));
  }

  Widget _leaveAction(AuthPalette p)=>OutlinedButton.icon(key:const Key('leave-from-lesson'),
    onPressed:()async{
      await Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>LeaveLessonPage(
        uid:widget.accountUid,schoolId:widget.schoolId,role:widget.role,
        lessonId:_session.id,lessonTitle:_session.title)));
      if(mounted&&!_lecturer)await _refreshStudent();
    },
    style:OutlinedButton.styleFrom(foregroundColor:p.accent,iconColor:p.accent,
      side:BorderSide(color:p.accent),minimumSize:const Size.fromHeight(46),
      textStyle:const TextStyle(fontFamily:V2Design.fontFamily,fontWeight:FontWeight.w700)),
    icon:const Icon(Icons.event_busy_outlined),
    label:Text((_lecturer?'leaveReviewTitle':'leaveMyRequests').tr));

  Widget _header(AuthPalette p) {
    final title = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (widget.schoolName.isNotEmpty) Text(widget.schoolName, style: const TextStyle(color: Colors.white70)),
      const SizedBox(height: 6),
      Text(_session.title, style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w800)),
      if (_session.courseCode.isNotEmpty) ...[const SizedBox(height: 8),
        Text(_session.courseCode, style: const TextStyle(color: Colors.white))],
      if(_session.cancelled||_session.isMakeup)...[
        const SizedBox(height:8),Text((_session.cancelled?'lessonCancelled':'lessonMakeup').tr,
          style:const TextStyle(color:Colors.white,fontWeight:FontWeight.w800)),
      ],
      if(!_lecturer&&!_session.cancelled)...[
        const SizedBox(height:10),
        _StudentStatusBadge(key:const Key('tt-detail-student-status'),attendance:_studentAttendance,
          now:_now,startAt:_session.startAt,endAt:_session.endAt),
      ],
    ]);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: p.button, borderRadius: BorderRadius.circular(V2Design.cardRadius)),
      child: LayoutBuilder(builder: (context, constraints) {
        final action=widget.archived?Text('independentArchived'.tr,style:const TextStyle(color:Colors.white70)):_session.cancelled?Text('lessonNoAttendance'.tr,style:const TextStyle(color:Colors.white70)):
          _lecturer?_lecturerAction(p):_studentAction(p);
        if (constraints.maxWidth >= 510) {
          return Row(children: [
            Expanded(child: title), const SizedBox(width: 16),
            ConstrainedBox(constraints: BoxConstraints(maxWidth: constraints.maxWidth * .42),
              child: action),
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          title, const SizedBox(height: 14), action,
        ]);
      }),
    );
  }

  Future<void> _changeLesson(bool makeup)async{
    final changed=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>LessonChangePage(
      uid:widget.accountUid,schoolId:widget.schoolId,timeZone:widget.timeZone,session:_session,makeup:makeup)));
    // The parent re-reads the schedule after every detail route closes.
    if(mounted&&changed==true)Navigator.of(context).pop();
  }

  Widget _field(AuthPalette p,String label,String value)=>V2InformationRow(label:label,value:value);

  @override
  Widget build(BuildContext context) {
    final p = AuthPalette.of(context);
    final full = DateFormat('dd/MM/yyyy HH:mm');
    final credits = _session.credits;
    return Scaffold(backgroundColor: p.background,
      appBar: AppBar(backgroundColor: p.background, foregroundColor: p.ink,
        leading: const BackButton(key: Key('tt-detail-back')),
        title: Text('ttDetail'.tr)),
      body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 620),
        child: ListView(padding: const EdgeInsets.all(20), children: [
          _header(p),
          if(_session.cancelled)...[
            if(_session.cancellationReason.isNotEmpty)_field(p,'lessonChangeReason'.tr,_session.cancellationReason),
            if(_session.makeupLessonId.isNotEmpty)Text('lessonMakeupAlready'.tr,style:TextStyle(color:p.accent,fontWeight:FontWeight.w700)),
          ],
          if(!widget.archived&&_lecturer&&RestApiConfig.configured&&_hasScope&&!_loading)...[
            if(!_session.cancelled&&_now.isBefore(_session.endAt))...[
              const SizedBox(height:12),OutlinedButton.icon(key:const Key('lesson-cancel'),
                icon:const Icon(Icons.event_busy_outlined),label:Text('lessonCancel'.tr),
                onPressed:()=>_changeLesson(false)),
            ],
            if(_session.cancelled&&!_session.isMakeup&&_session.makeupLessonId.isEmpty)...[
              const SizedBox(height:12),FilledButton.icon(key:const Key('lesson-makeup'),
                icon:const Icon(Icons.event_available_outlined),label:Text('lessonMakeup'.tr),
                onPressed:()=>_changeLesson(true)),
            ],
          ],
          if(!_session.cancelled&&!_lecturer&&RestApiConfig.configured&&_hasScope)...[
            const SizedBox(height:10),_leaveAction(p),
          ],
          if(!widget.archived&&!_session.cancelled&&RestApiConfig.configured&&_hasScope)...[
            const SizedBox(height:12),
            LessonReminderTile(key:ValueKey('reminder:${widget.schoolId}:${widget.role}:${widget.accountUid}:${_session.id}'),
              lessonId:_session.id,service:SchoolInboxService(uid:widget.accountUid,schoolId:widget.schoolId,role:widget.role)),
          ],
          const SizedBox(height: 12),
          V2Section(title:'ttDetail'.tr,children:[
              _field(p, 'ttTime'.tr, '${full.format(widget.start)} – ${full.format(widget.end)}'),
              Text(widget.timeLabel, style: TextStyle(color: p.muted, fontSize: 12)),
              _field(p, 'ttRoom'.tr, _session.room),
              _field(p, 'ttPeriod'.tr, _period(_session)),
              Divider(color: p.border),
              _field(p, 'ttLecturer'.tr, _session.lecturerName),
              _field(p, 'ttCourseCode'.tr, _session.courseCode),
              _field(p, 'ttSectionCode'.tr, _session.sectionCode),
              _field(p, 'ttClassCode'.tr, _session.classCode),
              _field(p, 'ttGroup'.tr, _session.groupCode),
              _field(p, 'ttCredits'.tr, credits == null ? '' : credits.toString()),
              _field(p, 'ttAcademicYear'.tr, _session.academicYear),
              _field(p, 'ttSemester'.tr, _session.semester),
              _field(p, 'ttAcademicWeek'.tr, _session.academicWeek?.toString() ?? ''),
            ]),
          if (!_session.cancelled && _lecturer && _connected) ...[
            const SizedBox(height:12),
            FilledButton.icon(key:const Key('rec-from-lesson'),
              onPressed:()=>Navigator.of(context).push<void>(MaterialPageRoute(builder:(_)=>
                AttendanceLessonRecordsPage(uid:widget.accountUid,schoolId:widget.schoolId,
                  lessonId:_session.id,lessonTitle:_session.title))),
              style:FilledButton.styleFrom(backgroundColor:p.button,foregroundColor:Colors.white),
              icon:const Icon(Icons.fact_check_outlined),label:Text('recRoster'.tr)),
          ],
          if (!_session.cancelled&&_lecturer&&RestApiConfig.configured&&_hasScope)...[
            const SizedBox(height:10),_leaveAction(p),
          ],
        ]),
      ))));
  }
}
