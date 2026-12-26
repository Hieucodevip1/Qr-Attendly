import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/models/SchoolNotification.dart';
import 'package:qr_attendly/services/SchoolInboxService.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/SchoolInboxPage.dart';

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
  @override
  Future<SchoolInbox> list() async=>SchoolInbox(
    items: List.unmodifiable(items), remindersEnabled: false,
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
      expect(tester.widget<ChoiceChip>(all).labelStyle?.color,Colors.white);
      await visible(unread);
      await tester.tap(unread);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(unread).selected,isTrue);
      expect(tester.widget<ChoiceChip>(unread).labelStyle?.color,Colors.white);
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
