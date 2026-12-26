import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

class GoogleAccountService {
  static bool get supported => kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  static Future<UserCredential> signIn() {
    if (!supported) throw UnsupportedError('Google sign-in is unavailable on this platform.');
    final provider = GoogleAuthProvider();
    // Request identity only. No access to Google contacts, Drive or other data.
    provider.setCustomParameters({'prompt': 'select_account'});
    final auth = FirebaseAuth.instance;
    return kIsWeb
        ? auth.signInWithPopup(provider)
        : auth.signInWithProvider(provider);
  }

  static bool cancelled(String code) => [
    'popup-closed-by-user', 'cancelled-popup-request',
    'web-context-canceled', 'web-context-cancelled',
  ].contains(code);
}
