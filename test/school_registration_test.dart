import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/SchoolRegistration.dart';

void main() {
  test('school registration normalizes ids and validates international fields', () {
    expect(SchoolRegistration.normalizeId(' SG-Demo '), 'sg-demo');
    for (final invalid in ['a', 'a/b', 'a b', '-ab', 'A-B', List.filled(41, 'a').join()]) {
      expect(SchoolRegistration.validId(invalid), isFalse);
    }
    expect(SchoolRegistration.validId('sg-demo'), isTrue);
    expect(SchoolRegistration.validWebsite('https://school.example.test'), isTrue);
    for (final invalid in ['http://school.example.test', 'https://', 'https://user@school.example.test',
      'https://school.example.test/a b']) {
      expect(SchoolRegistration.validWebsite(invalid), isFalse);
    }
  });
  test('registration payload cannot grant privileges', () {
    const valid = SchoolRegistration(schoolId: 'sg-demo', name: 'Demo School',
      countryCode: 'SG', website: 'https://school.example.test', representativeName: 'Demo Person');
    expect(valid.isValid, isTrue);
    final data = valid.pendingFields('rep@example.test');
    expect(data['status'], 'pending');
    expect(data['contactEmail'], 'rep@example.test');
    expect(data.containsKey('role'), isFalse);
    const invalid = SchoolRegistration(schoolId: 'sg-demo', name: 'Demo School',
      countryCode: 'ZZ', website: 'https://school.example.test', representativeName: 'Demo Person');
    expect(invalid.isValid, isFalse);
    expect(() => invalid.pendingFields('rep@example.test'), throwsArgumentError);
  });
}
