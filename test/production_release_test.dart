import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/config/production_release.dart';

void main() {
  const project = 'qr-prod-example01';
  const api = 'https://asia-southeast1-qr-prod-example01.cloudfunctions.net/qrApi';
  void check({
    String id = project,
    String firebase = project,
    String endpoint = api,
    bool strict = true,
    bool demo = false,
    bool staging = false,
  }) =>
      ProductionRelease.validate(
        project: id, firebaseProject: firebase, apiBase: endpoint,
        strict: strict, localDemo: demo, staging: staging,
      );

  test('accepts matching isolated production configuration', () => check());
  test('rejects mismatched project, invalid endpoint and unsafe modes', () {
    expect(() => check(firebase: 'another-project'), throwsStateError);
    expect(() => check(endpoint: 'http://localhost'), throwsStateError);
    expect(() => check(endpoint: '$api/extra'), throwsStateError);
    expect(() => check(strict: false), throwsStateError);
    expect(() => check(demo: true), throwsStateError);
    expect(() => check(staging: true), throwsStateError);
  });
  test('rejects reserved non-production project and invalid IDs', () {
    for (final id in ['demo-qr-attendly', 'qr-attendly-stg-ci01', 'qr-attendly-695d7', 'BAD!']) {
      expect(() => check(id: id, firebase: id,
          endpoint: 'https://asia-southeast1-$id.cloudfunctions.net/qrApi'),
          throwsStateError);
    }
  });
}
