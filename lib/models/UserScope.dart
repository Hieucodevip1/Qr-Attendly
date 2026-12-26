/// Organization scope and role of an account.
///
/// Role hierarchy: admin (Quản trị trường) > staff (Giáo vụ khoa) >
/// lecturer (Giảng viên) > student (Sinh viên). Every account, timetable
/// session, semester config and attendance record belongs to a school
/// (`schoolId`) and optionally to a faculty (`facultyId`).
class UserScope {
  static const String defaultSchoolId = 'qnu';
  static const String roleAdmin = 'admin';
  static const String roleStaff = 'staff';
  static const String roleLecturer = 'lecturer';
  static const String roleStudent = 'student';

  final String schoolId;
  final String facultyId;

  /// One of [roleAdmin], [roleStaff], [roleLecturer], [roleStudent].
  final String role;

  /// Display name of the faculty/department (e.g. "Công nghệ thông tin").
  final String facultyName;

  const UserScope({
    this.schoolId = defaultSchoolId,
    this.facultyId = '',
    this.role = roleStudent,
    this.facultyName = '',
  });

  bool get isAdmin => role == roleAdmin;

  /// Staff (giáo vụ) or admin can manage timetables and see reports.
  bool get isStaff => role == roleStaff || role == roleAdmin;

  bool get isStudent => role == roleStudent;

  bool get isLecturer => role == roleLecturer || isStaff;

  /// Whether the account is scoped to one faculty (giáo vụ khoa).
  bool get isFacultyScoped => !isAdmin && facultyId.trim().isNotEmpty;

  String get roleLabelKey {
    switch (role) {
      case roleAdmin:
        return 'roleAdmin';
      case roleStaff:
        return 'roleStaff';
      case roleLecturer:
        return 'roleLecturer';
      default:
        return 'roleStudent';
    }
  }

  /// Normalises any stored role string; unknown values fall back to [fallback].
  static String normalizeRole(dynamic raw, {String fallback = roleStudent}) {
    final value = (raw ?? '').toString().trim().toLowerCase();
    switch (value) {
      case roleAdmin:
      case 'quan_tri':
      case 'quantri':
        return roleAdmin;
      case roleStaff:
      case 'giao_vu':
      case 'giaovu':
        return roleStaff;
      case roleLecturer:
      case 'lecture':
      case 'teacher':
      case 'giang_vien':
        return roleLecturer;
      case roleStudent:
        return roleStudent;
      default:
        return fallback;
    }
  }

  factory UserScope.fromMap(
    Map<String, dynamic> map, {
    String fallbackRole = roleStudent,
  }) {
    final school = (map['schoolId'] ?? '').toString().trim();
    return UserScope(
      schoolId: school.isEmpty ? defaultSchoolId : school,
      facultyId: (map['facultyId'] ?? '').toString().trim(),
      role: normalizeRole(map['role'], fallback: fallbackRole),
      facultyName:
          (map['facultyName'] ?? map['department'] ?? '').toString().trim(),
    );
  }

  Map<String, dynamic> toMap() => {
    'schoolId': schoolId,
    'facultyId': facultyId,
    'role': role,
  };

  UserScope copyWith({
    String? schoolId,
    String? facultyId,
    String? role,
    String? facultyName,
  }) {
    return UserScope(
      schoolId: schoolId ?? this.schoolId,
      facultyId: facultyId ?? this.facultyId,
      role: role ?? this.role,
      facultyName: facultyName ?? this.facultyName,
    );
  }

  @override
  String toString() =>
      'UserScope(school=$schoolId, faculty=$facultyId, role=$role)';
}
