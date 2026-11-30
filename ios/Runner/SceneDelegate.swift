import Flutter
import FirebaseAuth
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    // Firebase Auth delivers phone-auth reCAPTCHA results through a URL.
    // Forward them explicitly when using Flutter's UIScene lifecycle.
    let unhandled = URLContexts.filter { !Auth.auth().canHandle($0.url) }
    if !unhandled.isEmpty {
      super.scene(scene, openURLContexts: Set(unhandled))
    }
  }
}
