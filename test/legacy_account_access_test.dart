import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/LegacyAccountAccess.dart';

void main() {
  const email = 'person@example.test';
  final student = <String, dynamic>{
    'email': email, 'registrationNumber': 'S01', 'schoolId': 'demo-a',
    'role': 'student',
  };
  final lecture = <String, dynamic>{
    'email': email, 'lectureId': 'L01', 'schoolId': 'demo-b',
    'role': 'lecturer',
  };

  test('email resolves a single existing profile without defaulting to another school', () {
    final access = LegacyAccountAccess.resolve(email: email.toUpperCase(),
      student: student, lecture: null);
    expect(access?.storedRole, 'student');
    expect(access?.schoolId, 'demo-a');
    final other = LegacyAccountAccess.resolve(email: email,
      student: null, lecture: lecture);
    expect(other?.storedRole, 'lecture');
    expect(other?.schoolId, 'demo-b');
  });

  test('missing, duplicate, wrong email and incompatible role fail closed', () {
    expect(LegacyAccountAccess.resolve(email: email, student: null, lecture: null), isNull);
    expect(LegacyAccountAccess.resolve(email: email, student: student, lecture: lecture), isNull);
    expect(LegacyAccountAccess.resolve(email: 'other@example.test', student: student, lecture: null), isNull);
    expect(LegacyAccountAccess.resolve(email: email,
      student: {...student, 'role': 'admin'}, lecture: null), isNull);
    expect(LegacyAccountAccess.resolve(email: email,
      student: {...student, 'registrationNumber': ''}, lecture: null), isNull);
  });

  test('school override cannot silently authorize a different school', () {
    expect(LegacyAccountAccess.resolve(email: email, student: null, lecture: lecture,
      admin: {'role': 'admin', 'schoolId': 'demo-a'}), isNull);
    expect(LegacyAccountAccess.resolve(email: email, student: student, lecture: null,
      admin: {'role': 'platform_admin'}), isNull);
    expect(LegacyAccountAccess.resolve(email: email, student: null, lecture: lecture,
      admin: {'role': 'staff', 'schoolId': 'demo-b'})?.schoolId, 'demo-b');
  });
}
