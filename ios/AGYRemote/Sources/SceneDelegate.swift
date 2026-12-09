import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private weak var mainViewController: MainViewController?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        let root = MainViewController()
        mainViewController = root
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window

        if let url = connectionOptions.urlContexts.first?.url {
            root.handleIncomingURL(url)
        }
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let url = URLContexts.first?.url else { return }
        mainViewController?.handleIncomingURL(url)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        mainViewController?.onAppDidBecomeActive()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        mainViewController?.onAppWillResignActive()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        mainViewController?.onAppDidEnterBackground()
    }
}
