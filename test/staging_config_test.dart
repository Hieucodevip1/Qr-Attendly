import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/config/staging.dart';

void main() {
  const project = 'qr-attendly-stg-ci01';
  void validate({
    String id = project,
    String key = 'AIza00000000000000000000000000000000000',
    String app = '1:123456789012:web:abcdef0123456789',
    bool web = true,
    bool android = false,
    bool debug = false,
    bool usb = false,
    bool production = false,
    bool strict = true,
    bool local = false,
    String base = '',
  }) => StagingConfig.validate(
    project: id, key: key, application: app, sender: '123456789012',
    web: web, android: android, debug: debug, androidLocalDemo: usb,
    production: production, strict: strict, localDemo: local, configuredBase: base,
  );
  test('only dedicated staging web uses the exact derived endpoint', () {
    final base = StagingConfig.apiBaseFor(project);
    expect(base, 'https://asia-southeast1-$project.cloudfunctions.net/qrStageApi');
    expect(() => validate(), returnsNormally);
    expect(() => validate(base: base), returnsNormally);
    expect(() => validate(id: 'qr-attendly'), throwsStateError);
    expect(() => validate(id: 'qr-attendly-695d7'), returnsNormally);
    expect(() => validate(id: 'qr-attendly-695d8'), throwsStateError);
    expect(() => validate(id: 'demo-qr-attendly'), throwsStateError);
    expect(() => validate(id: '$project\n'), throwsStateError);
    expect(() => validate(base: 'https://asia-southeast1-qr-attendly.cloudfunctions.net/qrApi'), throwsStateError);
    expect(() => validate(web: false), throwsStateError);
    expect(() => validate(strict: false), throwsStateError);
    expect(() => validate(local: true), throwsStateError);
    expect(() => validate(key: 'wrong'), throwsStateError);
    expect(() => validate(app: '1:999999999999:web:abcdef'), throwsStateError);
  });
  test('physical Android staging permits only the matching debug SDK app', () {
    const app = '1:123456789012:android:abcdef0123456789';
    expect(() => validate(web:false, android:true, debug:true, app:app), returnsNormally);
    expect(() => validate(web:false, android:true, app:app), throwsStateError);
    expect(() => validate(web:false, android:true, debug:true), throwsStateError);
    expect(() => validate(web:false, android:true, debug:true, app:app, usb:true), throwsStateError);
    expect(() => validate(web:false, android:true, debug:true, app:app, production:true), throwsStateError);
    expect(() => validate(web:false, android:true, debug:true, app:app, local:true), throwsStateError);
    expect(() => validate(web:false, android:false, debug:true, app:app), throwsStateError);
    expect(() => validate(web:true, android:true), throwsStateError);
    expect(() => validate(app:app), throwsStateError);
  });
  test('client invitation filter matches staging synthetic account policy', () {
    expect(StagingConfig.isTester('stg-student', 'student@example.test', true, true), isTrue);
    expect(StagingConfig.isTester('real-student', 'student@example.test', true, true), isFalse);
    expect(StagingConfig.isTester('stg-student', 'student@gmail.com', true, true), isFalse);
    expect(StagingConfig.isTester('stg-student', 'student@example.test', false, true), isFalse);
    expect(StagingConfig.isTester('stg-student', 'student@example.test', true, null), isFalse);
  });
}
