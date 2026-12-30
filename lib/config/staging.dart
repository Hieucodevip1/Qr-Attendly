/// Closed web or physical Android debug staging. Never use production Firebase.
class StagingConfig {
  static const enabled = bool.fromEnvironment('QR_STAGING');
  static const projectId = String.fromEnvironment('QR_STAGING_PROJECT_ID');
  static const apiKey = String.fromEnvironment('QR_STAGING_API_KEY');
  static const appId = String.fromEnvironment('QR_STAGING_APP_ID');
  static const senderId = String.fromEnvironment('QR_STAGING_MESSAGING_SENDER_ID');

  static bool _matches(String pattern, String value) =>
      RegExp(pattern).stringMatch(value) == value;

  static bool fixtureEmail(String email) =>
      _matches(r'^[a-z0-9._+-]+@example[.]test$', email);

  static bool isTester(String uid, String email, bool verified, Object? claim) =>
      _matches(r'^stg-[a-z0-9-]{1,100}$', uid) &&
      fixtureEmail(email) && verified && claim == true;

  static String apiBaseFor(String project) {
    if (project != 'qr-attendly-695d7' &&
        !_matches(r'^qr-attendly-stg-[a-z0-9]{4,14}$', project)) {
      throw StateError('Invalid staging project.');
    }
    return 'https://asia-southeast1-$project.cloudfunctions.net/qrStageApi';
  }

  static void validate({
    required String project,
    required String key,
    required String application,
    required String sender,
    required bool web,
    bool android = false,
    bool debug = false,
    bool androidLocalDemo = false,
    bool production = false,
    required bool strict,
    required bool localDemo,
    required String configuredBase,
  }) {
    final base = apiBaseFor(project);
    final platform = web ? 'web' : 'android';
    if (!(web ? !android : android && debug) ||
        !strict ||
        localDemo ||
        androidLocalDemo ||
        production ||
        !_matches(r'^AIza[A-Za-z0-9_-]{30,50}$', key) ||
        !_matches(r'^[0-9]{6,20}$', sender) ||
        !_matches('^1:$sender:$platform:[0-9a-f]+\$', application) ||
        (configuredBase.isNotEmpty && configuredBase != base)) {
      throw StateError('Invalid staging configuration.');
    }
  }

  static void verifyFirebase({
    required String project, required String application,
    required String key, required String sender,
  }) {
    if (project != projectId || application != appId ||
        key != apiKey || sender != senderId) {
      throw StateError('Unexpected staging Firebase app.');
    }
  }
}
