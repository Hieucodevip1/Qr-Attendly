import 'package:flutter_test/flutter_test.dart';
import 'package:qr_attendly/services/ReviewDecisionResult.dart';

Future<void> failedCommit() async => throw StateError('acknowledgement lost');

void main() {
  test('acknowledged commit reports success without extra read', () async {
    final result = await resolveReviewDecision(
      approve: true, commit: () async {},
      readServerStatus: () async => throw StateError('must not read'));
    expect(result, ReviewDecisionResult.approved);
  });
  test('failed acknowledgement with approved server state is success', () async {
    expect(await resolveReviewDecision(
      approve: true, commit: failedCommit, readServerStatus: () async => 'approved'),
      ReviewDecisionResult.approved);
  });
  test('same reconciliation works for rejection', () async {
    expect(await resolveReviewDecision(
      approve: false, commit: failedCommit, readServerStatus: () async => 'rejected'),
      ReviewDecisionResult.rejected);
  });
  test('another final decision is not retried', () async {
    expect(await resolveReviewDecision(
      approve: true, commit: failedCommit, readServerStatus: () async => 'rejected'),
      ReviewDecisionResult.alreadyProcessed);
  });
  test('still pending is not reported as success', () async {
    expect(await resolveReviewDecision(
      approve: true, commit: failedCommit, readServerStatus: () async => 'pending'),
      ReviewDecisionResult.notSaved);
  });
  test('unavailable or missing server status remains unknown', () async {
    expect(await resolveReviewDecision(
      approve: true, commit: failedCommit,
      readServerStatus: () async => throw StateError('offline')), ReviewDecisionResult.unknown);
    expect(await resolveReviewDecision(
      approve: true, commit: failedCommit,
      readServerStatus: () async => null), ReviewDecisionResult.unknown);
  });
}
