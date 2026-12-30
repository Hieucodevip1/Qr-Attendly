import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:qr_attendly/config/school_countries.dart';
import 'package:qr_attendly/models/ScheduleSession.dart';
import 'package:qr_attendly/models/UserScope.dart';

/// School / faculty / class catalogue used to isolate data between schools.
/// Collections: `schools/{id}`, `faculties/{id}`, `classes/{maLop}`,
/// `admins/{uid}` (role overrides managed from the Firebase console).
class SchoolInfo {
  final String id;
  final String code;
  final String name;

  final String countryCode;
  final String authProviderId, authMode;

  const SchoolInfo({required this.id, required this.code, required this.name,
    this.countryCode = '', this.authProviderId='',this.authMode=''});
}

class FacultyInfo {
  final String id;
  final String code;
  final String name;
  final String schoolId;
  final List<String> aliases;

  const FacultyInfo({
    required this.id,
    required this.code,
    required this.name,
    required this.schoolId,
    this.aliases = const [],
  });
}

class ClassInfo {
  final String maLop;
  final String name;
  final String facultyId;
  final String schoolId;

  const ClassInfo({
    required this.maLop,
    this.name = '',
    this.facultyId = '',
    this.schoolId = UserScope.defaultSchoolId,
  });
}

class OrgService {
  static const String schoolsCol = 'schools';
  static const String facultiesCol = 'faculties';
  static const String classesCol = 'classes';
  static const String adminsCol = 'admins';
  static const String defaultSchoolId = UserScope.defaultSchoolId;

  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  static String normalizeName(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();

  static List<SchoolInfo> _schoolCatalogue(
      QuerySnapshot<Map<String, dynamic>> snap) {
    final list = snap.docs.where((doc) => doc.data()['status'] != 'provisioning').map((doc) {
      final data = doc.data();
      return SchoolInfo(
        id: doc.id,
        code: (data['code'] ?? doc.id).toString(),
        name: (data['name'] ?? doc.id).toString(),
        authProviderId: (data['authProviderId'] ?? '').toString(),
        authMode: (data['authMode'] ?? '').toString(),
        countryCode: SchoolCountries.normalize(data['countryCode'] ??
            (doc.id == defaultSchoolId ? 'VN' : '')),
      );
    }).toList();
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  static Stream<List<SchoolInfo>> watchSchools() =>
      _firestore.collection(schoolsCol).snapshots().map(_schoolCatalogue);

  /// One-shot catalogues used for sign-in and account linking must not take
  /// the first possibly empty cached snapshot. A fresh server read either
  /// returns an authoritative list or raises a retryable connection error.
  static Future<List<SchoolInfo>> fetchSchools() async {
    final snap = await _firestore.collection(schoolsCol)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 12));
    return _schoolCatalogue(snap);
  }

  /// Only a trusted platform administrator can add a school. The transaction
  /// prevents overwriting an existing tenant and the server rules recheck access.
  static Future<void> createSchool({
    required String code,
    required String name,
    required String countryCode,
  }) async {
    final country = SchoolCountries.normalize(countryCode);
    if (country.isEmpty) throw ArgumentError('Invalid country code.');
    final id = code.trim().toLowerCase();
    final label = name.trim();
    if (!RegExp(r'^[a-z0-9][a-z0-9-]{1,39}$').hasMatch(id) || label.isEmpty) {
      throw ArgumentError('Invalid school code or name.');
    }
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Sign in first.');
    final override = await _firestore.collection(adminsCol).doc(uid).get(
        const GetOptions(source: Source.server));
    if (override.data()?['role'] != UserScope.rolePlatformAdmin) {
      throw StateError('Platform administrator required.');
    }
    final ref = _firestore.collection(schoolsCol).doc(id);
    await _firestore.runTransaction((tx) async {
      if ((await tx.get(ref)).exists) throw StateError('School code already exists.');
      tx.set(ref, {
        'code': id.toUpperCase(),
        'name': label,
        'countryCode': country,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static Stream<List<FacultyInfo>> watchFaculties({
    String schoolId = defaultSchoolId,
  }) {
    return _firestore.collection(facultiesCol).snapshots().map((snap) {
      final list = snap.docs
          .map(_facultyFromDoc)
          .where((f) => f.schoolId == schoolId)
          .toList();
      list.sort((a, b) => a.name.compareTo(b.name));
      return list;
    });
  }

  static FacultyInfo _facultyFromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const {};
    final aliases = <String>[];
    final rawAliases = data['aliases'];
    if (rawAliases is List) {
      for (final item in rawAliases) {
        final text = item.toString().trim();
        if (text.isNotEmpty) aliases.add(text);
      }
    }
    return FacultyInfo(
      id: doc.id,
      code: (data['code'] ?? doc.id).toString(),
      name: (data['name'] ?? doc.id).toString(),
      schoolId: _schoolOf(data),
      aliases: aliases,
    );
  }

  static String schoolIdOf(Map<String, dynamic> data) {
    return UserScope.schoolIdOf(data);
  }

  static String _schoolOf(Map<String, dynamic> data) => schoolIdOf(data);

  static final Map<String, String> _schoolNameCache = {};
  static final Map<String, String> _facultyNameCache = {};

  /// Resolves the display name of a school, falling back to its id.
  static Future<String> schoolNameOf(String schoolId) async {
    final id = schoolId.trim().isEmpty ? defaultSchoolId : schoolId.trim();
    final cached = _schoolNameCache[id];
    if (cached != null) return cached;
    try {
      final snap = await _firestore.collection(schoolsCol).doc(id).get();
      final name = (snap.data()?['name'] ?? '').toString().trim();
      if (name.isNotEmpty) {
        _schoolNameCache[id] = name;
        return name;
      }
    } catch (_) {}
    return id;
  }

  /// Resolves the display name of a faculty by its document id.
  static Future<String> facultyNameOfId(String facultyId) async {
    final id = facultyId.trim();
    if (id.isEmpty) return '';
    final cached = _facultyNameCache[id];
    if (cached != null) return cached;
    try {
      final snap = await _firestore.collection(facultiesCol).doc(id).get();
      final name = (snap.data()?['name'] ?? '').toString().trim();
      if (name.isNotEmpty) {
        _facultyNameCache[id] = name;
        return name;
      }
    } catch (_) {}
    return '';
  }

  /// Builds a [UserScope] from an account document (lectures or students).
  static Future<UserScope> scopeFromAccountDoc(
    Map<String, dynamic> data, {
    String fallbackRole = UserScope.roleStudent,
  }) async {
    final facultyId = (data['facultyId'] ?? '').toString().trim();
    var facultyName = (data['facultyName'] ?? data['department'] ?? '')
        .toString()
        .trim();
    if (facultyName.isEmpty && facultyId.isNotEmpty) {
      facultyName = await facultyNameOfId(facultyId);
    }
    if (facultyName.isEmpty && fallbackRole == UserScope.roleStudent) {
      final maLop = (data['maLop'] ?? '').toString().trim();
      if (maLop.isNotEmpty) {
        final cls = await _firestore.collection(classesCol).doc(maLop).get();
        final resolvedFacultyId =
            (cls.data()?['facultyId'] ?? '').toString().trim();
        if (resolvedFacultyId.isNotEmpty) {
          facultyName = await facultyNameOfId(resolvedFacultyId);
        }
      }
    }
    return UserScope(
      schoolId: schoolIdOf(data),
      facultyId: facultyId,
      role: fallbackRole == UserScope.roleStudent
          ? UserScope.roleStudent
          : UserScope.normalizeRole(data['role'], fallback: fallbackRole),
      facultyName: facultyName,
    );
  }

  static Future<List<FacultyInfo>> fetchFaculties({
    String schoolId = defaultSchoolId,
  }) async {
    final snap = await _firestore.collection(facultiesCol).get();
    final list = snap.docs
        .map(_facultyFromDoc)
        .where((f) => f.schoolId == schoolId)
        .toList();
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  static ClassInfo _classFromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const {};
    return ClassInfo(
      maLop: (data['maLop'] ?? doc.id).toString().trim(),
      name: (data['name'] ?? '').toString().trim(),
      facultyId: (data['facultyId'] ?? '').toString().trim(),
      schoolId: _schoolOf(data),
    );
  }

  static Stream<List<ClassInfo>> watchClasses({
    String schoolId = defaultSchoolId,
  }) {
    return _firestore.collection(classesCol).snapshots().map((snap) {
      final list = snap.docs
          .map(_classFromDoc)
          .where((c) => c.schoolId == schoolId)
          .toList();
      list.sort((a, b) => a.maLop.compareTo(b.maLop));
      return list;
    });
  }

  static Future<List<ClassInfo>> fetchClasses({
    String schoolId = defaultSchoolId,
  }) async {
    final snap = await _firestore.collection(classesCol).get();
    final list = snap.docs
        .map(_classFromDoc)
        .where((c) => c.schoolId == schoolId)
        .toList();
    list.sort((a, b) => a.maLop.compareTo(b.maLop));
    return list;
  }

  /// Map of class code → faculty id from the class catalogue.
  static Future<Map<String, String>> classFacultyMap({
    String schoolId = defaultSchoolId,
  }) async {
    final classes = await fetchClasses(schoolId: schoolId);
    return {
      for (final c in classes)
        if (c.facultyId.isNotEmpty) c.maLop: c.facultyId,
    };
  }

  /// Finds the faculty matching a department/faculty name, code or alias.
  static String? facultyIdForDepartment(
    String department,
    List<FacultyInfo> faculties,
  ) {
    final target = normalizeName(department);
    if (target.isEmpty) return null;
    for (final f in faculties) {
      final candidates = [f.name, f.code, ...f.aliases];
      for (final c in candidates) {
        if (normalizeName(c) == target) return f.id;
      }
    }
    return null;
  }

  static String facultyNameOf(String facultyId, List<FacultyInfo> faculties) {
    for (final f in faculties) {
      if (f.id == facultyId) return f.name;
    }
    return '';
  }

  /// Saves (or updates) a class catalogue entry with its faculty.
  static Future<void> saveClass({
    required String maLop,
    required String schoolId,
    required String facultyId,
    String name = '',
  }) async {
    final code = maLop.trim();
    if (code.isEmpty) return;
    await _firestore.collection(classesCol).doc(code).set({
      'maLop': code,
      if (name.trim().isNotEmpty) 'name': name.trim(),
      'schoolId': schoolId,
      'facultyId': facultyId,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Makes sure every class code of [sessions] exists in the class catalogue
  /// (with the session's faculty when known). Existing entries are kept unless
  /// they have no faculty yet and the session provides one.
  static Future<void> ensureClassesFromSessions(
    Iterable<ScheduleSession> sessions, {
    String schoolId = defaultSchoolId,
    Map<String, String>? existingFaculty,
  }) async {
    final byClass = <String, String>{};
    for (final s in sessions) {
      final code = s.maLop.trim();
      if (code.isEmpty) continue;
      final current = byClass[code];
      if (current == null || (current.isEmpty && s.facultyId.isNotEmpty)) {
        byClass[code] = s.facultyId.trim();
      }
    }
    if (byClass.isEmpty) return;

    final existing = existingFaculty ?? await classFacultyMap(schoolId: schoolId);
    final batch = _firestore.batch();
    var writes = 0;
    byClass.forEach((maLop, facultyId) {
      final hasDoc = existing.containsKey(maLop);
      if (hasDoc && (existing[maLop]!.isNotEmpty || facultyId.isEmpty)) return;
      batch.set(_firestore.collection(classesCol).doc(maLop), {
        'maLop': maLop,
        'schoolId': schoolId,
        if (facultyId.isNotEmpty) 'facultyId': facultyId,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      writes++;
    });
    if (writes > 0) await batch.commit();
  }

  /// Resolves the school/faculty/role of an account. `admins/{uid}` overrides
  /// the role stored on the lecturer profile; students are always students.
  static Future<UserScope> resolveScope(String uid) async {
    try {
      final adminSnap = await _firestore.collection(adminsCol).doc(uid).get();
      if (adminSnap.exists) {
        final data = adminSnap.data() ?? const {};
        final role = UserScope.normalizeRole(data['role']);
        // An incomplete override must never grant admin privileges.
        if ([UserScope.roleAdmin, UserScope.roleStaff,
          UserScope.rolePlatformAdmin].contains(role)) {
          return UserScope(
            schoolId: _schoolOf(data),
            facultyId: (data['facultyId'] ?? '').toString().trim(),
            role: role,
            facultyName: (data['facultyName'] ?? data['department'] ?? '')
                .toString().trim(),
          );
        }
      }

      final lecSnap = await _firestore.collection('lectures').doc(uid).get();
      if (lecSnap.exists) {
        final data = lecSnap.data() ?? const {};
        final role = UserScope.normalizeRole(
          data['role'],
          fallback: UserScope.roleLecturer,
        );
        return UserScope(
          schoolId: _schoolOf(data),
          facultyId: (data['facultyId'] ?? '').toString().trim(),
          role: [UserScope.roleAdmin, UserScope.roleStaff].contains(role)
              ? role : UserScope.roleLecturer,
          facultyName: (data['facultyName'] ?? data['department'] ?? '')
              .toString()
              .trim(),
        );
      }

      final stuSnap = await _firestore.collection('students').doc(uid).get();
      if (stuSnap.exists) {
        final data = stuSnap.data() ?? const {};
        var facultyId = (data['facultyId'] ?? '').toString().trim();
        if (facultyId.isEmpty) {
          final maLop = (data['maLop'] ?? '').toString().trim();
          if (maLop.isNotEmpty) {
            final cls = await _firestore
                .collection(classesCol)
                .doc(maLop)
                .get();
            facultyId = (cls.data()?['facultyId'] ?? '').toString().trim();
          }
        }
        return UserScope(
          schoolId: _schoolOf(data),
          facultyId: facultyId,
          role: UserScope.roleStudent,
        );
      }
    } catch (_) {
      // Fall through to the default scope when reads are not allowed yet.
    }
    return const UserScope();
  }
}
