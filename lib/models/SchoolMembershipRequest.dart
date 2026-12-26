/// User-submitted request, not a permission grant. Pending requests and even
/// approved request documents must never authorize a legacy dashboard.
class SchoolMembershipRequest {
  static const student = 'student';
  static const lecturer = 'lecturer';
  static const pending = 'pending';
  static const approved = 'approved';
  static const rejected = 'rejected';

  final String schoolId;
  final String requestedRole;
  final String status;
  const SchoolMembershipRequest({
    required this.schoolId, required this.requestedRole, this.status = pending,
  });

  static bool validRole(String value) => value == student || value == lecturer;

  static String requestId(String schoolId, String role) {
    if (schoolId.trim().isEmpty || schoolId.contains('/') || !validRole(role)) {
      throw ArgumentError('Invalid school or role.');
    }
    return '${role}__$schoolId';
  }

  String get id => requestId(schoolId, requestedRole);

  factory SchoolMembershipRequest.fromMap(Map<String, dynamic> data) =>
      SchoolMembershipRequest(
        schoolId: (data['schoolId'] ?? '').toString(),
        requestedRole: (data['requestedRole'] ?? '').toString(),
        status: (data['status'] ?? '').toString(),
      );

  Map<String, dynamic> toPendingMap() {
    // Construct the minimal write explicitly instead of serializing status.
    // UI code cannot turn a request into an approval.
    return {'schoolId': schoolId, 'requestedRole': requestedRole, 'status': pending};
  }
}
