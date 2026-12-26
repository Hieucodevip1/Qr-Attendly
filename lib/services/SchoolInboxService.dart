import 'package:qr_attendly/models/SchoolNotification.dart';
import 'package:qr_attendly/services/AttendanceContext.dart';

class SchoolInboxService {
  final String uid,schoolId,role;
  const SchoolInboxService({required this.uid,required this.schoolId,required this.role});

  Future<Map<String,dynamic>> _call(String action,[Map<String,dynamic> data=const {}]) async{
    requireAttendanceAccount(uid);
    final client=attendanceClient(uid);
    try{
      final result=await client.notifications(schoolId:schoolId,role:role,action:action,data:data);
      requireAttendanceAccount(uid);
      return result;
    }finally{client.close();}
  }
  Future<SchoolInbox> list()async=>SchoolInbox.fromJson(await _call('list'),schoolId:schoolId,role:role);
  Future<void> read(String id)async{await _call('read',{'id':id});}
  Future<void> reminders(bool enabled)async{await _call('preferences',{'remindersEnabled':enabled});}
}
