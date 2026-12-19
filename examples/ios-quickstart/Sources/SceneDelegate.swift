import UIKit

/// Scene delegate (iOS 26+ mandates a scene lifecycle). Installs the demo.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = DemoViewController()
        window?.makeKeyAndVisible()
    }
}