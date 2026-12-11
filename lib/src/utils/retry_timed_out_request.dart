import 'dart:async';

Future<T> retryTimedOutRequest<T>({
  required Future<T> Function() operation,
  required Duration timeout,
  required String description,
}) async {
  try {
    return await operation().timeout(timeout);
  } on TimeoutException {
    try {
      return await operation().timeout(timeout);
    } on TimeoutException {
      throw TimeoutException(
        '$description timed out after $timeout (retried once)',
        timeout,
      );
    }
  }
}
