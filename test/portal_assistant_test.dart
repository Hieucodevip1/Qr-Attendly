import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/services/PortalAssistant.dart';
void main(){
  test('Vietnamese and English read-only questions map to the correct role',(){
    expect(portalIntent('Có bao nhiêu trường?',platform:true),PortalIntent.schools);
    expect(portalIntent('Dịch vụ nào cần kiểm tra?',platform:true),PortalIntent.operations);
    expect(portalIntent('Hoạt động QR 30 ngày',platform:true),PortalIntent.activity);
    expect(portalIntent('Lớp nào có nguy cơ?',platform:false),PortalIntent.risks);
    expect(portalIntent('Có bao nhiêu lượt vắng?',platform:false),PortalIntent.absences);
    expect(portalIntent('Buổi nghỉ và học bù?',platform:false),PortalIntent.lessonChanges);
    expect(portalIntent('Attendance rate?',platform:false),PortalIntent.attendance);
  });
  test('refuses mutations and cross-role intents',(){
    expect(portalIntent('Xóa tài khoản sinh viên',platform:true),PortalIntent.unsupported);
    expect(portalIntent('Gửi cảnh báo cho lớp',platform:false),PortalIntent.unsupported);
    expect(portalIntent('Tỷ lệ chuyên cần?',platform:true),PortalIntent.unsupported);
    expect(portalIntent('How many schools?',platform:false),PortalIntent.unsupported);
    expect(portalIntent('Approve change attendance',platform:false),PortalIntent.unsupported);
  });
}
