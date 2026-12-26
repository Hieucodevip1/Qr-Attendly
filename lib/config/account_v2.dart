/// Enables the new account onboarding UI for development/closed testing.
/// This flag is NOT a security boundary. Firebase provider settings and
/// backend rules must be configured in a separate development project.
class AccountV2 {
  static const enabled = bool.fromEnvironment('QR_ACCOUNT_V2');
}
