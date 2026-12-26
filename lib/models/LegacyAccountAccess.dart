import 'package:qr_attendly/models/UserScope.dart';

/// Temporary bridge to the existing single-school profiles.
/// This is not a membership authorization model and does not grant privileges.
class LegacyAccountAccess {
  final String schoolId;
  final bool lecturer;
  const LegacyAccountAccess({required this.schoolId, required this.lecturer});

  String get storedRole => lecturer ? 'lecture' : 'student';

  static LegacyAccountAccess? resolve({
    required String email,
    required Map<String, dynamic>? student,
    required Map<String, dynamic>? lecture,
    Map<String, dynamic>? admin,
  }) {
    // Existing dashboards assume a single legacy profile. Never guess a role
    // if two profiles exist, or auto-create a school membership.
    if ((student == null) == (lecture == null) || email.trim().isEmpty) return null;
    final isLecture = lecture != null;
    final profile = (lecture ?? student)!;
    final profileEmail = (profile['email'] ?? '').toString().trim().toLowerCase();
    if (profileEmail != email.trim().toLowerCase()) return null;
    final codeKey = isLecture ? 'lectureId' : 'registrationNumber';
    if ((profile[codeKey] ?? '').toString().trim().isEmpty) return null;
    final role = profile['role'] == null
        ? (isLecture ? UserScope.roleLecturer : UserScope.roleStudent)
        : UserScope.normalizeRole(profile['role'], fallback: '');
    if (isLecture
        ? ![UserScope.roleLecturer, UserScope.roleStaff, UserScope.roleAdmin].contains(role)
        : role != UserScope.roleStudent) return null;
    final school = UserScope.schoolIdOf(profile);
    if (admin != null) {
      final override = UserScope.normalizeRole(admin['role'], fallback: '');
      if ([UserScope.rolePlatformAdmin, UserScope.roleAdmin, UserScope.roleStaff].contains(override)) {
        if (!isLecture) return null;
        if (override != UserScope.rolePlatformAdmin &&
            UserScope.schoolIdOf(admin) != school) return null;
      }
    }
    return LegacyAccountAccess(schoolId: school, lecturer: isLecture);
  }
}
