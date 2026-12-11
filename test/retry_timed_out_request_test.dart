import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:medsentry/src/utils/retry_timed_out_request.dart';

void main() {
  test(
    'retries a timed-out request once and returns the retry result',
    () async {
      var attempts = 0;

      final result = await retryTimedOutRequest(
        operation: () {
          attempts++;
          if (attempts == 1) return Completer<int>().future;
          return Future<int>.value(7);
        },
        timeout: const Duration(milliseconds: 10),
        description: 'patients page 1',
      );

      expect(result, 7);
      expect(attempts, 2);
    },
  );

  test('includes the request context after both attempts time out', () async {
    var attempts = 0;

    await expectLater(
      retryTimedOutRequest(
        operation: () {
          attempts++;
          return Completer<int>().future;
        },
        timeout: const Duration(milliseconds: 10),
        description: 'patients page 3',
      ),
      throwsA(
        isA<TimeoutException>().having(
          (error) => error.message,
          'message',
          contains('patients page 3'),
        ),
      ),
    );

    expect(attempts, 2);
  });

  test('does not retry non-timeout errors', () async {
    var attempts = 0;

    await expectLater(
      retryTimedOutRequest<int>(
        operation: () {
          attempts++;
          throw StateError('permission denied');
        },
        timeout: const Duration(milliseconds: 10),
        description: 'patients page 1',
      ),
      throwsA(isA<StateError>()),
    );

    expect(attempts, 1);
  });
}
