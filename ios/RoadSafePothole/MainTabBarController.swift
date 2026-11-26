import UIKit

final class MainTabBarController: UITabBarController {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .light

        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundColor = UIColor.white.withAlphaComponent(0.94)
        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
        tabBar.tintColor = .systemBlue
        tabBar.unselectedItemTintColor = .systemGray

        let cameraVC = ViewController()
        cameraVC.tabBarItem = UITabBarItem(
            title: "Kamera",
            image: UIImage(systemName: "camera.viewfinder"),
            selectedImage: UIImage(systemName: "camera.viewfinder")
        )

        let historyNav = UINavigationController(rootViewController: HistoryViewController())
        historyNav.navigationBar.prefersLargeTitles = true
        historyNav.navigationBar.tintColor = .systemBlue
        historyNav.tabBarItem = UITabBarItem(
            title: "Riwayat",
            image: UIImage(systemName: "clock.arrow.circlepath"),
            selectedImage: UIImage(systemName: "clock.arrow.circlepath")
        )

        let accountNav = UINavigationController(rootViewController: AccountViewController())
        accountNav.navigationBar.prefersLargeTitles = true
        accountNav.navigationBar.tintColor = .systemBlue
        accountNav.tabBarItem = UITabBarItem(
            title: "Akun",
            image: UIImage(systemName: "person.crop.circle"),
            selectedImage: UIImage(systemName: "person.crop.circle.fill")
        )

        viewControllers = [cameraVC, historyNav, accountNav]
    }
}
