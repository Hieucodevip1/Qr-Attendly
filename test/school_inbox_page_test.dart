import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/SchoolNotification.dart';
import 'package:qr_attendly/services/SchoolInboxService.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/SchoolInboxPage.dart';
import 'package:qr_attendly/views/shared/LessonReminderTile.dart';

class FakeInbox extends SchoolInboxService {
  FakeInbox(String role) : super(uid: 'test-user', schoolId: 'demo-school', role: role) {
    items.addAll([
      for (final letter in ['a','b']) SchoolNotification(
        id: List.filled(64,letter).join(),
        type: role=='student'?'leave_approved':'leave_submitted',
        lessonId: 'demo-$letter', lessonTitle: 'Demo $letter',
        createdAt: DateTime.utc(2026,12,27), read: letter=='b', canScan: false,
      ),
    ]);
  }
  final items=<SchoolNotification>[];
  final hidden=<String,SchoolNotification>{};
  bool master=false,open=true,personal=true;
  int minutes=10;
  @override
  Future<void> reminders(bool enabled)async{master=enabled;}
  @override
  Future<void> reminderMinutes(int value)async{minutes=value;}
  @override
  Future<void> openReminder(bool enabled)async{open=enabled;}
  @override
  Future<LessonReminderSettings> lessonSettings(String lessonId,{bool? enabled})async{
    if(enabled!=null)personal=enabled;
    return LessonReminderSettings(classScoped:true,classEnabled:personal,remindersEnabled:master,
      schoolRemindersEnabled:true,reminderMinutes:minutes);
  }
  @override
  Future<SchoolInbox> list() async=>SchoolInbox(
    items: List.unmodifiable(items), remindersEnabled: master,reminderMinutes:minutes,openReminderEnabled:open,
    schoolRemindersEnabled: true, truncated: false,
    unread: items.where((item)=>!item.read).length,
  );
  @override
  Future<void> read(String id) async {
    final index=items.indexWhere((n)=>n.id==id);
    final n=items[index];
    items[index]=SchoolNotification(id:n.id,type:n.type,lessonId:n.lessonId,
      lessonTitle:n.lessonTitle,createdAt:n.createdAt,read:true,canScan:n.canScan,expiresAt:n.expiresAt);
  }
  @override
  Future<InboxMutation> readAll() async {
    final ids=items.where((n)=>!n.read).map((n)=>n.id).toList();
    for(final id in ids){await read(id);}
    return InboxMutation(count:ids.length,hasMore:false);
  }
  InboxDeletion _hide(List<String> ids){
    for(final id in ids){
      hidden[id]=items.firstWhere((n)=>n.id==id);
      items.removeWhere((n)=>n.id==id);
    }
    return InboxDeletion(count:ids.length,hasMore:false,
      operationId:List.filled(32,'c').join(),ids:ids);
  }
  @override
  Future<InboxDeletion> hide(String id) async=>_hide([id]);
  @override
  Future<InboxDeletion> hideRead() async=>_hide(items.where((n)=>n.read).map((n)=>n.id).toList());
  @override
  Future<InboxMutation> restore(InboxDeletion receipt) async{
    var count=0;
    for(final id in receipt.ids){
      final restored=hidden.remove(id);
      if(restored!=null){items.add(restored);count++;}
    }
    return InboxMutation(count:count,hasMore:false);
  }
}
void main(){
  testWidgets('V2 inbox separates settings and refreshes preference after return',(tester)async{
    final service=FakeInbox('student');
    await tester.pumpWidget(GetMaterialApp(translations:AppTranslations(),locale:const Locale('en','US'),
      home:SchoolInboxPage(uid:service.uid,schoolId:service.schoolId,role:service.role,
        schoolName:'Demo school',service:service,view:InboxView.inbox)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('inbox-filter-all')),findsOneWidget);
    expect(find.byKey(const Key('inbox-reminders')),findsNothing);
    await tester.tap(find.byKey(const Key('inbox-settings')));
    await tester.pumpAndSettle();
    final reminder=find.byKey(const Key('inbox-reminders'));
    expect(reminder,findsOneWidget);
    expect(find.byKey(const Key('inbox-filter-all')),findsNothing);
    await tester.tap(reminder);
    await tester.pumpAndSettle();
    expect(service.master,isTrue);
    await tester.tap(find.byKey(const Key('dashboard-detail-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('inbox-filter-all')),findsOneWidget);
    expect(find.byKey(const Key('inbox-reminders')),findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('student master and lead settings, per-class setting survives master off', (tester)async{
    final service=FakeInbox('student');
    await tester.pumpWidget(GetMaterialApp(translations:AppTranslations(),locale:const Locale('en','US'),
      home:SchoolInboxPage(uid:service.uid,schoolId:service.schoolId,role:service.role,
        schoolName:'Demo school',service:service)));
    await tester.pumpAndSettle();
    final master=find.byKey(const Key('inbox-reminders'));
    expect(tester.widget<SwitchListTile>(master).value,isFalse);
    await tester.tap(master);
    await tester.pumpAndSettle();
    expect(service.master,isTrue);
    final switchTheme=Theme.of(tester.element(master)).switchTheme;
    expect(switchTheme.trackColor?.resolve({WidgetState.selected}),const Color(0xFF2563EB));
    expect(switchTheme.thumbColor?.resolve({WidgetState.selected}),Colors.white);
    expect(switchTheme.trackColor?.resolve({}),isNot(const Color(0xFF2563EB)));
    final lead=find.byKey(const Key('inbox-reminder-lead'));
    await tester.tap(lead);
    await tester.pumpAndSettle();
    await tester.tap(find.text('15 minutes').last);
    await tester.pumpAndSettle();
    expect(service.minutes,15);
    expect(find.byKey(const Key('inbox-open-reminder')),findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(GetMaterialApp(translations:AppTranslations(),locale:const Locale('en','US'),
      home:Scaffold(body:LessonReminderTile(lessonId:'demo-01',service:service))));
    await tester.pumpAndSettle();
    final lesson=find.byKey(const Key('lesson-reminder-switch'));
    await tester.tap(lesson);
    await tester.pumpAndSettle();
    expect(service.personal,isFalse);
    service.master=false;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(GetMaterialApp(translations:AppTranslations(),locale:const Locale('en','US'),
      home:Scaffold(body:LessonReminderTile(lessonId:'demo-01',service:service))));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(lesson).value,isFalse);
    expect(tester.widget<SwitchListTile>(lesson).onChanged,isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('lecturer can turn off attendance-open reminder without turning off teaching reminders',(tester)async{
    final service=FakeInbox('lecturer')..master=true;
    await tester.pumpWidget(GetMaterialApp(translations:AppTranslations(),locale:const Locale('en','US'),
      home:SchoolInboxPage(uid:service.uid,schoolId:service.schoolId,role:service.role,
        schoolName:'Demo school',service:service)));
    await tester.pumpAndSettle();
    final open=find.byKey(const Key('inbox-open-reminder'));
    final switchTheme=Theme.of(tester.element(open)).switchTheme;
    expect(switchTheme.trackColor?.resolve({WidgetState.selected}),const Color(0xFF2563EB));
    expect(switchTheme.thumbColor?.resolve({WidgetState.selected}),Colors.white);
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(service.open,isFalse);
    expect(service.master,isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for(final role in ['student','lecturer']){
    testWidgets('personal inbox $role filters, deletes, undoes and confirms bulk actions', (tester)async{
      tester.view.physicalSize=const Size(320,700);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final service=FakeInbox(role),id=List.filled(64,'a').join();
      await tester.pumpWidget(GetMaterialApp(
        translations:AppTranslations(),
        locale:const Locale('vi','VN'),
        fallbackLocale:const Locale('en','US'),
        supportedLocales:const [Locale('vi','VN'),Locale('en','US')],
        localizationsDelegates:GlobalMaterialLocalizations.delegates,
        theme:ThemeData(brightness:role=='student'?Brightness.light:Brightness.dark),
        home:SchoolInboxPage(uid:service.uid,schoolId:service.schoolId,role:role,
          schoolName:'Demo school',service:service),
      ));
      await tester.pumpAndSettle();
      final master=find.byKey(const Key('inbox-reminders'));
      final switchTheme=Theme.of(tester.element(master)).switchTheme;
      expect(switchTheme.trackColor?.resolve({WidgetState.selected}),const Color(0xFF2563EB));
      expect(switchTheme.thumbColor?.resolve({WidgetState.selected}),Colors.white);
      expect(switchTheme.trackColor?.resolve({WidgetState.disabled,WidgetState.selected}),isNot(const Color(0xFF2563EB)));
      final all=find.byKey(const Key('inbox-filter-all'));
      final unread=find.byKey(const Key('inbox-filter-unread'));
      final menu=find.byKey(const Key('inbox-actions'));
      final undo=find.byKey(const Key('inbox-undo'));
      Future<void> visible(Finder target)async{
        await tester.scrollUntilVisible(target,100,scrollable:find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
      }
      expect(tester.widget<TextButton>(all).style!.backgroundColor!.resolve({}),isNot(Colors.transparent));
      await visible(unread);
      await tester.tap(unread);
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(unread).style!.backgroundColor!.resolve({}),isNot(Colors.transparent));
      expect(tester.widget<TextButton>(all).style!.backgroundColor!.resolve({}),Colors.transparent);
      final remove=find.byKey(ValueKey('inbox-delete-$id'));
      await visible(remove);
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(service.items.length,1);
      expect(find.byKey(ValueKey('inbox-delete-$id')),findsNothing);
      expect(undo,findsOneWidget);
      await tester.tap(undo);
      await tester.pumpAndSettle();
      expect(service.items.firstWhere((n)=>n.id==id).read,isFalse);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Đánh dấu tất cả đã đọc'));
      await tester.pumpAndSettle();
      expect(service.items.every((n)=>n.read),isTrue);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xóa thông báo đã đọc'));
      await tester.pumpAndSettle();
      expect(service.items.length,2);
      await tester.tap(find.widgetWithText(TextButton,'Hủy'));
      await tester.pumpAndSettle();
      expect(service.items.length,2);
      await tester.tap(menu);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xóa thông báo đã đọc'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton,'Xóa'));
      await tester.pumpAndSettle();
      expect(service.items,isEmpty);
      await tester.tap(undo);
      await tester.pumpAndSettle();
      expect(service.items.length,2);
      expect(service.items.every((n)=>n.read),isTrue);
      expect(tester.takeException(),isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
