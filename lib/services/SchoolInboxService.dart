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
  Future<InboxMutation> readAll()async=>InboxMutation.fromJson(await _call('read-all'));
  Future<InboxDeletion> hide(String id)async=>InboxDeletion.fromJson(await _call('hide',{'id':id}));
  Future<InboxDeletion> hideRead()async=>InboxDeletion.fromJson(await _call('hide-read'));
  Future<InboxMutation> restore(InboxDeletion receipt)async=>InboxMutation.fromJson(
    await _call('restore',{'ids':receipt.ids,'operationId':receipt.operationId}));
  Future<void> reminders(bool enabled)async{await _call('preferences',{'remindersEnabled':enabled});}
}
