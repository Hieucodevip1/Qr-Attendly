import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/models/SchoolMembership.dart';
import 'package:qr_attendly/models/WorkspaceEntryIntent.dart';

SchoolMembership membership(String school, String role) => SchoolMembership.tryFromMap(
  '${role}__$school', {'schoolId': school, 'role': role, 'status': 'active'},
)!;

void main() {
  final a = membership('a', 'student');
  final b = membership('b', 'lecturer');
  final dualRole = membership('a', 'lecturer');
  final independentId = 'self-${List.filled(32, 'b').join()}';
  final independent = SchoolMembership.tryFromMap('lecturer__$independentId', {
    'schoolId': independentId, 'role': 'lecturer', 'status': 'active',
    'kind': 'independent', 'className': 'Test class', 'schoolName': '',
    'courseCode': 'C1', 'sectionCode': 'S1', 'academicYear': '2026-2027',
    'semester': '1', 'termWeeks': 1, 'termStartAt': '2026-08-24T00:00:00Z',
    'termEndAt': '2026-08-31T00:00:00Z',
  })!;

  SchoolMembership? select(WorkspaceEntryIntent intent, List<SchoolMembership> grants,
    {String? last, bool verified = true}) => WorkspaceEntryPolicy.preferred(
      intent: intent, emailVerified: verified, memberships: grants, lastMembershipId: last,
    );

  test('school login enters its unique verified membership, not a different school', () {
    expect(select(const WorkspaceEntryIntent.school('a'), [a]), same(a));
    expect(select(const WorkspaceEntryIntent.school('a'), [a, b], last: b.id), same(a));
    expect(select(const WorkspaceEntryIntent.school('missing'), [a]), isNull);
    expect(select(const WorkspaceEntryIntent.school('a'), [a], verified: false), isNull);
    expect(select(const WorkspaceEntryIntent.school(null), [a]), isNull);
  });

  test('a personal login never needs to choose a school', () {
    expect(select(const WorkspaceEntryIntent.personal(), []), isNull);
    expect(select(const WorkspaceEntryIntent.personal(), [a, b], last: a.id), isNull);
    expect(select(const WorkspaceEntryIntent.personal(), [a], verified: false), isNull);
  });

  test('personal login opens the only unambiguous home directly', () {
    SchoolMembership? home(List<SchoolMembership> grants, {String? last, bool verified = true}) =>
        WorkspaceEntryPolicy.personalHome(
          emailVerified: verified, memberships: grants, lastMembershipId: last);
    expect(home([]), isNull);
    expect(home([a]), same(a));
    expect(home([a], verified: false), isNull);
    expect(home([a, b]), isNull);
    expect(home([a, b], last: b.id), same(b));
    expect(home([a, b], last: 'removed'), isNull);
    expect(home([independent]), same(independent));
    expect(home([a, independent]), same(a));
    expect(home([a, dualRole]), isNull);
    expect(home([a, independent], last: independent.id), same(independent));
    expect(home([a], last: WorkspaceEntryPolicy.personalPreference), same(a));
  });

  test('restore honors account-specific last valid choice and falls back safely', () {
    const resume = WorkspaceEntryIntent.resume();
    expect(select(resume, [a]), same(a));
    expect(select(resume, [a, b]), isNull);
    expect(select(resume, [a, b], last: b.id), same(b));
    expect(select(resume, [a, b], last: 'removed'), isNull);
    expect(select(resume, [a], last: WorkspaceEntryPolicy.personalPreference), isNull);
    expect(select(resume, [a], last: a.id, verified: false), isNull);
    expect(WorkspaceEntryPolicy.preferenceKey('user-a'),
        isNot(WorkspaceEntryPolicy.preferenceKey('user-b')));
  });

  test('two roles in the selected school require a valid last choice or selection', () {
    const school = WorkspaceEntryIntent.school('a');
    expect(select(school, [a, dualRole, b]), isNull);
    expect(select(school, [a, dualRole, b], last: dualRole.id), same(dualRole));
    expect(select(school, [a, dualRole, b], last: b.id), isNull);
  });

  test('independent classes are not auto-selected as official school grants', () {
    const resume = WorkspaceEntryIntent.resume();
    expect(select(resume, [independent], last: independent.id), isNull);
    expect(select(resume, [a, independent]), same(a));
    expect(select(WorkspaceEntryIntent.school(independent.schoolId), [independent]), isNull);
  });

  test('pending or invented administrator membership cannot create a navigation grant', () {
    expect(SchoolMembership.tryFromMap('student__a', {
      'schoolId': 'a', 'role': 'student', 'status': 'pending',
    }), isNull);
    expect(SchoolMembership.tryFromMap('admin__a', {
      'schoolId': 'a', 'role': 'admin', 'status': 'active',
    }), isNull);
  });
}
