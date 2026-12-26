import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:get_storage/get_storage.dart';
import 'package:qr_attendly/models/Notification.dart';
import 'package:qr_attendly/services/NotificationServices.dart';

/// IO boundary for notification state. Tests and offline previews can supply
/// a repository without opening Firebase or requesting platform permissions.
abstract class NotificationRepository {
  Set<String> loadDeletedHashes();
  Future<void> saveDeletedHashes(Set<String> hashes);
  Future<void> requestPermissions();
  Stream<List<NotificationModel>> watch();
}

class FirebaseNotificationRepository implements NotificationRepository {
  final GetStorage _box = GetStorage();

  String? get _storageKey {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return uid == null ? null : 'deletedNotificationHashes:$uid';
  }

  @override
  Set<String> loadDeletedHashes() {
    final key = _storageKey;
    if (key == null) return {};
    final stored = _box.read<List>(key);
    return stored?.whereType<String>().toSet() ?? {};
  }

  @override
  Future<void> saveDeletedHashes(Set<String> hashes) async {
    final key = _storageKey;
    if (key != null) await _box.write(key, hashes.toList());
  }

  @override
  Future<void> requestPermissions() => NotificationService.requestPermissions();

  @override
  Stream<List<NotificationModel>> watch() {
    final stream = StreamController<List<NotificationModel>>();
    StreamSubscription? adminSub;
    StreamSubscription? lecturerSub;
    var active = true;
    var admin = <NotificationModel>[];
    var lecturer = <NotificationModel>[];

    void emit() {
      if (active) stream.add([...admin, ...lecturer]);
    }

    void onError(Object error, StackTrace stack) {
      if (active) stream.addError(error, stack);
    }

    NotificationModel? parse(
      QueryDocumentSnapshot<Map<String, dynamic>> doc,
      String from,
      String bodyField,
    ) {
      final data = doc.data();
      final timestamp = data['timestamp'];
      if (timestamp is! Timestamp) return null;
      return NotificationModel(
        from: from,
        title: (data['title'] ?? '').toString(),
        content: (data[bodyField] ?? '').toString(),
        timestamp: timestamp.toDate(),
      );
    }

    Future<void> start() async {
      try {
        final user = FirebaseAuth.instance.currentUser;
        if (user == null) {
          emit();
          return;
        }
        final firestore = FirebaseFirestore.instance;
        final role = _box.read<String>('role') ?? '';
        adminSub = firestore.collection('sentMessages').snapshots().listen(
          (snapshot) {
            admin = snapshot.docs.where((doc) {
              final audience = doc.data()['audience'] ?? 'all';
              return audience == 'all' ||
                  (role == 'student' && audience == 'students') ||
                  (role == 'lecture' && audience == 'lecturers');
            }).map((doc) => parse(doc, 'Admin', 'body'))
                .whereType<NotificationModel>().toList();
            emit();
          },
          onError: onError,
        );
        if (role != 'student') return;
        final student = await firestore.collection('students').doc(user.uid).get();
        if (!active || FirebaseAuth.instance.currentUser?.uid != user.uid) return;
        final data = student.data();
        if (data == null) return;
        final combinedCourse = "${data['course'] ?? ''} ${data['year'] ?? ''}";
        lecturerSub = firestore.collection('lectureMessages')
            .where('course', isEqualTo: combinedCourse)
            .snapshots().listen((snapshot) {
          lecturer = snapshot.docs.map((doc) => parse(doc, 'Lecturer', 'content'))
              .whereType<NotificationModel>().toList();
          emit();
        }, onError: onError);
      } catch (error, stack) {
        onError(error, stack);
      }
    }

    stream.onListen = () => unawaited(start());
    stream.onCancel = () async {
      active = false;
      await adminSub?.cancel();
      await lecturerSub?.cancel();
    };
    return stream.stream;
  }
}
