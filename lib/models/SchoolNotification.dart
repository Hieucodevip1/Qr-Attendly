class SchoolNotification {
  static const types={'attendance_open','leave_submitted','leave_approved','leave_rejected','lesson_reminder'};
  final String id,type,lessonId,lessonTitle;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final bool read,canScan;

  const SchoolNotification({required this.id,required this.type,required this.lessonId,
    required this.lessonTitle,required this.createdAt,required this.read,required this.canScan,this.expiresAt});

  factory SchoolNotification.fromJson(Map<String,dynamic> json){
    final id=json['id'],type=json['type'],lessonId=json['lessonId'],title=json['lessonTitle'];
    final created=DateTime.tryParse(json['createdAt']?.toString()??'');
    final expires=DateTime.tryParse(json['expiresAt']?.toString()??'');
    if(id is! String||!RegExp(r'^[a-f0-9]{64}$').hasMatch(id)||type is! String||!types.contains(type)||
      lessonId is! String||!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$').hasMatch(lessonId)||
      title is! String||title.length>180||created==null||!created.isUtc||
      json['read'] is! bool||json['canScan'] is! bool||
      (type=='attendance_open'&&(expires==null||!expires.isUtc))){
      throw const FormatException('Invalid notification.');
    }
    return SchoolNotification(id:id,type:type,lessonId:lessonId,lessonTitle:title,createdAt:created,
      read:json['read'] as bool,canScan:type=='attendance_open'&&json['canScan']==true,expiresAt:expires);
  }

  bool scanAvailable(DateTime now)=>canScan&&expiresAt!=null&&now.isBefore(expiresAt!);
}

class SchoolInbox {
  final List<SchoolNotification> items;
  final bool remindersEnabled,schoolRemindersEnabled,truncated;
  final int unread;
  const SchoolInbox({required this.items,required this.remindersEnabled,
    required this.schoolRemindersEnabled,required this.truncated,required this.unread});
  factory SchoolInbox.fromJson(Map<String,dynamic> json,{required String schoolId,required String role}){
    final rows=json['items'];
    if(json['schoolId']!=schoolId||json['role']!=role||rows is! List||rows.length>50||
      json['remindersEnabled'] is! bool||json['schoolRemindersEnabled'] is! bool){
      throw const FormatException('Invalid inbox scope.');
    }
    final items=rows.map((r){
      if(r is! Map<String,dynamic>)throw const FormatException('Invalid inbox row.');
      final n=SchoolNotification.fromJson(r);
      if(role=='lecturer'&&!['leave_submitted','lesson_reminder'].contains(n.type)||
        role=='student'&&!['leave_approved','leave_rejected','attendance_open'].contains(n.type)){
        throw const FormatException('Invalid inbox role.');
      }
      return n;
    }).toList(growable:false);
    return SchoolInbox(items:List.unmodifiable(items),remindersEnabled:json['remindersEnabled'] as bool,
      schoolRemindersEnabled:json['schoolRemindersEnabled'] as bool,truncated:json['truncated']==true,
      unread:items.where((n)=>!n.read).length);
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
