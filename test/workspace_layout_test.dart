import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/config/theme.dart';
import 'package:qr_attendly/views/shared/AuthShell.dart';
import 'package:qr_attendly/views/shared/WorkspaceLayout.dart';

void main(){
  test('responsive policy honors narrow screens and large text',(){
    expect(WorkspaceLayout.wideNavigation(320,1),isFalse);
    expect(WorkspaceLayout.wideNavigation(1200,1),isTrue);
    expect(WorkspaceLayout.wideNavigation(1200,2),isFalse);
    expect(WorkspaceLayout.columns(700,1),2);
    expect(WorkspaceLayout.columns(700,2),1);
    expect(WorkspaceLayout.columnWidth(700,2),344);
  });
  for(final size in [const Size(320,640),const Size(1280,800)]){
    for(final theme in [lightmode,darkmode]){
      testWidgets('workspace cards fit ${size.width} ${theme.brightness}',(tester)async{
        tester.view.physicalSize=size;
        tester.view.devicePixelRatio=1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(MaterialApp(theme:theme,home:AuthShell(workspace:true,child:
          WorkspaceActionGrid(children:[
            OutlinedButton(key:const Key('a'),onPressed:(){},child:const Text('Quản lý thông báo trường và lớp học phần')),
            OutlinedButton(key:const Key('b'),onPressed:(){},child:const Text('Attendance analytics and records')),
          ]))));
        await tester.pumpAndSettle();
        final first=tester.getRect(find.byKey(const Key('a'))),second=tester.getRect(find.byKey(const Key('b')));
        if(size.width>=960){expect(first.top,second.top);expect(first.right,lessThan(second.left));}
        else{expect(first.bottom,lessThan(second.top));}
        expect(tester.takeException(),isNull);
      });
    }
  }
}
