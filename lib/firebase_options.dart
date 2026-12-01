// Firebase configuration for the Donify project (`donify-c35ab`).
//
// Android values come from `android/app/google-services.json`, iOS values from
// `ios/Runner/GoogleService-Info.plist`, and the web values from the
// `Donify Web` app registered with `firebase apps:sdkconfig`. Run
// `flutterfire configure` if you add more platforms or rotate the apps.
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError(
          'Firebase is configured for Android, iOS and web only. Run '
          '`flutterfire configure` to add the current platform.',
        );
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyANnhpi68MRO0hEFFeRv0TQPcTYl6y6Nu0',
    appId: '1:298173940257:android:25eec401c032eedf08d960',
    messagingSenderId: '298173940257',
    projectId: 'donify-c35ab',
    storageBucket: 'donify-c35ab.firebasestorage.app',
    authDomain: 'donify-c35ab.firebaseapp.com',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyCenlai51trKQmCl2B27cSia7AflebLDYo',
    appId: '1:298173940257:ios:a75ba868b98ae3fb08d960',
    messagingSenderId: '298173940257',
    projectId: 'donify-c35ab',
    storageBucket: 'donify-c35ab.firebasestorage.app',
    authDomain: 'donify-c35ab.firebaseapp.com',
    iosBundleId: 'org.donify.app',
  );

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBVodoELJkRL1ZCUhNm3siTKuo7mmi-ndg',
    appId: '1:298173940257:web:17774316c5b4413f08d960',
    messagingSenderId: '298173940257',
    projectId: 'donify-c35ab',
    storageBucket: 'donify-c35ab.firebasestorage.app',
    authDomain: 'donify-c35ab.firebaseapp.com',
    measurementId: 'G-R1ZXW5NC1J',
  );
}
