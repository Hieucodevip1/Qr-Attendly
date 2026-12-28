class SchoolNotification {
  static const types={'attendance_open','leave_submitted','leave_approved','leave_rejected','lesson_reminder','schedule_reminder','lesson_cancelled','makeup_scheduled','academic_risk'};
  final String id,type,lessonId,lessonTitle;
  final DateTime createdAt;
  final DateTime? expiresAt,lessonStartAt;
  final String lessonSectionCode,lessonRoom,changeReason;
  bool get lessonChange=>type=='lesson_cancelled'||type=='makeup_scheduled';
  final bool read,canScan;
  final int? riskPercent,riskThreshold,riskCounted;

  const SchoolNotification({required this.id,required this.type,required this.lessonId,
    required this.lessonTitle,required this.createdAt,required this.read,required this.canScan,this.expiresAt,this.lessonStartAt,this.lessonSectionCode='',this.lessonRoom='',this.changeReason='',this.riskPercent,this.riskThreshold,this.riskCounted});

  factory SchoolNotification.fromJson(Map<String,dynamic> json){
    final id=json['id'],type=json['type'],lessonId=json['lessonId'],title=json['lessonTitle'];
    final created=DateTime.tryParse(json['createdAt']?.toString()??'');
    final expires=DateTime.tryParse(json['expiresAt']?.toString()??'');
    final start=DateTime.tryParse(json['lessonStartAt']?.toString()??'');
    final section=json['lessonSectionCode'];
    if(id is! String||!RegExp(r'^[a-f0-9]{64}$').hasMatch(id)||type is! String||!types.contains(type)||
      lessonId is! String||!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$').hasMatch(lessonId)||
      title is! String||title.length>180||created==null||!created.isUtc||
      json['read'] is! bool||json['canScan'] is! bool||
      (type=='attendance_open'&&(expires==null||!expires.isUtc))||
      (['schedule_reminder','lesson_cancelled','makeup_scheduled'].contains(type)&&(start==null||!start.isUtc))){
      throw const FormatException('Invalid notification.');
    }
    final risk=json['risk'];
    if(type=='academic_risk'&&(risk is! Map||risk['percent'] is! int||risk['threshold'] is! int||risk['counted'] is! int||
      risk['percent']<0||risk['percent']>=risk['threshold']||risk['threshold']<50||risk['threshold']>100||risk['counted']<3||risk['counted']>80)){
      throw const FormatException('Invalid risk snapshot.');
    }
    return SchoolNotification(id:id,type:type,lessonId:lessonId,lessonTitle:title,createdAt:created,
      read:json['read'] as bool,canScan:type=='attendance_open'&&json['canScan']==true,expiresAt:expires,
      riskPercent:type=='academic_risk'?(risk as Map)['percent'] as int:null,
      riskThreshold:type=='academic_risk'?(risk as Map)['threshold'] as int:null,
      riskCounted:type=='academic_risk'?(risk as Map)['counted'] as int:null,
      lessonStartAt:start?.isUtc==true?start:null,lessonSectionCode:section is String&&section.length<=80?section:'',
      lessonRoom:json['lessonRoom'] is String&&(json['lessonRoom'] as String).length<=120?json['lessonRoom'] as String:'',
      changeReason:json['changeReason'] is String&&(json['changeReason'] as String).length<=300?json['changeReason'] as String:'');
  }

  bool scanAvailable(DateTime now)=>canScan&&expiresAt!=null&&now.isBefore(expiresAt!);
}

class SchoolInbox {
  final List<SchoolNotification> items;
  final bool remindersEnabled,schoolRemindersEnabled,truncated;
  final int unread,reminderMinutes;
  final bool openReminderEnabled;
  const SchoolInbox({required this.items,required this.remindersEnabled,
    required this.schoolRemindersEnabled,required this.truncated,required this.unread,
    this.reminderMinutes=10,this.openReminderEnabled=true});
  factory SchoolInbox.fromJson(Map<String,dynamic> json,{required String schoolId,required String role}){
    final rows=json['items'];
    if(json['schoolId']!=schoolId||json['role']!=role||rows is! List||rows.length>50||
      json['remindersEnabled'] is! bool||json['schoolRemindersEnabled'] is! bool){
      throw const FormatException('Invalid inbox scope.');
    }
    final items=rows.map((r){
      if(r is! Map<String,dynamic>)throw const FormatException('Invalid inbox row.');
      final n=SchoolNotification.fromJson(r);
      if(role=='lecturer'&&!['leave_submitted','lesson_reminder','schedule_reminder'].contains(n.type)||
        role=='student'&&!['leave_approved','leave_rejected','attendance_open','schedule_reminder','lesson_cancelled','makeup_scheduled','academic_risk'].contains(n.type)){
        throw const FormatException('Invalid inbox role.');
      }
      return n;
    }).toList(growable:false);
    return SchoolInbox(items:List.unmodifiable(items),remindersEnabled:json['remindersEnabled'] as bool,
      schoolRemindersEnabled:json['schoolRemindersEnabled'] as bool,truncated:json['truncated']==true,
      unread:items.where((n)=>!n.read).length,
      reminderMinutes:reminderLead(json['reminderMinutes']),openReminderEnabled:json['openReminderEnabled']!=false);
  }
}

const reminderLeadOptions=[5,10,15,30];
int reminderLead(Object? value)=>value is int&&reminderLeadOptions.contains(value)?value:10;

/// Server-derived class/occurrence scope, never inferred by the client.
class LessonReminderSettings {
  final bool classScoped,classEnabled,remindersEnabled,schoolRemindersEnabled;
  final int reminderMinutes;
  const LessonReminderSettings({required this.classScoped,required this.classEnabled,
    required this.remindersEnabled,required this.schoolRemindersEnabled,required this.reminderMinutes});
  factory LessonReminderSettings.fromJson(Map<String,dynamic> json,{required String lessonId}){
    if(json['lessonId']!=lessonId||
      ['classScoped','classEnabled','remindersEnabled','schoolRemindersEnabled'].any((key)=>json[key] is! bool)||
      !reminderLeadOptions.contains(json['reminderMinutes']))throw const FormatException('Invalid lesson reminder settings.');
    return LessonReminderSettings(classScoped:json['classScoped'] as bool,classEnabled:json['classEnabled'] as bool,
      remindersEnabled:json['remindersEnabled'] as bool,schoolRemindersEnabled:json['schoolRemindersEnabled'] as bool,
      reminderMinutes:reminderLead(json['reminderMinutes']));
  }
}

/// Bounded bulk operation returned by the authenticated inbox API.
class InboxMutation {
  final int count;
  final bool hasMore;
  const InboxMutation({required this.count,required this.hasMore});
  factory InboxMutation.fromJson(Map<String,dynamic> json){
    final count=json['count'],more=json['hasMore'];
    if(count is! int||count<0||count>200||more is! bool)throw const FormatException('Invalid inbox mutation.');
    return InboxMutation(count:count,hasMore:more);
  }
}

/// Exact receipt for the last soft deletion. An older receipt cannot undo a
/// later deletion of the same message on another device.
class InboxDeletion extends InboxMutation {
  final String operationId;
  final List<String> ids;
  const InboxDeletion({required super.count,required super.hasMore,required this.operationId,required this.ids});
  factory InboxDeletion.fromJson(Map<String,dynamic> json){
    final result=InboxMutation.fromJson(json),op=json['operationId'],raw=json['ids'];
    if(op is! String||!RegExp(r'^[a-f0-9]{32}$').hasMatch(op)||raw is! List||
      raw.length!=result.count||raw.any((id)=>id is! String||!RegExp(r'^[a-f0-9]{64}$').hasMatch(id))||
      raw.toSet().length!=raw.length)throw const FormatException('Invalid deletion receipt.');
    return InboxDeletion(count:result.count,hasMore:result.hasMore,
      operationId:op,ids:List<String>.unmodifiable(raw.cast<String>()));
  }
}
