import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

/// Local password hashing for the offline app.
///
/// PBKDF2-HMAC-SHA256 with a per-user random salt. In production this belongs
/// on the server (or behind a platform keystore); the hash never leaves the
/// local database and is never included in audit/sync payloads.
///
/// Debug builds use a deliberately cheap work factor so the test suite and
/// hot restarts stay fast. Release builds use the full cost, and existing
/// accounts are transparently re-hashed the next time they sign in.
const int _debugIterations = 12000;
const int _releaseIterations = 150000;
const int _saltBytes = 16;

/// Work factor used for newly created or upgraded password hashes.
int get currentPasswordIterations =>
    kReleaseMode ? _releaseIterations : _debugIterations;

String generateSalt() {
  final random = Random.secure();
  final bytes = List<int>.generate(_saltBytes, (_) => random.nextInt(256));
  return base64Encode(bytes);
}

/// Derives a base64-encoded PBKDF2-HMAC-SHA256 hash.
///
/// [iterations] must be at least 1. It is stored alongside the hash so old
/// accounts keep working when the work factor is raised.
String pbkdf2Hash(String password, String salt, int iterations) {
  final prf = Hmac(sha256, utf8.encode(password));
  final saltBytes = utf8.encode(salt);
  final rounds = iterations < 1 ? 1 : iterations;

  var block = prf.convert(<int>[...saltBytes, 0, 0, 0, 1]).bytes;
  final result = List<int>.from(block);

  for (var i = 1; i < rounds; i++) {
    block = prf.convert(block).bytes;
    for (var j = 0; j < result.length; j++) {
      result[j] ^= block[j];
    }
  }
  return base64Encode(result);
}

bool pbkdf2Verify({
  required String password,
  required String salt,
  required String expectedHash,
  required int iterations,
}) {
  final actual = pbkdf2Hash(password, salt, iterations);
  return _constantTimeEquals(actual, expectedHash);
}

String hashPassword(
  String password,
  String salt, {
  int? iterations,
}) => pbkdf2Hash(password, salt, iterations ?? currentPasswordIterations);

bool verifyPassword({
  required String password,
  required String salt,
  required String expectedHash,
  int? iterations,
}) => pbkdf2Verify(
  password: password,
  salt: salt,
  expectedHash: expectedHash,
  iterations: iterations ?? currentPasswordIterations,
);

/// Compares two strings without short-circuiting on the first mismatch.
bool _constantTimeEquals(String a, String b) {
  final aBytes = utf8.encode(a);
  final bBytes = utf8.encode(b);
  var difference = aBytes.length ^ bBytes.length;
  final length = min(aBytes.length, bBytes.length);
  for (var i = 0; i < length; i++) {
    difference |= aBytes[i] ^ bBytes[i];
  }
  return difference == 0;
}
