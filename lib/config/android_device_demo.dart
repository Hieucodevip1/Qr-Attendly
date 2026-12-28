import 'package:flutter/foundation.dart';
import 'package:qr_attendly/config/account_v2.dart';
import 'package:qr_attendly/config/production_release.dart';
import 'package:qr_attendly/config/rest_api.dart';
import 'package:qr_attendly/config/staging.dart';

/// Physical Android QA through USB port forwarding. No production project,
/// arbitrary backend URL, debug authorization, or release use is permitted.
class AndroidDeviceDemo {
  static const requested = bool.fromEnvironment('QR_ANDROID_LOCAL_DEMO');
  static const appId = '1:123456789012:android:abcdef1234567890';
  static const apiKey = 'AIzaSySyntheticOnlyNotARealFirebaseKey';
  static const sender = '123456789012';

  static void validateCurrent() => validate(
    debug: kDebugMode, web: kIsWeb,
    android: defaultTargetPlatform == TargetPlatform.android,
    local: RestApiConfig.localDemo, strict: AccountV2.strict,
    staging: StagingConfig.enabled, production: ProductionRelease.enabled,
    configuredApi: RestApiConfig.configuredBase,
  );

  static void validate({required bool debug, required bool web, required bool android,
    required bool local, required bool strict, required bool staging,
    required bool production, required String configuredApi}) {
    if (!debug || web || !android || !local || !strict || staging ||
        production || configuredApi.isNotEmpty) {
      throw StateError('Invalid Android device demo configuration.');
    }
  }

  static void verifyFirebase({required String project, required String app,
    required String key}) {
    if (project != RestApiConfig.demoProject || app != appId || key != apiKey) {
      throw StateError('Android device demo requires the synthetic Firebase app.');
    }
  }
}
