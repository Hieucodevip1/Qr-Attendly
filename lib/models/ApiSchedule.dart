import 'package:qr_attendly/models/AttendanceSession.dart';

class ApiScheduleSession {
  final String id, title, room, courseCode, semester;
  final String academicYear, sectionCode, classCode, groupCode, lecturerName;
  final num? credits;
  final int? periodStart, periodEnd, academicWeek;
  final DateTime startAt, endAt;
  final AttendanceAvailability? attendance;
  const ApiScheduleSession({
    required this.id, required this.title, required this.room,
    required this.startAt, required this.endAt, this.courseCode = '', this.semester = '',
    this.academicYear = '', this.sectionCode = '', this.classCode = '', this.groupCode = '',
    this.lecturerName = '', this.credits, this.periodStart, this.periodEnd, this.academicWeek, this.attendance,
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
      academicYear: optionalText('academicYear', 30), sectionCode: optionalText('sectionCode', 80),
      classCode: optionalText('classCode', 80), groupCode: optionalText('groupCode', 40),
      lecturerName: optionalText('lecturerName', 160),
      credits: value is num && value.isFinite && value > 0 && value <= 60 ? value : null,
      periodStart: validPeriods ? pStart : null, periodEnd: validPeriods ? pEnd : null,
      academicWeek: optionalInt('academicWeek', 60),
      attendance:AttendanceAvailability.tryFromJson(json['attendance']));
  }
}

class ApiSchedule {
  final String schoolId, role, source;
  final List<ApiScheduleSession> sessions;
  final String? timeZone, weekStart, weekEnd;
  final bool truncated;
  final DateTime? serverNow;
  const ApiSchedule({
    required this.schoolId, required this.role, required this.source, required this.sessions,
    this.timeZone, this.weekStart, this.weekEnd, this.truncated = false,this.serverNow,
  });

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
      return ApiScheduleSession.fromJson(row);
    }).toList(growable: false);
    return ApiSchedule(schoolId: expectedSchool, role: expectedRole,
      source: source as String, sessions: List.unmodifiable(sessions),
      timeZone: json['timeZone'] as String?, weekStart: json['weekStart'] as String?,
      weekEnd: json['weekEnd'] as String?, truncated: json['truncated'] == true,
      serverNow: expectedRole=='lecturer' ? DateTime.tryParse(json['serverNow']?.toString()??'')?.toUtc() : null);
  }
}
