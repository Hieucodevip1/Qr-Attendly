/// Only a server-issued, isolated demo policy can reduce the initial
/// student/lecturer password minimum. Unknown policy fails to the old 12.
const int ordinaryPasswordMinimum = 12;
int demoInitialPasswordMinimum(Object? serverValue, {required bool localDemo}) =>
    localDemo && serverValue == 8 ? 8 : ordinaryPasswordMinimum;

String? passwordValidationKey(String password, {required int minimum,
    bool demoInitial = false}) {
  if (password.length < minimum || password.length > 128 ||
      RegExp(r'[\x00-\x1f\x7f]').hasMatch(password)) {
    return 'authPasswordPolicyLength';
  }
  if (demoInitial && (!RegExp(r'[A-Za-z]').hasMatch(password) ||
      !RegExp(r'[0-9]').hasMatch(password))) return 'authPasswordPolicyComposition';
  return null;
}

/// Separate optional local UI preference. This does not affect token age,
/// credential state, eligibility for deferral or the backend/rules gate.
String passwordReminderKey(String uid) => 'auth.initial-password-reminder.v1.$uid';
