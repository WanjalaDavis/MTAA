import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      throw UnsupportedError('MTAA Firebase web configuration is not enabled.');
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      default:
        throw UnsupportedError('MTAA Firebase is configured for Android only.');
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyBlLCrmOC_YAaO3lw-X6f35X4cVKpMx7cU',
    appId: '1:414862127104:android:0007ba24703a0bf71ce8e5',
    messagingSenderId: '414862127104',
    projectId: 'mtaa-messaging-2026',
    storageBucket: 'mtaa-messaging-2026.firebasestorage.app',
  );
}
