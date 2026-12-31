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

/// A non-authorizing navigation notice set only after a confirmed change.
class PasswordChangedNotice {
  const PasswordChangedNotice();
}

/// Navigation notice shown after a personal identity is created outside the
/// account-v2 workspace; it carries no credentials or permissions.
class AccountCreatedNotice {
  const AccountCreatedNotice();
}

String passwordActionMessageKey(String code, {bool localDemo = false}) {
  switch (code.split('/').last) {
    case 'RECENT_LOGIN_REQUIRED':
    case 'requires-recent-login':
      return 'authRecentLoginHint';
    case 'INVALID_PASSWORD':
    case 'weak-password':
    case 'password-does-not-meet-requirements':
      return 'authNewPasswordRejected';
    case 'wrong-password':
    case 'invalid-credential':
    case 'invalid-login-credentials':
    case 'user-mismatch':
      return 'authReauthFailed';
    case 'ACCOUNT_CHANGED':
    case 'UNAUTHENTICATED':
      return 'authSessionChanged';
    case 'PASSWORD_CHANGE_UNAVAILABLE':
      return 'authPasswordUnavailable';
    case 'ACCOUNT_RESTRICTED':
    case 'user-disabled':
      return 'authAccountDisabled';
    case 'network-request-failed':
    case 'unavailable':
    case 'deadline-exceeded':
    case 'timeout':
      return localDemo ? 'authLocalConnectionFailed' : 'authConnectionFailed';
    case 'too-many-requests':
      return 'authTooManyAttempts';
    default:
      return 'authPasswordChangeFailed';
  }
}
