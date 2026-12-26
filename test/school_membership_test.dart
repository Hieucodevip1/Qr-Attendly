import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';

void main() {
  const active = {'schoolId': 'demo-b', 'role': 'student', 'status': 'active'};
  test('only active matching grants can enter the workspace', () {
    final member = SchoolMembership.tryFromMap('student__demo-b', active);
    expect(member?.schoolId, 'demo-b');
    expect(member?.lecturer, false);
    for (final status in ['pending', 'approved', 'rejected', 'revoked']) {
      expect(SchoolMembership.tryFromMap('student__demo-b', {...active, 'status': status}), isNull);
    }
    expect(SchoolMembership.tryFromMap('student__demo-a', active), isNull);
    expect(SchoolMembership.tryFromMap('lecturer__demo-b', active), isNull);
    expect(SchoolMembership.tryFromMap('admin__demo-b', {...active, 'role': 'admin'}), isNull);
    expect(SchoolMembership.tryFromMap('student__demo-b', {
      'schoolId': 'demo-b', 'requestedRole': 'student', 'status': 'approved',
    }), isNull);
    expect(SchoolMembership.tryFromMap('student__a/b', {...active, 'schoolId': 'a/b'}), isNull);
  });
  test('same account can have different school and role grants', () {
    expect(SchoolMembership.tryFromMap('lecturer__demo-a', {
      'schoolId': 'demo-a', 'role': 'lecturer', 'status': 'active',
    })?.lecturer, true);
    expect(SchoolMembership.tryFromMap('student__demo-b', active)?.lecturer, false);
  });
}
