import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/SchoolMembershipRequest.dart';

void main() {
  test('same account may request different schools and roles without collisions', () {
    final ids = {
      SchoolMembershipRequest.requestId('qnu', SchoolMembershipRequest.student),
      SchoolMembershipRequest.requestId('demo-b', SchoolMembershipRequest.student),
      SchoolMembershipRequest.requestId('qnu', SchoolMembershipRequest.lecturer),
    };
    expect(ids.length, 3);
    expect(ids, contains('student__qnu'));
  });

  test('request serialization always writes pending and never privileged claims', () {
    const request = SchoolMembershipRequest(schoolId: 'qnu',
      requestedRole: SchoolMembershipRequest.lecturer, status: SchoolMembershipRequest.approved);
    expect(request.toPendingMap(), {
      'schoolId': 'qnu', 'requestedRole': 'lecturer', 'status': 'pending',
    });
    expect(SchoolMembershipRequest.validRole('platform_admin'), isFalse);
    expect(() => SchoolMembershipRequest.requestId('qnu', 'admin'), throwsArgumentError);
    expect(() => SchoolMembershipRequest.requestId('bad/path', 'student'), throwsArgumentError);
  });
}
