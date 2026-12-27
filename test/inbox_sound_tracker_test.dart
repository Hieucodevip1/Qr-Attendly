import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/SchoolNotification.dart';
import 'package:qr_attendly/services/WorkspaceSound.dart';

SchoolNotification item(String id,int minute,{bool read=false})=>SchoolNotification(
  id:id,type:'schedule_reminder',lessonId:'demo-01',lessonTitle:'Demo course',
  createdAt:DateTime.utc(2026,12,27,0,minute),read:read,canScan:false);

void main(){
  test('sound only for fresh unread notices, once per batch; no replay on refresh or undo',(){
    final tracker=InboxSoundTracker(),a=item('a',1),b=item('b',2),c=item('c',3);
    bool seen(List<SchoolNotification> rows)=>tracker.observe('uid','school','student',rows);
    expect(seen([a]),isFalse);
    expect(seen([a]),isFalse);
    expect(seen([b,a]),isTrue);
    expect(seen([b,a]),isFalse);
    expect(seen([a]),isFalse);
    expect(seen([b,a]),isFalse); // Undo.
    expect(seen([item('c',3,read:true),b,a]),isFalse);
    expect(seen([c,b,a]),isFalse);
    expect(seen([item('older',0),b]),isFalse);
    expect(seen([item('new',4),item('new2',5)]),isTrue);
  });
  test('independent school, role and account baselines',(){
    final tracker=InboxSoundTracker(),a=item('a',1),b=item('b',2);
    expect(tracker.observe('u1','s1','student',[a]),isFalse);
    expect(tracker.observe('u1','s1','lecturer',[a,b]),isFalse);
    expect(tracker.observe('u1','s2','student',[a,b]),isFalse);
    expect(tracker.observe('u1','s1','student',[a,b]),isTrue);
    expect(tracker.observe('u2','s1','student',[a,b]),isFalse);
    expect(tracker.observe('u1','s1','student',[a,b]),isFalse);
  });
}
