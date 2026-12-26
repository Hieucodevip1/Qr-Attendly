class QRCode {
  final String lectureId;
  final String course;
  final String module;
  final String dateCreated;
  final DateTime expirationTime;
  final String secrecyCode;
  final double latitude; // new
  final double longitude; // new

  /// Session-linked attendance fields. Null for legacy module-based QR codes.
  final String? sessionId;
  final String? sessionDate; // yyyy-MM-dd
  final String? maLop;
  final String? maLHP;
  final String? schoolId;

  QRCode({
    required this.lectureId,
    required this.course,
    required this.module,
    required this.dateCreated,
    required this.expirationTime,
    required this.secrecyCode,
    required this.latitude,
    required this.longitude,
    this.sessionId,
    this.sessionDate,
    this.maLop,
    this.maLHP,
    this.schoolId,
  });

  /// Whether this QR code is bound to a timetable session (as opposed to the
  /// legacy module-based attendance flow).
  bool get isSessionAttendance => (sessionId ?? '').isNotEmpty;

  Map<String, dynamic> toMap() => {
    'lectureId': lectureId,
    'course': course,
    'module': module,
    'dateCreated': dateCreated,
    'expirationTime': expirationTime.toIso8601String(),
    'secrecyCode': secrecyCode,
    'latitude': latitude,
    'longitude': longitude,
    if ((sessionId ?? '').isNotEmpty) 'sessionId': sessionId,
    if ((sessionDate ?? '').isNotEmpty) 'sessionDate': sessionDate,
    if ((maLop ?? '').isNotEmpty) 'maLop': maLop,
    if ((maLHP ?? '').isNotEmpty) 'maLHP': maLHP,
    if ((schoolId ?? '').isNotEmpty) 'schoolId': schoolId,
  };

  factory QRCode.fromMap(Map<String, dynamic> map) {
    double toDouble(dynamic value) {
      if (value is num) return value.toDouble();
      if (value is String) return double.tryParse(value) ?? 0.0;
      return 0.0;
    }

    String? optional(dynamic value) {
      final raw = (value ?? '').toString().trim();
      return raw.isEmpty ? null : raw;
    }

    final rawExpiry = (map['expirationTime'] ?? '').toString();
    return QRCode(
      lectureId: (map['lectureId'] ?? '').toString(),
      course: (map['course'] ?? '').toString(),
      module: (map['module'] ?? '').toString(),
      dateCreated: (map['dateCreated'] ?? '').toString(),
      expirationTime: DateTime.tryParse(rawExpiry) ?? DateTime.now(),
      secrecyCode: (map['secrecyCode'] ?? '').toString(),
      latitude: toDouble(map['latitude']),
      longitude: toDouble(map['longitude']),
      sessionId: optional(map['sessionId']),
      sessionDate: optional(map['sessionDate']),
      maLop: optional(map['maLop']),
      maLHP: optional(map['maLHP']),
      schoolId: optional(map['schoolId']),
    );
  }
}
