DateTime _utc(Object? value) {
  final date = value is String ? DateTime.tryParse(value) : null;
  if (date == null || !date.isUtc) throw const FormatException('Invalid attendance time.');
  return date;
}

enum AttendancePhase { early, ready, active, supplemental, ended }

/// Server-provided opening bounds, independent of a school's period labels.
class AttendanceAvailability {
  final DateTime opensAt, scheduledEndAt, extensionUntil;
  final DateTime? activeUntil;
  const AttendanceAvailability({required this.opensAt,required this.scheduledEndAt,
    required this.extensionUntil,this.activeUntil});

  static AttendanceAvailability? tryFromJson(Object? json) {
    if(json is! Map)return null;
    try {
      final opens=_utc(json['opensAt']), end=_utc(json['scheduledEndAt']),
        extension=_utc(json['extensionUntil']);
      if(!end.isAfter(opens)||extension.isBefore(end)||extension.difference(end).inMinutes>60)return null;
      return AttendanceAvailability(opensAt:opens,scheduledEndAt:end,extensionUntil:extension,
        activeUntil:json['activeUntil']==null?null:_utc(json['activeUntil']));
    }catch(_){return null;}
  }

  AttendancePhase phase(DateTime now) {
    if(activeUntil?.isAfter(now)==true)return AttendancePhase.active;
    if(now.isBefore(opensAt))return AttendancePhase.early;
    if(now.isBefore(scheduledEndAt))return AttendancePhase.ready;
    if(now.isBefore(extensionUntil))return AttendancePhase.supplemental;
    return AttendancePhase.ended;
  }
}

class AttendanceRound {
  final String lessonId;
  final String? sessionId, qr;
  final String kind;
  final AttendanceAvailability? availability;
  final bool active;
  final int? radius;
  final DateTime serverNow;
  final DateTime? openedAt, lateAt, expiresAt, qrExpiresAt;
  const AttendanceRound({required this.lessonId,required this.active,required this.serverNow,
    this.sessionId,this.qr,this.radius,this.openedAt,this.lateAt,this.expiresAt,this.qrExpiresAt,
    this.kind='regular',this.availability});

  factory AttendanceRound.fromJson(Map<String,dynamic> json,{required String expectedLesson}) {
    if (json['lessonId'] != expectedLesson || json['active'] is! bool) {
      throw const FormatException('Wrong lesson or invalid session.');
    }
    final now = _utc(json['serverNow']);
    final id = json['sessionId'];
    final availability=AttendanceAvailability.tryFromJson(json);
    if (id == null && json['active'] == false) {
      return AttendanceRound(lessonId:expectedLesson,active:false,serverNow:now,availability:availability);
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
      qr:isActive ? qr as String : null,qrExpiresAt:qrEnd,availability:availability,
      kind:json['kind']=='supplemental'?'supplemental':'regular');
  }
}

class AttendanceCheckIn {
  final String lessonId, lessonTitle, sessionId, status, kind;
  final DateTime recordedAt;
  final bool alreadyRecorded;
  const AttendanceCheckIn({required this.lessonId,required this.lessonTitle,required this.sessionId,
    required this.status,required this.recordedAt,required this.alreadyRecorded,this.kind='regular'});
  factory AttendanceCheckIn.fromJson(Map<String,dynamic> json,{String? expectedLesson}) {
    final lesson = json['lessonId'], title = json['lessonTitle'], id = json['sessionId'], status = json['status'];
    if (lesson is! String || title is! String || id is! String ||
        !['present','late'].contains(status) || json['alreadyRecorded'] is! bool ||
        (expectedLesson != null && expectedLesson != lesson)) {
      throw const FormatException('Invalid attendance result.');
    }
    return AttendanceCheckIn(lessonId:lesson,lessonTitle:title,sessionId:id,status:status as String,
      recordedAt:_utc(json['recordedAt']),alreadyRecorded:json['alreadyRecorded'] as bool,
      kind:json['kind']=='supplemental'?'supplemental':'regular');
  }
}
