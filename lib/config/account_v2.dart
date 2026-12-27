/// Enables the new account onboarding UI for development/closed testing.
/// This flag is NOT a security boundary. Firebase provider settings and
/// backend rules must be configured in a separate development project.
class AccountV2 {
  // Strict UI is paired with firestore.account-v2.rules in an isolated
  // environment. The server/rules, not this flag, enforce access.
  static const strict = bool.fromEnvironment('QR_STRICT_ACCOUNT_V2');
  static const enabled = strict || bool.fromEnvironment('QR_ACCOUNT_V2');
}
