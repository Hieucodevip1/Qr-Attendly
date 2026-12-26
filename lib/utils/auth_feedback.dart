/// Maps provider failures to localized, user-facing messages. Never expose
/// raw exception details, or reveal whether an email is registered.
String authFailureMessageKey(String code, {bool localDemo = false}) {
  final normalized = code.split('/').last;
  switch (normalized) {
    case 'network-request-failed':
    case 'unavailable':
    case 'deadline-exceeded':
    case 'timeout':
      return localDemo ? 'authLocalConnectionFailed' : 'authConnectionFailed';
    case 'internal-error':
      return localDemo ? 'authLocalConnectionFailed' : 'authEmailLoginFailed';
    case 'invalid-credential':
    case 'invalid-login-credentials':
    case 'wrong-password':
    case 'user-not-found':
      return 'authInvalidCredentials';
    case 'invalid-email':
      return 'authInvalidEmail';
    case 'user-disabled':
      return 'authAccountDisabled';
    case 'too-many-requests':
      return 'authTooManyAttempts';
    case 'account-exists-with-different-credential':
      return 'authProviderConflict';
    case 'operation-not-allowed':
    case 'unauthorized-domain':
    case 'popup-blocked':
      return 'authProviderNotReady';
    default:
      return 'authEmailLoginFailed';
  }
}
