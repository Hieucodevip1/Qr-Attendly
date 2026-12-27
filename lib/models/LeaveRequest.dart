import 'package:qr_attendly/models/AttendanceRecord.dart';

class LeaveRequest {
  static const states=['pending','approved','rejected','withdrawn'];
  final String status,reason;
  final String? studentUid,name,reviewedBy,reviewReason;
  final DateTime createdAt;
  final DateTime? reviewedAt,withdrawnAt;
  const LeaveRequest({required this.status,required this.reason,required this.createdAt,
    this.studentUid,this.name,this.reviewedBy,this.reviewReason,this.reviewedAt,this.withdrawnAt});
  factory LeaveRequest.fromJson(Map<String,dynamic> json,{bool lecturer=false}){
    if(!states.contains(json['status'])||json['reason'] is! String||
      (lecturer&&(json['studentUid'] is! String||json['name'] is! String))){
      throw const FormatException('Invalid leave request.');
    }
    return LeaveRequest(status:json['status'] as String,reason:json['reason'] as String,
      createdAt:recordDate(json['createdAt']),studentUid:json['studentUid'] as String?,
      name:json['name'] as String?,reviewedBy:json['reviewedBy'] as String?,reviewReason:json['reviewReason'] as String?,
      reviewedAt:json['reviewedAt']==null?null:recordDate(json['reviewedAt']),
      withdrawnAt:json['withdrawnAt']==null?null:recordDate(json['withdrawnAt']));
  }
}
class LeaveLesson {
  final String id,title,room;
  final DateTime startAt,endAt;
  final DateTime? deadline;
  final bool canSubmit;
  final int? pendingCount;
  final LeaveRequest? request;
  const LeaveLesson({required this.id,required this.title,required this.room,required this.startAt,
    required this.endAt,this.deadline,this.canSubmit=false,this.pendingCount,this.request});
  factory LeaveLesson.fromJson(Map<String,dynamic> json,{required bool student}){
    final id=json['lessonId'],title=json['title'],room=json['room'],count=json['pendingCount'];
    final start=recordDate(json['startAt']),end=recordDate(json['endAt']);
    if(id is! String||id.isEmpty||title is! String||room is! String||!end.isAfter(start)||
      (student&&(json['canSubmit'] is! bool||json['deadline'] is! String))||
      (count!=null&&(count is! int||count<0||count>120))){
      throw const FormatException('Invalid leave lesson.');
    }
    final raw=json['request'];
    if(raw!=null&&raw is! Map<String,dynamic>)throw const FormatException('Invalid request.');
    return LeaveLesson(id:id,title:title,room:room,startAt:start,endAt:end,
      deadline:student?recordDate(json['deadline']):null,canSubmit:student&&json['canSubmit']==true,
      pendingCount:count as int?,request:raw==null?null:LeaveRequest.fromJson(raw as Map<String,dynamic>));
  }
}
class LeaveWeek {
  final String role,schoolId,timeZone,source,weekStart,weekEnd;
  final bool truncated;
  final List<LeaveLesson> lessons;
  const LeaveWeek({required this.role,required this.schoolId,required this.timeZone,required this.source,
    required this.weekStart,required this.weekEnd,required this.truncated,required this.lessons});
  factory LeaveWeek.fromJson(Map<String,dynamic> json,{required String schoolId,required String role}){
    if(json['schoolId']!=schoolId||json['role']!=role||!['student','lecturer'].contains(role)||
      !['demo','manual','unconfigured'].contains(json['source'])||json['timeZone'] is! String||
      json['weekStart'] is! String||json['weekEnd'] is! String||
      DateTime.tryParse(json['weekStart'] as String)==null||DateTime.tryParse(json['weekEnd'] as String)==null){
      throw const FormatException('Invalid leave week scope.');
    }
    return LeaveWeek(role:role,schoolId:schoolId,timeZone:json['timeZone'] as String,
      source:json['source'] as String,weekStart:json['weekStart'] as String,weekEnd:json['weekEnd'] as String,
      truncated:json['truncated']==true,
      lessons:recordItems(json['items'],50).map((r)=>LeaveLesson.fromJson(r,student:role=='student')).toList());
  }
}
class LeaveLessonDetail {
  final bool archived;
  final LeaveLesson lesson;
  final String timeZone;
  final List<LeaveRequest> requests;
  const LeaveLessonDetail({required this.lesson,required this.timeZone,required this.requests,this.archived=false});
  factory LeaveLessonDetail.fromJson(Map<String,dynamic> json,{required String schoolId,
    required String role,required String lessonId}){
    if(json['schoolId']!=schoolId||json['role']!=role||json['lessonId']!=lessonId||
      !['student','lecturer'].contains(role)||json['timeZone'] is! String){
      throw const FormatException('Invalid leave detail scope.');
    }
    return LeaveLessonDetail(lesson:LeaveLesson.fromJson(json,student:role=='student'),
      timeZone:json['timeZone'] as String,archived:json['archived']==true,requests:role=='lecturer'?
        recordItems(json['items'],120).map((r)=>LeaveRequest.fromJson(r,lecturer:true)).toList():[]);
  }
}
