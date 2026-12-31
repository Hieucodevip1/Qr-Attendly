import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:qr_attendly/config/theme.dart';
import 'package:qr_attendly/config/v2_design.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/V2Components.dart';
import 'package:qr_attendly/views/shared/AttendanceAnalyticsPage.dart';

double contrast(Color a, Color b) {
  final x=a.computeLuminance(),y=b.computeLuminance();
  return x>y?(x+.05)/(y+.05):(y+.05)/(x+.05);
}

void main(){
  test('V2 uses approved brand, surfaces, scalable type and accessible text contrast', (){
    expect(V2Design.brand,const Color(0xFF2858DF));
    expect(lightmode.scaffoldBackgroundColor,const Color(0xFFF1F5FA));
    expect(darkmode.scaffoldBackgroundColor,const Color(0xFF142033));
    expect(lightmode.textTheme.bodyMedium?.fontFamily,'Inter');
    expect(lightmode.textTheme.bodyMedium?.fontSize,15);
    expect(V2Colors.light.ink,const Color(0xFF13263D));
    expect(V2Colors.light.muted,const Color(0xFF54657A));
    expect(darkmode.textTheme.bodyMedium?.fontFamily,'Inter');
    for(final p in [V2Colors.light,V2Colors.dark]){
      expect(contrast(p.ink,p.surface),greaterThanOrEqualTo(4.5));
      expect(contrast(p.muted,p.surface),greaterThanOrEqualTo(4.5));
      expect(contrast(p.accent,p.accentSoft),greaterThanOrEqualTo(4.5));
    }
  });

  for(final theme in [lightmode,darkmode]){
    for(final size in [const Size(320,700),const Size(390,844),const Size(1200,800)]){
      testWidgets('actual V2 controls fit and trigger real callbacks at $size / ${theme.brightness}',(tester)async{
        tester.view.physicalSize=size;
        tester.view.devicePixelRatio=1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        var index=0,retries=0;
        await tester.pumpWidget(MaterialApp(theme:theme,
          builder:(context,child)=>MediaQuery(data:MediaQuery.of(context).copyWith(
            textScaler:TextScaler.linear(size.width==320?1.5:1)),child:child!),
          home:Scaffold(body:StatefulBuilder(builder:(context,update){
            final p=V2Design.of(context),auth=AuthPalette.of(context);
            expect(auth.background,p.background);
            expect(auth.ink,p.ink);
            expect(auth.border,p.line);
            return ListView(padding:const EdgeInsets.all(17),children:[
              V2Heading(title:'Lịch học',subtitle:'Trường thử nghiệm'),
              V2Tabs(tabs:[for(var i=0;i<3;i++)V2Tab(
                key:ValueKey('tab-$i'),label:['Ngày','Tuần','Tháng'][i],
                selected:index==i,onTap:()=>update(()=>index=i))]),
              const SizedBox(height:12),
              const V2Panel(child:V2InformationRow(label:'Thông tin chính thức',value:'Dữ liệu chỉ đọc')),
              V2DataState(icon:Icons.cloud_off_outlined,title:'Không tải được dữ liệu',
                error:true,actionLabel:'Thử lại',onAction:()=>retries++),
            ]);
          })),
        ));
        await tester.pumpAndSettle();
        final second=find.byKey(const ValueKey('tab-1'));
        expect(second.hitTestable(),findsOneWidget);
        await tester.tap(second);
        await tester.pumpAndSettle();
        expect(index,1);
        final button=tester.widget<TextButton>(second);
        expect(button.style!.backgroundColor!.resolve({}),V2Design.colors(theme.brightness).accentSoft);
        expect(button.style!.textStyle!.resolve({})?.fontFamily,V2Design.fontFamily);
        expect(DefaultTextStyle.of(tester.element(find.descendant(of:second,matching:find.text('Tuần')))).style.fontFamily,V2Design.fontFamily);
        await tester.ensureVisible(find.text('Thử lại'));
        await tester.tap(find.text('Thử lại'));
        expect(retries,1);
        expect(tester.takeException(),isNull);
      });
    }
  }

  testWidgets('attendance chart displays counted data, not pending or invented percentages',(tester)async{
    await tester.pumpWidget(GetMaterialApp(theme:lightmode,home:const Scaffold(
      body:AttendanceBreakdown(counts:{'present':7,'late':2,'absent':1,'excused':8,'pending':5}))));
    expect(find.text('7 / 10'),findsOneWidget);
    expect(find.text('2 / 10'),findsOneWidget);
    expect(find.text('1 / 10'),findsOneWidget);
    await tester.pumpWidget(const MaterialApp(home:Scaffold(
      body:AttendanceBreakdown(counts:{'pending':10}))));
    expect(find.textContaining(' / '),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
