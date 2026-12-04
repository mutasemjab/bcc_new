// Firebase configuration for project "bccnew-53344".
// Android values come from android/app/google-services.json.
// iOS is registered with the existing App Store bundle ID: com.ammar.chat.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        throw UnsupportedError('BCC Chat targets Android and iOS.');
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyC45c6i2GVMEpSRN85NeB44Ca5ylJdEwpg',
    appId: '1:165152817211:android:589021d216c32f2b1ddc1e',
    messagingSenderId: '165152817211',
    projectId: 'bccnew-53344',
    storageBucket: 'bccnew-53344.firebasestorage.app',
  );

<<<<<<< HEAD
  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyBHYkfLK0e4muPmQHosi7t2XXe1Dzofigw',
    appId: '1:165152817211:web:b6a431271ddfeebf1ddc1e',
    messagingSenderId: '165152817211',
    projectId: 'bccnew-53344',
    authDomain: 'bccnew-53344.firebaseapp.com',
    storageBucket: 'bccnew-53344.firebasestorage.app',
    measurementId: 'G-P34L8KV96C',
=======
  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyCKdbuFQpHDodlB_6WqsnNqkbbx-sV96DY',
    appId: '1:165152817211:ios:9f08dfb27cdeac871ddc1e',
    messagingSenderId: '165152817211',
    projectId: 'bccnew-53344',
    storageBucket: 'bccnew-53344.firebasestorage.app',
    iosBundleId: 'com.ammar.chat',
>>>>>>> 62c8fea0bd1a1c4dffb2572a15bc7f4032698e62
  );
}
