import 'hashing.dart';

/// Web has no worker-isolate API in the same shape as `dart:isolate`, so the
/// derivation runs inline. The release work factor is kept moderate for the
/// browser build.
Future<String> hashPasswordInBackground(
  String password,
  String salt,
  int iterations,
) async => pbkdf2Hash(password, salt, iterations);

Future<bool> verifyPasswordInBackground({
  required String password,
  required String salt,
  required String expectedHash,
  required int iterations,
}) async => pbkdf2Verify(
  password: password,
  salt: salt,
  expectedHash: expectedHash,
  iterations: iterations,
);
