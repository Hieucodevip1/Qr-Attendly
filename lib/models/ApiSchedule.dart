import 'package:qr_attendly/models/AttendanceSession.dart';

/// Only the signed-in student's result and non-secret session availability.
class StudentLessonAttendance {
  static const statuses=['present','late','absent','excused','pending','unrecorded'];
  final String status;
  final String? leaveStatus;
  final bool hasRounds;
  final DateTime? activeUntil;
  const StudentLessonAttendance({required this.status,required this.hasRounds,this.activeUntil,this.leaveStatus});

  static StudentLessonAttendance? tryFromJson(Object? json){
    if(json is! Map)return null;
    final status=json['status'],hasRounds=json['hasRounds'],raw=json['activeUntil'];
    final expiry=raw is String?DateTime.tryParse(raw):null;
    if(status is! String||!statuses.contains(status)||hasRounds is! bool||
      (raw!=null&&(expiry==null||!expiry.isUtc||!hasRounds)))return null;
    final leave=json['leaveStatus'];
    return StudentLessonAttendance(status:status,hasRounds:hasRounds,activeUntil:expiry,
      leaveStatus:leave is String&&['pending','approved','rejected','withdrawn'].contains(leave)?leave:null);
  }

  /// Official outcomes always win; pending sessions have a live UI label.
  /// An elapsed QR deadline alone cannot prove absence.
  String displayStatus(DateTime now,{required DateTime startAt,required DateTime endAt}){
    if(status!='pending')return status;
    if(activeUntil?.isAfter(now)==true)return 'open';
    if(now.isBefore(startAt))return 'upcoming';
    if(hasRounds)return 'closed';
    if(!now.isBefore(endAt))return 'awaiting';
    return 'waiting';
  }
}

class ApiScheduleSession {
  final String id, title, room, courseCode, semester;
  final String status,cancellationReason,makeupOf,makeupLessonId;
  bool get cancelled=>status=='cancelled';
  bool get pendingReview=>status=='pending_review';
  bool get isMakeup=>makeupOf.isNotEmpty;
  final String academicYear, sectionCode, classCode, groupCode, lecturerName;
  final num? credits;
  final int? periodStart, periodEnd, academicWeek;
  final DateTime startAt, endAt;
  final AttendanceAvailability? attendance;
  final StudentLessonAttendance? studentAttendance;
  const ApiScheduleSession({
    required this.id, required this.title, required this.room,
    required this.startAt, required this.endAt, this.courseCode = '', this.semester = '',
    this.status='scheduled',this.cancellationReason='',this.makeupOf='',this.makeupLessonId='',
    this.academicYear = '', this.sectionCode = '', this.classCode = '', this.groupCode = '',
    this.lecturerName = '', this.credits, this.periodStart, this.periodEnd, this.academicWeek, this.attendance, this.studentAttendance,
  });

  factory ApiScheduleSession.fromJson(Map<String, dynamic> json) {
    final id = json['id'], title = json['title'], room = json['room'];
    final start = DateTime.tryParse((json['startAt'] ?? '').toString());
    final end = DateTime.tryParse((json['endAt'] ?? '').toString());
    if (id is! String || id.isEmpty || title is! String || title.trim().isEmpty ||
        room is! String || start == null || end == null || !start.isUtc || !end.isUtc ||
        !end.isAfter(start)) {
      throw const FormatException('Invalid schedule session.');
    }
    String optionalText(String key, int max) {
      final value = json[key];
      return value is String && value.length <= max ? value.trim() : '';
    }
    int? optionalInt(String key, int max) {
      final value = json[key];
      return value is int && value >= 1 && value <= max ? value : null;
    }
    final pStart = optionalInt('periodStart', 48);
    final pEnd = optionalInt('periodEnd', 48);
    final validPeriods = pStart != null && pEnd != null && pEnd >= pStart;
    final value = json['credits'];
    return ApiScheduleSession(id: id, title: title, room: room, startAt: start, endAt: end,
      courseCode: json['courseCode'] is String ? json['courseCode'] as String : '',
      semester: optionalText('semester', 80),
      status:['cancelled','pending_review'].contains(json['status'])?json['status'] as String:'scheduled',
      cancellationReason:optionalText('cancellationReason',300),makeupOf:optionalText('makeupOf',80),
      makeupLessonId:optionalText('makeupLessonId',80),
      academicYear: optionalText('academicYear', 30), sectionCode: optionalText('sectionCode', 80),
      classCode: optionalText('classCode', 80), groupCode: optionalText('groupCode', 40),
      lecturerName: optionalText('lecturerName', 160),
      credits: value is num && value.isFinite && value > 0 && value <= 60 ? value : null,
      periodStart: validPeriods ? pStart : null, periodEnd: validPeriods ? pEnd : null,
      academicWeek: optionalInt('academicWeek', 60),
      attendance:json['status']=='pending_review'?null:AttendanceAvailability.tryFromJson(json['attendance']),
      studentAttendance:json['status']=='pending_review'?null:StudentLessonAttendance.tryFromJson(json['studentAttendance']));
  }
}

class ApiSchedule {
  final String schoolId, role, source;
  final List<ApiScheduleSession> sessions,reviewSessions;
  final bool reviewTruncated,reviewUnavailable,schoolSyncStale;
  final String? timeZone, weekStart, weekEnd;
  final bool truncated,archived;
  final int? termWeeks,termWeek,currentTermWeek;
  final DateTime? serverNow;
  const ApiSchedule({
    required this.schoolId, required this.role, required this.source, required this.sessions,
    this.reviewSessions=const [],this.reviewTruncated=false,this.reviewUnavailable=false,this.schoolSyncStale=false,
    this.timeZone, this.weekStart, this.weekEnd, this.truncated = false,this.serverNow,this.termWeeks,this.termWeek,this.currentTermWeek,this.archived=false,
  });

  /// Display-only rows never become operational sessions or attendance actions.
  List<ApiScheduleSession> get displaySessions=>[...sessions,...reviewSessions];
  List<String> conflictingTitles(ApiScheduleSession row){
    if(row.cancelled)return const [];
    return displaySessions.where((other)=>other.id!=row.id&&!other.cancelled&&
      row.startAt.isBefore(other.endAt)&&other.startAt.isBefore(row.endAt))
      .map((other)=>other.title).toSet().toList()..sort();
  }

  bool get connected => source != 'unconfigured';
  bool get demo => source == 'demo';

  factory ApiSchedule.fromJson(Map<String, dynamic> json, {
    required String expectedSchool, required String expectedRole,
  }) {
    final source = json['source'];
    final rows = json['items'];
    if (json['schoolId'] != expectedSchool || json['role'] != expectedRole ||
        (!['demo', 'manual', 'unconfigured'].contains(source)) || rows is! List ||
        rows.length > 50 || (source == 'unconfigured' && rows.isNotEmpty)) {
      throw const FormatException('Invalid or mismatched schedule scope.');
    }
    final sessions = rows.map((row) {
      if (row is! Map<String, dynamic>) throw const FormatException('Invalid session.');
      final session=ApiScheduleSession.fromJson(row);
      if(session.pendingReview)throw const FormatException('Review item in operational schedule.');
      return session;
    }).toList(growable: false);
    // A corrupt or unavailable review lane must not hide valid operational rows.
    var reviewUnavailable=json['reviewUnavailable']==true;
    final review=<ApiScheduleSession>[];
    final rawReview=json['reviewItems'];
    if(rawReview!=null){
      try{
        if(rawReview is! List||rawReview.length>50||source=='unconfigured')throw const FormatException('Invalid review lane.');
        final ids=sessions.map((row)=>row.id).toSet();
        for(final row in rawReview){
          if(row is! Map<String,dynamic>||row['status']!='pending_review')throw const FormatException('Invalid review item.');
          final pending=ApiScheduleSession.fromJson(row);
          if(!ids.add(pending.id))throw const FormatException('Duplicate schedule item.');
          review.add(pending);
        }
      }catch(_){
        review.clear();
        reviewUnavailable=true;
      }
    }
    final termWeeks=json['termWeeks'],termWeek=json['termWeek'],currentTermWeek=json['currentTermWeek'];
    if(termWeeks!=null&&(termWeeks is! int||termWeeks<1||termWeeks>24||termWeek is! int||
      termWeek<0||termWeek>=termWeeks||currentTermWeek is! int||currentTermWeek<0||currentTermWeek>=termWeeks))
      throw const FormatException('Invalid term week.');
    return ApiSchedule(schoolId: expectedSchool, role: expectedRole,
      source: source as String, sessions: List.unmodifiable(sessions),
      reviewSessions:List.unmodifiable(review),reviewTruncated:json['reviewTruncated']==true,reviewUnavailable:reviewUnavailable,schoolSyncStale:json['schoolSyncStale']==true,
      timeZone: json['timeZone'] as String?, weekStart: json['weekStart'] as String?,
      weekEnd: json['weekEnd'] as String?, truncated: json['truncated'] == true,
      serverNow: DateTime.tryParse(json['serverNow']?.toString()??'')?.toUtc(),
      termWeeks:termWeeks as int?,termWeek:termWeek as int?,currentTermWeek:currentTermWeek as int?,archived:json['archived']==true);
  }
}
