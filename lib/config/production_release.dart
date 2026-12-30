import 'account_v2.dart';
import 'rest_api.dart';
import 'staging.dart';

/// Configuration guard, not an authorization boundary. Server rules remain
/// mandatory. Never route a production build to local demo or staging.
class ProductionRelease {
  static const enabled = bool.fromEnvironment('QR_PRODUCTION_RELEASE');
  static const projectId = String.fromEnvironment('QR_PRODUCTION_PROJECT_ID');

  static void validateCurrent({required String firebaseProject}) => validate(
        project: projectId,
        apiBase: RestApiConfig.configuredBase,
        firebaseProject: firebaseProject,
        strict: AccountV2.strict,
        localDemo: RestApiConfig.localDemo,
        staging: StagingConfig.enabled,
      );

  static void validate({
    required String project,
    required String apiBase,
    required String firebaseProject,
    required bool strict,
    required bool localDemo,
    required bool staging,
  }) {
    final match = RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$').stringMatch(project);
    final reserved = project == 'qr-attendly-695d7' || project.split('-').any(
        const {'demo', 'test', 'stg', 'staging', 'dev'}.contains);
    if (match != project ||
        reserved ||
        firebaseProject != project ||
        apiBase != 'https://asia-southeast1-$project.cloudfunctions.net/qrApi' ||
        !strict ||
        localDemo ||
        staging) {
      throw StateError('Invalid production release configuration.');
    }
  }
}
