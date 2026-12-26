class ApiScheduleSession {
  final String id, title, room, courseCode, semester;
  final DateTime startAt, endAt;
  const ApiScheduleSession({
    required this.id, required this.title, required this.room,
    required this.startAt, required this.endAt, this.courseCode = '', this.semester = '',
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
    return ApiScheduleSession(id: id, title: title, room: room, startAt: start, endAt: end,
      courseCode: json['courseCode'] is String ? json['courseCode'] as String : '',
      semester: json['semester'] is String ? json['semester'] as String : '');
  }
}

class ApiSchedule {
  final String schoolId, role, source;
  final List<ApiScheduleSession> sessions;
  final String? timeZone, weekStart, weekEnd;
  final bool truncated;
  const ApiSchedule({
    required this.schoolId, required this.role, required this.source, required this.sessions,
    this.timeZone, this.weekStart, this.weekEnd, this.truncated = false,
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
      weekEnd: json['weekEnd'] as String?, truncated: json['truncated'] == true);
  }
}
