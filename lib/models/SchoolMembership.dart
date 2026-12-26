import 'package:qr_attendly/models/SchoolMembershipRequest.dart';

/// A server-issued membership is different from a membership request.
class SchoolMembership {
  final String id;
  final String schoolId;
  final String role;
  const SchoolMembership._(this.id, this.schoolId, this.role);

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
    return SchoolMembership._(id, school, role);
  }
}
