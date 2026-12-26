DateTime _utc(Object? value) {
  final date = value is String ? DateTime.tryParse(value) : null;
  if (date == null || !date.isUtc) throw const FormatException('Invalid attendance time.');
  return date;
}

class AttendanceRound {
  final String lessonId;
  final String? sessionId, qr;
  final bool active;
  final int? radius;
  final DateTime serverNow;
  final DateTime? openedAt, lateAt, expiresAt, qrExpiresAt;
  const AttendanceRound({required this.lessonId,required this.active,required this.serverNow,
    this.sessionId,this.qr,this.radius,this.openedAt,this.lateAt,this.expiresAt,this.qrExpiresAt});

  factory AttendanceRound.fromJson(Map<String,dynamic> json,{required String expectedLesson}) {
    if (json['lessonId'] != expectedLesson || json['active'] is! bool) {
      throw const FormatException('Wrong lesson or invalid session.');
    }
    final now = _utc(json['serverNow']);
    final id = json['sessionId'];
    if (id == null && json['active'] == false) {
      return AttendanceRound(lessonId:expectedLesson,active:false,serverNow:now);
    }
    if (id is! String || !RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ||
        json['radius'] is! int || (json['radius'] as int) < 20 || (json['radius'] as int) > 150) {
      throw const FormatException('Invalid attendance round.');
    }
    final opened = _utc(json['openedAt']), late = _utc(json['lateAt']), expires = _utc(json['expiresAt']);
    final isActive = json['active'] == true;
    final qr = json['qr'];
    final qrEnd = isActive ? _utc(json['qrExpiresAt']) : null;
    if (!expires.isAfter(opened) || late.isBefore(opened) || late.isAfter(expires) ||
        (isActive && (qr is! String || !qr.startsWith('qra1.$id.') || qr.length > 120 ||
          !expires.isAfter(now) || qrEnd == null || !qrEnd.isAfter(now) || qrEnd.isAfter(expires)))) {
      throw const FormatException('Invalid QR or attendance times.');
    }
    return AttendanceRound(lessonId:expectedLesson,active:isActive,serverNow:now,
      sessionId:id,radius:json['radius'] as int,openedAt:opened,lateAt:late,expiresAt:expires,
      qr:isActive ? qr as String : null,qrExpiresAt:qrEnd);
  }
}

class AttendanceCheckIn {
  final String lessonId, lessonTitle, sessionId, status;
  final DateTime recordedAt;
  final bool alreadyRecorded;
  const AttendanceCheckIn({required this.lessonId,required this.lessonTitle,required this.sessionId,
    required this.status,required this.recordedAt,required this.alreadyRecorded});
  factory AttendanceCheckIn.fromJson(Map<String,dynamic> json,{String? expectedLesson}) {
    final lesson = json['lessonId'], title = json['lessonTitle'], id = json['sessionId'], status = json['status'];
    if (lesson is! String || title is! String || id is! String ||
        !['present','late'].contains(status) || json['alreadyRecorded'] is! bool ||
        (expectedLesson != null && expectedLesson != lesson)) {
      throw const FormatException('Invalid attendance result.');
    }
    return AttendanceCheckIn(lessonId:lesson,lessonTitle:title,sessionId:id,status:status as String,
      recordedAt:_utc(json['recordedAt']),alreadyRecorded:json['alreadyRecorded'] as bool);
  }
}
