import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_attendly/translations/AppTranslations.dart';
import 'package:qr_attendly/views/shared/CameraPermissionFeedback.dart';

void main(){
  for(final error in [MobileScannerErrorCode.permissionDenied,MobileScannerErrorCode.genericError]){
    testWidgets('scanner failure returns to the preceding screen: ${error.name}',(tester)async{
      await tester.pumpWidget(GetMaterialApp(translations:AppTranslations(),locale:const Locale('en','US'),
        home:Scaffold(body:Builder(builder:(context)=>TextButton(
          child:const Text('Open scan'),onPressed:()=>Navigator.of(context).push<void>(
            MaterialPageRoute(builder:(scanContext)=>Scaffold(body:TextButton(
              child:const Text('Simulate camera error'),
              onPressed:()=>returnFromCameraFailure(scanContext,MobileScannerException(errorCode:error)),
            )))),
        )))));
      await tester.tap(find.text('Open scan'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simulate camera error'));
      await tester.pumpAndSettle();
      expect(find.text('Open scan'),findsOneWidget);
      expect(find.text('Simulate camera error'),findsNothing);
      expect(find.byType(SnackBar),findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}
