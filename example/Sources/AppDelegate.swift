import UIKit

/// Scene-based, and that is not incidental to this example.
///
/// `UIScreen.main` is deprecated in favour of the window's own scene, and this SDK is the reason to
/// care: its capture gate asks which screen the ROW is on, because `isCaptured` is per-screen. A host
/// that builds its window from `UIScreen.main` is one step from reasoning about the wrong screen
/// everywhere else — on an external display, in Stage Manager, on CarPlay — and the gate is the one
/// place that has to be right. An example integrators copy should model the arrangement the SDK
/// assumes.
///
/// The scene manifest lives in `Info.plist`; this delegate only points at the configuration.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
    }
}

/// Builds the window FROM ITS SCENE, which is the whole point of the file above.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        // A `wirexqa://seed?d=<base64url(JSON)>` deep link prefills the Config, so a test device is set
        // up without typing. Applied before any screen is built, so the first read sees it.
        connectionOptions.urlContexts.forEach { LiveConfig.shared.applySeedLink($0.url, source: "launch url") }

        // A list of the eight screens, the same set every platform's example carries (see
        // `HomeViewController`). A tap on a row opens that screen above the list.
        let home = HomeViewController()
        let navigation = ExampleNavigationController(rootViewController: home)

        // FROM THE SCENE, not from `UIScreen.main`. The window then knows which screen it is on, and
        // so does every SDK row inside it.
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = navigation
        window.makeKeyAndVisible()
        self.window = window
        // The diagnostic log's process-wide hooks: launch header, foreground / background, keyboard.
        // After the window exists, so the header can name the screen it is on.
        DiagLog.shared.installHooks()
    }

    /// A deep link that arrives while the app is already running (the Config screen re-reads the store
    /// when it next appears; the reveal / collect surfaces read it live).
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        URLContexts.forEach { LiveConfig.shared.applySeedLink($0.url, source: "url") }
    }
}
