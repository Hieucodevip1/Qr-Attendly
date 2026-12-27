import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';

class NotificationService {
  static final FirebaseMessaging _firebaseMessaging =
      FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  static final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static final FirebaseAuth _auth = FirebaseAuth.instance;

  static Future<void>? _setupFuture,_localSetupFuture;
  static StreamSubscription<RemoteMessage>? _foregroundSub;
  static StreamSubscription<RemoteMessage>? _tapSub;
  static StreamSubscription<String>? _tokenSub;

  /// Initialize message listeners once; selecting a workspace again only
  /// refreshes the token associated with the active legacy profile.
  static Future<void> initialize() async {
    _setupFuture ??= _setup();
    try {
      await _setupFuture;
    } catch (_) {
      _setupFuture = null;
      rethrow;
    }
    await _saveDeviceToken();
  }

  static Future<void> _setup() async {
    await workspaceLocalNotifications();
    await _configureFCMHandlers();
    _handleTokenRefresh();
  }

  static Future<void> requestPermissions() async {
    NotificationSettings settings = await _firebaseMessaging.requestPermission(
      alert: true,
      announcement: true,
      badge: true,
      carPlay: false,
      criticalAlert: false,
      provisional: false,
      sound: true,
    );

    debugPrint(
      '🔔 Notification permission status: ${settings.authorizationStatus}',
    );

    if (settings.authorizationStatus == AuthorizationStatus.denied) {
      debugPrint('🚫 User declined notification permissions');
    } else if (settings.authorizationStatus == AuthorizationStatus.authorized) {
      debugPrint('✅ User granted full notification permissions');
    } else if (settings.authorizationStatus ==
        AuthorizationStatus.provisional) {
      debugPrint('🟡 User granted provisional permissions');
    }
  }

  /// Share native plugin initialization across legacy and Account V2 so
  /// creating new notification channels never replaces the legacy tap handler.
  static Future<FlutterLocalNotificationsPlugin> workspaceLocalNotifications()async{
    _localSetupFuture??=_configureLocalNotifications();
    try{await _localSetupFuture;}catch(_){_localSetupFuture=null;rethrow;}
    return _localNotifications;
  }

  static Future<void> _configureLocalNotifications() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const iosInit = DarwinInitializationSettings();

    const initSettings = InitializationSettings(
      android: androidInit,
      iOS: iosInit,
    );

    await _localNotifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (response) {
        final screen = response.payload;
        if (_hasActiveProfile && screen == 'announcement') {
          Get.toNamed('/Notification');
        }
      },
    );
  }

  static Future<void> _configureFCMHandlers() async {
    // Foreground
    _foregroundSub ??= FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      if(message.data['type']=='qr_inbox')return; // Account V2 handles these independently.
      _showLocalNotification(message);
      debugPrint('📥 Foreground notification: ${message.notification?.title}');
    });

    // Background tap
    _tapSub ??= FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
      debugPrint('🟡 Opened from background tap');
      _handleNotificationTap(message.data);
    });

    // Terminated tap
    RemoteMessage? initialMessage =
        await _firebaseMessaging.getInitialMessage();
    if (initialMessage != null) {
      debugPrint('🔵 Opened from terminated tap');
      _handleNotificationTap(initialMessage.data);
    }
  }

  static bool get _hasActiveProfile {
    final role = GetStorage().read<String>('role');
    return _auth.currentUser != null && (role == 'student' || role == 'lecture');
  }

  // helper function to handle navigation
  static void _handleNotificationTap(Map<String, dynamic> data) {
    if (!_hasActiveProfile) return;
    final screen = data['screen'];

    if (screen == 'announcement') {
      Get.toNamed('/Notification');
    } else {
      debugPrint('🔕 Unknown screen in payload: $screen');
    }
  }

  static void _showLocalNotification(RemoteMessage message) {
    if (!_hasActiveProfile) return;
    final androidDetails = AndroidNotificationDetails(
      'qrattend_notifications', //channel ID
      'QR Attendly Notifications', //channel Name
      channelDescription: 'Used for receiving push notifications',
      importance: Importance.high,
      priority: Priority.high,
    );

    final notificationDetails = NotificationDetails(android: androidDetails);

    _localNotifications.show(
      message.hashCode,
      message.notification?.title ?? 'noTitle'.tr,
      message.notification?.body ?? 'noBody'.tr,
      notificationDetails,
      payload: message.data['screen'], // <-- for specific screen navigation
    );
  }

  /// Save the device FCM token to Firestore under student's or lecture's document
  static Future<void> _saveDeviceToken() async {
    final storage = GetStorage();
    final user = _auth.currentUser;
    if (user == null) return;

    final role = storage.read<String>('role');
    if (role != 'student' && role != 'lecture') {
      debugPrint('Role not found in GetStorage, cannot save token.');
      return;
    }

    final token = await _firebaseMessaging.getToken();
    if (_auth.currentUser?.uid != user.uid || storage.read<String>('role') != role) return;
    if (token == null) {
      debugPrint('FCM token is null, cannot save.');
      return;
    }

    final collection = role == 'student' ? 'students' : 'lectures';

    try {
      await _firestore.collection(collection).doc(user.uid).update({
        'fcmToken': token,
      });
      debugPrint('✅ Token saved in $collection/${user.uid}');
    } catch (e) {
      debugPrint('Error saving token: $e');
    }
  }

  /// Listen for token refresh events and update Firestore
  static void _handleTokenRefresh() {
    _tokenSub ??= FirebaseMessaging.instance.onTokenRefresh.listen((newToken) async {
      final storage = GetStorage();
      final user = _auth.currentUser;
      if (user == null) return;

      final role = storage.read<String>('role');
      if (role != 'student' && role != 'lecture') {
        debugPrint('Role not found in GetStorage, cannot update token.');
        return;
      }

      final collection = role == 'student' ? 'students' : 'lectures';

      try {
        await _firestore.collection(collection).doc(user.uid).update({
          'fcmToken': newToken,
        });
        debugPrint('♻️ Token refreshed and updated in Firestore');
      } catch (e) {
        debugPrint('Error updating refreshed token: $e');
      }
    });
  }

  /// Call this on user sign out to remove token from Firestore
  static Future<void> clearTokenOnSignOut() async {
    final storage = GetStorage();
    final user = _auth.currentUser;
    if (user == null) return;

    final role = storage.read<String>('role');
    if (role != 'student' && role != 'lecture') {
      debugPrint('Role not found in GetStorage, cannot clear token.');
      return;
    }

    final collection = role == 'student' ? 'students' : 'lectures';

    try {
      await _firestore.collection(collection).doc(user.uid).update({
        'fcmToken': FieldValue.delete(),
      });
      debugPrint('🚪 Token removed on sign out');
    } catch (e) {
      debugPrint('Error deleting token on sign out: $e');
    }
  }
}
