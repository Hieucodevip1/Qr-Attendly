class StudentModel {
  final String registrationNumber;
  final String course;
  final String year;
  final String name;
  final String email;
  final String maLop;
  final String schoolId;
  final String facultyId;
  final String role;

  StudentModel({
    required this.registrationNumber,
    required this.course,
    required this.year,
    required this.name,
    required this.email,
    this.maLop = '',
    this.schoolId = 'qnu',
    this.facultyId = '',
    this.role = 'student',
  });

  Map<String, dynamic> toMap() {
    return {
      "registrationNumber": registrationNumber,
      "course": course,
      "year": year,
      "name": name,
      "email": email,
      "maLop": maLop,
      "schoolId": schoolId,
      "facultyId": facultyId,
      "role": role,
    };
  }

  factory StudentModel.fromMap(Map<String, dynamic> data) {
    return StudentModel(
      registrationNumber: data['registrationNumber'],
      course: data['course'],
      year: data['year'],
      name: data['name'],
      email: data['email'],
      maLop: (data['maLop'] ?? '').toString(),
      schoolId: (data['schoolId'] ?? 'qnu').toString(),
      facultyId: (data['facultyId'] ?? '').toString(),
      role: (data['role'] ?? 'student').toString(),
    );
  }
}
