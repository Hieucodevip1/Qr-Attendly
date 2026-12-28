import 'staging.dart';

/// Disabled by default. A local demo uses only loopback emulators and a
/// dedicated demo project. Never bundle a school credential or service key.
class RestApiConfig {
  static const localDemo = bool.fromEnvironment('QR_LOCAL_API_DEMO');
  static const _configuredBase = String.fromEnvironment('QR_API_BASE_URL');
  static const demoProject = 'demo-qr-attendly';
  static const demoBase = 'http://127.0.0.1:5001/demo-qr-attendly/asia-southeast1/qrApi';
  static String get configuredBase => _configuredBase.trim();
  static String get baseUrl => StagingConfig.enabled
      ? StagingConfig.apiBaseFor(StagingConfig.projectId)
      : localDemo ? demoBase : configuredBase;
  static bool get configured => baseUrl.isNotEmpty;
}
