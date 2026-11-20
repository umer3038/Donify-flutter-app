import 'dart:isolate';

import 'hashing.dart';

/// Runs the CPU-intensive PBKDF2 work off the UI isolate on native platforms.
Future<String> hashPasswordInBackground(
  String password,
  String salt,
  int iterations,
) => Isolate.run(() => pbkdf2Hash(password, salt, iterations));

Future<bool> verifyPasswordInBackground({
  required String password,
  required String salt,
  required String expectedHash,
  required int iterations,
}) => Isolate.run(
  () => pbkdf2Verify(
    password: password,
    salt: salt,
    expectedHash: expectedHash,
    iterations: iterations,
  ),
);
