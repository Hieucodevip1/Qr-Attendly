import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/UserScope.dart';

void main() {
  const student = {
    'schoolId': 'a',
    'registrationNumber': 'SV01',
    'role': 'student',
  };
  bool studentLogin({
    String uid = 'uid-a',
    String profileUid = 'uid-a',
    String school = 'a',
    String code = 'SV01',
    Map<String, dynamic> profile = student,
  }) => UserScope.matchesLogin(
    authenticatedUid: uid,
    profileUid: profileUid,
    schoolId: school,
    accountCode: code,
    lecturer: false,
    profile: profile,
  );

  test('login must bind the authenticated UID, school and student code', () {
    expect(studentLogin(), isTrue);
    expect(studentLogin(uid: 'another-user'), isFalse);
    expect(studentLogin(uid: ''), isFalse);
    expect(studentLogin(school: 'b'), isFalse);
    expect(studentLogin(code: 'SV02'), isFalse);
    expect(studentLogin(profile: {...student, 'role': 'admin'}), isFalse);
    expect(studentLogin(profile: {...student, 'role': 'unknown'}), isFalse);
  });

  test('legacy student profiles belong only to the default school', () {
    const profile = {'registrationNumber': 'SV01'};
    expect(studentLogin(school: 'qnu', profile: profile), isTrue);
    expect(studentLogin(school: 'a', profile: profile), isFalse);
  });

  test('lecturer login never accepts a student or platform role in profile', () {
    bool login(String role) => UserScope.matchesLogin(
      authenticatedUid: 'uid',
      profileUid: 'uid',
      schoolId: 'a',
      accountCode: 'GV01',
      lecturer: true,
      profile: {'schoolId': 'a', 'lectureId': 'GV01', 'role': role},
    );
    expect(login('lecturer'), isTrue);
    expect(login('staff'), isTrue);
    expect(login('student'), isFalse);
    expect(login('platform_admin'), isFalse);
  });

  test('platform admin is represented separately from school admin', () {
    const scope = UserScope(role: UserScope.rolePlatformAdmin);
    expect(scope.isAdmin, isTrue);
    expect(scope.isStaff, isTrue);
    expect(scope.isPlatformAdmin, isTrue);
    expect(const UserScope(role: UserScope.roleAdmin).isPlatformAdmin, isFalse);
    expect(UserScope.normalizeRole('platform_admin'), UserScope.rolePlatformAdmin);
  });
}
