import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/config/android_device_demo.dart';

void main() {
  void validate({bool debug = true, bool web = false, bool android = true,
    bool local = true, bool strict = true, bool staging = false,
    bool production = false, String api = ''}) => AndroidDeviceDemo.validate(
      debug: debug, web: web, android: android, local: local, strict: strict,
      staging: staging, production: production, configuredApi: api);

  test('USB demo requires explicit secure debug-only combination', () {
    validate();
    expect(() => validate(debug: false), throwsStateError);
    expect(() => validate(web: true), throwsStateError);
    expect(() => validate(android: false), throwsStateError);
    expect(() => validate(local: false), throwsStateError);
    expect(() => validate(strict: false), throwsStateError);
    expect(() => validate(staging: true), throwsStateError);
    expect(() => validate(production: true), throwsStateError);
    expect(() => validate(api: 'https://example.test'), throwsStateError);
  });
  test('native Firebase identity must match every synthetic identifier', () {
    AndroidDeviceDemo.verifyFirebase(project: 'demo-qr-attendly',
      app: AndroidDeviceDemo.appId,key: AndroidDeviceDemo.apiKey);
    expect(() => AndroidDeviceDemo.verifyFirebase(project:'real-project',
      app: AndroidDeviceDemo.appId,key: AndroidDeviceDemo.apiKey),throwsStateError);
    expect(() => AndroidDeviceDemo.verifyFirebase(project:'demo-qr-attendly',
      app:'wrong',key: AndroidDeviceDemo.apiKey),throwsStateError);
  });
}
