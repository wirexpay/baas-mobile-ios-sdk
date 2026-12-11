import UIKit

/// The first screen: every surface of the example in one list, with a line on what each one shows.
///
/// A list, not a tab bar. Eight screens do not fit in a tab bar: an iPhone shows five tabs and hides the
/// rest under More. Each screen is built on its first open and then kept, so what was typed or read on it
/// is still there after a return to this list.
final class HomeViewController: UITableViewController {

    /// The example's screens.
    enum Screen: String, CaseIterable {
        case config, reveal, collect, threeds, wallet, appearance, trade, crypto

        var title: String {
            switch self {
            case .config: return "Config"
            case .reveal: return "Reveal"
            case .collect: return "Collect"
            case .threeds: return "3DS"
            case .wallet: return "Wallet"
            case .appearance: return "Appearance"
            case .trade: return "Trade"
            case .crypto: return "Crypto"
            }
        }

        var detail: String {
            switch self {
            case .config: return "Environment, bearer, owner key, seed link"
            case .reveal: return "Card details in protected rows"
            case .collect: return "A card typed into the SDK's form"
            case .threeds: return "A 3-D Secure step-up"
            case .wallet: return "Top-up through the hosted checkout"
            case .appearance: return "Colors and fonts of Reveal and Collect"
            case .trade: return "Account, catalog, quote, trade, orders"
            case .crypto: return "Balances, sends, deposit addresses"
            }
        }
    }

    private static let sections: [(title: String, screens: [Screen])] = [
        ("Setup", [.config]),
        ("Cards", [.reveal, .collect, .threeds, .wallet, .appearance]),
        ("Trade and Crypto", [.trade, .crypto]),
    ]

    /// Each screen, from its first open.
    private var built: [Screen: UIViewController] = [:]

    init() {
        super.init(style: .insetGrouped)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Wirex SDK"
        // The list uses the Config palette, so the system parts of the table take their dark colors.
        overrideUserInterfaceStyle = .dark
        tableView.backgroundColor = Theme.bg
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "screen")
        Self.usePalette(navigationItem)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { Self.sections.count }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        Self.sections[section].title
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        Self.sections[section].screens.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let screen = Self.sections[indexPath.section].screens[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "screen", for: indexPath)
        var content = UIListContentConfiguration.subtitleCell()
        content.text = screen.title
        content.textProperties.font = .preferredFont(forTextStyle: .headline)
        content.textProperties.color = Theme.text
        content.secondaryText = screen.detail
        content.secondaryTextProperties.color = Theme.textDim
        content.textToSecondaryTextVerticalPadding = 3
        cell.contentConfiguration = content
        cell.backgroundColor = Theme.surface
        cell.accessoryType = .disclosureIndicator
        cell.accessibilityIdentifier = screen.title
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        open(Self.sections[indexPath.section].screens[indexPath.row], animated: true)
    }

    /// Shows the screen above this list. The screen is built on its first open and kept after that.
    func open(_ screen: Screen, animated: Bool) {
        diag.app("screen: \(screen.title)")
        let controller = built[screen] ?? make(screen)
        built[screen] = controller
        navigationController?.pushViewController(controller, animated: animated)
    }

    private func make(_ screen: Screen) -> UIViewController {
        let controller: UIViewController
        switch screen {
        // A per-field editor over `LiveConfig`, the single store that the other screens read.
        case .config: controller = ConfigViewController()
        // Reveal DISPLAYS a card the user owns; Collect CAPTURES one the user types. They share credentials
        // and appearance through `LiveConfig` only: the two SDKs are peers and neither imports the other.
        case .reveal: controller = RevealViewController()
        case .collect: controller = CollectViewController()
        case .threeds: controller = ThreeDSViewController()
        // Wallet top-up (Apple Pay). Part of the same SDK: it resolves its own environment from the name
        // on the Config screen.
        case .wallet: controller = WalletViewController()
        // Styling has its own screen because it applies to every card surface.
        case .appearance: controller = AppearanceViewController()
        // Stocks and coins, signed in the app with the test user's key, or read only with a pasted bearer.
        case .trade: controller = TradeViewController()
        // Sends to any network and deposit addresses, with the same key or bearer.
        case .crypto: controller = CryptoViewController()
        }
        controller.title = screen.title
        controller.navigationItem.largeTitleDisplayMode = .never
        if Self.drawsInPalette(controller) { Self.usePalette(controller.navigationItem) }
        return controller
    }

    /// The list, Config, Trade and Crypto draw in the Config palette. The card screens draw on the system
    /// background, so they keep the system's bar and status bar.
    static func drawsInPalette(_ controller: UIViewController) -> Bool {
        controller is HomeViewController || controller is ConfigViewController
            || controller is TradeViewController || controller is CryptoViewController
    }

    /// The bar over a screen in the Config palette: its background, a white title and a white back button.
    private static func usePalette(_ item: UINavigationItem) {
        let text: [NSAttributedString.Key: Any] = [.foregroundColor: Theme.text]
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = Theme.bg
        appearance.shadowColor = Theme.border
        appearance.titleTextAttributes = text
        appearance.largeTitleTextAttributes = text
        appearance.backButtonAppearance.normal.titleTextAttributes = text
        let chevron = UIImage(systemName: "chevron.backward")?.withTintColor(Theme.text, renderingMode: .alwaysOriginal)
        appearance.setBackIndicatorImage(chevron, transitionMaskImage: chevron)
        item.standardAppearance = appearance
        item.compactAppearance = appearance
        item.scrollEdgeAppearance = appearance
    }
}

/// The status bar follows the screen on top: light over the Config palette, the system's over a card screen.
final class ExampleNavigationController: UINavigationController, UINavigationControllerDelegate {

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        guard let top = topViewController else { return .default }
        return HomeViewController.drawsInPalette(top) ? .lightContent : .default
    }

    func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        setNeedsStatusBarAppearanceUpdate()
    }

    /// Again after the move: an interactive back swipe that the user cancels keeps the screen on top.
    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        setNeedsStatusBarAppearanceUpdate()
    }
}
