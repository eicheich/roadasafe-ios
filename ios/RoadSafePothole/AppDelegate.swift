import UIKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let win = UIWindow(frame: UIScreen.main.bounds)
        win.overrideUserInterfaceStyle = .light
        win.tintColor = .systemBlue
        win.rootViewController = AuthStore.loadToken() != nil ? MainTabBarController() : AuthViewController()
        win.makeKeyAndVisible()
        window = win
        return true
    }
}
