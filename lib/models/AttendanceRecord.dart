class AttendanceRecord {
  static const statuses = ['present','late','absent','excused','pending','unrecorded'];
  static const editable = ['present','late','absent','excused'];
  final String status, method;
  final int revision;
  final DateTime? recordedAt;
  final String? reason;
  const AttendanceRecord({required this.status,required this.method,required this.revision,
    this.recordedAt,this.reason});
  factory AttendanceRecord.fromJson(Map<String,dynamic> json) {
    final status=json['status'],method=json['method'],revision=json['revision'];
    if(!statuses.contains(status)||!['qr','manual','automatic','leave'].contains(method)||
        revision is! int||revision<0)throw const FormatException('Invalid attendance record.');
    return AttendanceRecord(status:status as String,method:method as String,revision:revision,
      recordedAt:json['recordedAt']==null?null:recordDate(json['recordedAt']),
      reason:json['reason'] is String?json['reason'] as String:null);
  }
}
DateTime recordDate(Object? raw) {
  final value=raw is String?DateTime.tryParse(raw):null;
  if(value==null||!value.isUtc)throw const FormatException('Invalid attendance date.');
  return value;
}
List<Map<String,dynamic>> recordItems(Object? raw,int max) {
  if(raw is! List||raw.length>max)throw const FormatException('Invalid attendance list.');
  return raw.map((r){
    if(r is! Map<String,dynamic>)throw const FormatException('Invalid attendance item.');
    return r;
  }).toList();
}
Map<String,int> attendanceCounts(Iterable<AttendanceRecord> rows) {
  final counts={for(final status in AttendanceRecord.statuses)status:0};
  for(final row in rows) {counts[row.status]=counts[row.status]!+1;}
  return counts;
}
int? attendanceRate(Map<String,int> counts) {
  final attended=counts['present']!+counts['late']!;
  final total=attended+counts['absent']!;
  return total==0?null:(100*attended/total).round();
}
class AttendanceLesson {
  final String lessonId,title,room;
  final DateTime startAt,endAt;
  final AttendanceRecord? record;
  final int? studentCount;
  const AttendanceLesson({required this.lessonId,required this.title,required this.room,
    required this.startAt,required this.endAt,this.record,this.studentCount});
  factory AttendanceLesson.fromJson(Map<String,dynamic> json,{required bool student}) {
    final id=json['lessonId'],title=json['title'],room=json['room'];
    final start=recordDate(json['startAt']),end=recordDate(json['endAt']);
    final count=json['studentCount'];
    if(id is! String||id.isEmpty||title is! String||room is! String||!end.isAfter(start)||
        (!student&&count!=null&&(count is! int||count<0||count>120))) {
      throw const FormatException('Invalid lesson.');
    }
    return AttendanceLesson(lessonId:id,title:title,room:room,startAt:start,endAt:end,
      record:student?AttendanceRecord.fromJson(json):null,studentCount:count as int?);
  }
}
class AttendanceWeek {
  final String schoolId,role,source,timeZone,weekStart,weekEnd;
  final bool truncated;
  final List<AttendanceLesson> lessons;
  const AttendanceWeek({required this.schoolId,required this.role,required this.source,
    required this.timeZone,required this.weekStart,required this.weekEnd,required this.lessons,
    required this.truncated});
  factory AttendanceWeek.fromJson(Map<String,dynamic> json,{required String schoolId,required String role}) {
    if(json['schoolId']!=schoolId||json['role']!=role||!['student','lecturer'].contains(role)||
        !['demo','manual','unconfigured'].contains(json['source'])||
        json['timeZone'] is! String||json['weekStart'] is! String||json['weekEnd'] is! String||
        DateTime.tryParse(json['weekStart'] as String)==null||DateTime.tryParse(json['weekEnd'] as String)==null){
      throw const FormatException('Invalid attendance scope.');
    }
    return AttendanceWeek(schoolId:schoolId,role:role,source:json['source'] as String,
      timeZone:json['timeZone'] as String,weekStart:json['weekStart'] as String,
      weekEnd:json['weekEnd'] as String,truncated:json['truncated']==true,
      lessons:recordItems(json['items'],50).map((r)=>AttendanceLesson.fromJson(r,student:role=='student')).toList());
  }
  Map<String,int> get counts=>attendanceCounts(lessons.map((l)=>l.record).whereType<AttendanceRecord>());
}
class AttendanceStudentRecord {
  final String uid,name;
  final AttendanceRecord record;
  const AttendanceStudentRecord({required this.uid,required this.name,required this.record});
  factory AttendanceStudentRecord.fromJson(Map<String,dynamic> json) {
    if(json['studentUid'] is! String||json['name'] is! String)throw const FormatException('Invalid student.');
    return AttendanceStudentRecord(uid:json['studentUid'] as String,name:json['name'] as String,
      record:AttendanceRecord.fromJson(json));
  }
}
class AttendanceRoster {
  final AttendanceLesson lesson;
  final String timeZone;
  final bool canCorrect;
  final List<AttendanceStudentRecord> students;
  const AttendanceRoster({required this.lesson,required this.timeZone,required this.canCorrect,required this.students});
  factory AttendanceRoster.fromJson(Map<String,dynamic> json,{required String schoolId,required String lessonId}) {
    if(json['schoolId']!=schoolId||json['lessonId']!=lessonId||json['timeZone'] is! String||
        json['canCorrect'] is! bool)throw const FormatException('Invalid roster scope.');
    return AttendanceRoster(lesson:AttendanceLesson.fromJson(json,student:false),
      timeZone:json['timeZone'] as String,canCorrect:json['canCorrect'] as bool,
      students:recordItems(json['students'],120).map(AttendanceStudentRecord.fromJson).toList());
  }
  Map<String,int> get counts=>attendanceCounts(students.map((s)=>s.record));
}
class AttendanceAudit {
  final String previousStatus,status,reason,changedBy;
  final DateTime changedAt;
  final int revision;
  const AttendanceAudit({required this.previousStatus,required this.status,required this.reason,
    required this.changedBy,required this.changedAt,required this.revision});
  factory AttendanceAudit.fromJson(Map<String,dynamic> json) {
    if(!AttendanceRecord.statuses.contains(json['previousStatus'])||
      !AttendanceRecord.editable.contains(json['status'])||json['reason'] is! String||
      json['changedBy'] is! String||json['revision'] is! int)throw const FormatException('Invalid audit.');
    return AttendanceAudit(previousStatus:json['previousStatus'] as String,status:json['status'] as String,
      reason:json['reason'] as String,changedBy:json['changedBy'] as String,
      changedAt:recordDate(json['changedAt']),revision:json['revision'] as int);
  }
}
