import 'package:qr_attendly/models/IndependentTerm.dart';
import 'package:qr_attendly/models/SchoolMembershipRequest.dart';

/// A server-issued membership is different from a membership request.
class SchoolMembership {
  final String id;
  final String schoolId;
  final String role;
  final IndependentTerm? independentTerm;
  final IndependentTerm? demoTerm;
  const SchoolMembership._(this.id, this.schoolId, this.role, this.independentTerm,this.demoTerm);
  IndependentTerm? get academicTerm=>independentTerm??demoTerm;
  bool get independent=>independentTerm!=null;

  bool get lecturer => role == SchoolMembershipRequest.lecturer;

  static SchoolMembership? tryFromMap(String id, Map<String, dynamic> data) {
    final school = data['schoolId'];
    final role = data['role'];
    if (school is! String || school.trim().isEmpty || school.contains('/') ||
        role is! String || !SchoolMembershipRequest.validRole(role) ||
        data['status'] != 'active' ||
        id != SchoolMembershipRequest.requestId(school, role)) {
      return null;
    }
    final independent=isIndependentClassId(school);
    final term=independent&&data['kind']=='independent'?IndependentTerm.tryFromMap(data):null;
    if(independent!=(term!=null)||(!independent&&data['kind']=='independent'))return null;
    final personalDemo=isPersonalDemoSchoolId(school)&&data['kind']=='personal_demo';
    final demoTerm=personalDemo?IndependentTerm.tryFromMap(data):null;
    if(personalDemo&&demoTerm==null||data['kind']=='personal_demo'&&!personalDemo)return null;
    return SchoolMembership._(id, school, role, term,demoTerm);
  }
}
