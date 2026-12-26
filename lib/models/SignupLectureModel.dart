class LectureModel {
  final String name;
  final String email;
  final String lectureId;
  final String department;
  final List<String> courses;
  final List<String> modules;
  final String schoolId;
  final String facultyId;
  final String facultyName;
  final String role;

  LectureModel({
    required this.name,
    required this.email,
    required this.lectureId,
    required this.department,
    this.courses = const [],
    this.modules = const [],
    this.schoolId = 'qnu',
    this.facultyId = '',
    this.facultyName = '',
    this.role = 'lecturer',
  });

  factory LectureModel.fromMap(Map<String, dynamic> data) {
    final details = data['details'] ?? {};
    return LectureModel(
      name: data['name'] ?? '',
      email: data['email'] ?? '',
      lectureId: data['lectureId'] ?? '',
      department: data['department'] ?? '',
      courses: List<String>.from(details['courses'] ?? []),
      modules: List<String>.from(details['modules'] ?? []),
      schoolId: (data['schoolId'] ?? 'qnu').toString(),
      facultyId: (data['facultyId'] ?? '').toString(),
      facultyName: (data['facultyName'] ?? '').toString(),
      role: (data['role'] ?? 'lecturer').toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'email': email,
      'lectureId': lectureId,
      'department': department,
      'schoolId': schoolId,
      'facultyId': facultyId,
      if (facultyName.isNotEmpty) 'facultyName': facultyName,
      'role': role,
      'details': {'courses': courses, 'modules': modules},
    };
  }
}
