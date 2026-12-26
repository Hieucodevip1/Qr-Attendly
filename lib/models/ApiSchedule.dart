class ApiScheduleSession {
  final String id, title, room;
  final DateTime startAt, endAt;
  const ApiScheduleSession({
    required this.id, required this.title, required this.room,
    required this.startAt, required this.endAt,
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
    return ApiScheduleSession(id: id, title: title, room: room, startAt: start, endAt: end);
  }
}

class ApiSchedule {
  final String schoolId, role, source;
  final List<ApiScheduleSession> sessions;
  const ApiSchedule({
    required this.schoolId, required this.role, required this.source, required this.sessions,
  });

  bool get connected => source != 'unconfigured';
  bool get demo => source == 'demo';

  factory ApiSchedule.fromJson(Map<String, dynamic> json, {
    required String expectedSchool, required String expectedRole,
  }) {
    final source = json['source'];
    final rows = json['items'];
    if (json['schoolId'] != expectedSchool || json['role'] != expectedRole ||
        (source != 'demo' && source != 'unconfigured') || rows is! List ||
        rows.length > 50 || (source == 'unconfigured' && rows.isNotEmpty)) {
      throw const FormatException('Invalid or mismatched schedule scope.');
    }
    final sessions = rows.map((row) {
      if (row is! Map<String, dynamic>) throw const FormatException('Invalid session.');
      return ApiScheduleSession.fromJson(row);
    }).toList(growable: false);
    return ApiSchedule(schoolId: expectedSchool, role: expectedRole,
      source: source as String, sessions: List.unmodifiable(sessions));
  }
}
