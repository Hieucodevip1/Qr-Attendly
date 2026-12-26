import 'package:get/get.dart';
import 'package:qr_attendly/config/account_v2.dart';

class RoleController extends GetxController {
  var authAction = RxnString(); // Nullable observable (no default)

  @override
  void onInit() {
    super.onInit();

    if (AccountV2.enabled) {
      authAction.value = 'Sign In';
      return;
    }
    final args = Get.arguments as Map<String, dynamic>?;
    print("Arguments received: $args"); // <-- Add this for debugging

    if (args != null && args['mode'] != null) {
      authAction.value = args['mode'];
      print("Mode set to: ${authAction.value}");
    } else {
      print("No mode passed, defaulting...");
      authAction.value = "Sign Up"; // Optional fallback
    }
  }

  void setAction(String action) {
    if (AccountV2.enabled && action == 'Sign Up') {
      Get.toNamed('/AccountSignUp');
      return;
    }
    authAction.value = action;
  }

  void navigateToRole(String role) {
    final mode = AccountV2.enabled ? 'Sign In' : (authAction.value ?? 'Sign Up'); // Fallback if somehow null
    if (mode == "Sign Up") {
      // Get.toNamed("/signup_$role");
      Get.toNamed("/Signup_$role");
    } else {
      Get.toNamed("/Signin_$role");
    }
  }
}
