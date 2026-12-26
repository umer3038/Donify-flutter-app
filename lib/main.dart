import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/providers.dart';
import 'data/db/app_database.dart';
import 'data/repositories/matching_repository.dart';
import 'data/sync/firebase_bootstrap.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final firebase = await FirebaseBootstrap.initialize();
    final database = await AppDatabase.open();
    // Warm the cached matching weights so a first-frame preview scores with
    // the saved configuration, not the defaults.
    unawaited(loadMatchWeights(database));
    runApp(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(database),
          remoteApiProvider.overrideWithValue(firebase.remote),
        ],
        child: const DonifyApp(),
      ),
    );
  } catch (error) {
    runApp(_StartupFailure(error: error));
  }
}

class _StartupFailure extends StatelessWidget {
  const _StartupFailure({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.storage_outlined, size: 44),
                const SizedBox(height: 12),
                const Text(
                  'Local database unavailable',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  '$error',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
