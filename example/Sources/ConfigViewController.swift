import UIKit

/// The Config (debug) screen: a per-field form over `LiveConfig`, so every integration parameter
/// and credential goes straight into the running build — no rebuild, no source edit, no pasted
/// JSON. One binary, any partner's data.
///
/// Mirrors the React Native example's Config screen: the same field contract (PARTNER-CONFIG.md) and
/// the same two tiers — non-secret integration parameters, and secrets held in memory only. Every
/// surface reads `LiveConfig` live, so a value typed here takes effect on the next call; a change to a
/// value a session captured (the card id) rebuilds that session through `LiveConfig.credentialsDidChange`.
final class ConfigViewController: UIViewController {

    private let scrollView = UIScrollView()
    private let statusLabel = UILabel()
    private var fields: [ConfigField] = []
    private var environmentChips: [UIButton] = []

    // Non-secret integration parameters, in the same order the RN example lists them.
    private struct FieldSpec { let key: String; let label: String; let hint: String?; let secure: Bool }
    private static let integration: [FieldSpec] = [
        FieldSpec(key: "chainId", label: "Chain ID", hint: "X-Chain-Id — Wirex assigns per integration", secure: false),
        FieldSpec(key: "companyId", label: "Company ID", hint: "X-Company-Id — the Trade login names the user's company", secure: false),
        FieldSpec(key: "email", label: "User email", hint: "X-User-Email", secure: false),
        FieldSpec(key: "wallet", label: "User wallet", hint: "X-User-Wallet (EOA)", secure: false),
        FieldSpec(key: "cardId", label: "Card ID", hint: "the card Reveal / Collect act on", secure: false),
        FieldSpec(key: "cardholderName", label: "Cardholder name", hint: nil, secure: false),
        FieldSpec(key: "baasApiUrl", label: "BaaS API URL", hint: "the https host, no path — the Trade login and the Wallet \u{201C}Fetch estimate\u{201D} helper", secure: false),
    ]
    private static let secrets: [FieldSpec] = [
        FieldSpec(key: "bearer", label: "Bearer token", hint: "getAccessToken — Wirex bearer for the user; wins over the Trade login. Alone, Trade and Crypto read only, and take the chain from it", secure: true),
        FieldSpec(key: "actionToken", label: "Step-up action token", hint: "getActionToken — card data / PIN", secure: true),
        FieldSpec(key: "ownerKey", label: "Owner key (testing only)", hint: "the test user's exported key — approves (signs) the set-up, each trade and each send, and the Trade login", secure: true),
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Config"
        view.backgroundColor = Theme.bg
        buildLayout()
        refreshStatus()
        // A seed deep link that arrives while this screen is on screen changes the store without a
        // viewWillAppear; mirror the new values into the fields, skipping the one being edited.
        NotificationCenter.default.addObserver(
            self, selector: #selector(syncFields), name: LiveConfig.credentialsDidChange, object: nil,
        )
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Reflect whatever a seed deep link put in the store.
        syncFields()
        // Draw the log lines that arrived while this screen was off screen.
        renderDiag(force: true)
    }

    @objc private func syncFields() {
        fields.forEach { field in
            guard !field.isFirstResponder else { return }
            let value = LiveConfig.shared.credential(field.configKey)
            if field.text != value { field.text = value }
        }
        syncEnvironmentChips()
        captureSwitch.isOn = !LiveConfig.shared.isScreenProtectionDisabled
        refreshStatus()
    }

    // MARK: - Layout

    private func buildLayout() {
        let content = UIStackView()
        content.axis = .vertical
        content.spacing = 10
        content.translatesAutoresizingMaskIntoConstraints = false

        content.addArrangedSubview(titleLabel("Configuration"))
        content.addArrangedSubview(caption(
            "Type a partner's parameters here; every screen reads them live. Secrets stay in memory only."
        ))

        content.addArrangedSubview(sectionLabel("Seed link"))
        content.addArrangedSubview(seedLinkCard())

        content.addArrangedSubview(sectionLabel("Environment"))
        content.addArrangedSubview(environmentRow())

        content.addArrangedSubview(sectionLabel("Integration parameters"))
        content.addArrangedSubview(group(Self.integration))

        content.addArrangedSubview(sectionLabel("Secrets · memory only"))
        content.addArrangedSubview(group(Self.secrets))

        content.addArrangedSubview(sectionLabel("Screen capture"))
        content.addArrangedSubview(screenCaptureCard())

        content.addArrangedSubview(sectionLabel("Credentials status"))
        statusLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        statusLabel.numberOfLines = 0
        statusLabel.textColor = Theme.textDim
        let statusCard = card([statusLabel, pillButton("Refresh status", color: Theme.surfaceAlt, textColor: Theme.teal, action: #selector(refreshStatus))])
        content.addArrangedSubview(statusCard)

        let reset = pillButton("Reset all", color: .clear, textColor: Theme.pink, action: #selector(resetAll))
        reset.backgroundColor = Theme.pink.withAlphaComponent(0.13)
        reset.layer.borderWidth = 1
        reset.layer.borderColor = Theme.pink.cgColor
        let resetRow = UIStackView(arrangedSubviews: [reset, UIView()])
        resetRow.axis = .horizontal
        resetRow.spacing = 0
        content.setCustomSpacing(26, after: statusCard)
        content.addArrangedSubview(resetRow)

        content.setCustomSpacing(26, after: resetRow)
        content.addArrangedSubview(sectionLabel("Diagnostic log"))
        content.addArrangedSubview(diagnosticCard())

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.keyboardDismissMode = .onDrag
        scrollView.addSubview(content)
        view.addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            content.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 16),
            content.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 16),
            content.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -16),
            content.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -40),
            content.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -32),
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        tap.cancelsTouchesInView = false
        scrollView.addGestureRecognizer(tap)
    }

    /// The same `wirexqa://seed?d=…` link the app opens as a deep link, pasted instead — for a device
    /// where opening the link is awkward (a chat that strips the scheme, a locked-down browser).
    private let seedField = ConfigField()
    private let seedStatus = UILabel()

    private func seedLinkCard() -> UIView {
        seedField.placeholder = "wirexqa://seed?d=…"
        seedField.keyboardType = .URL
        seedField.returnKeyType = .done
        seedField.addTarget(self, action: #selector(applySeedLink), for: .editingDidEndOnExit)
        seedStatus.text = "Paste a seed link (the same one the app opens as a deep link); Apply fills every field below."
        seedStatus.font = .systemFont(ofSize: 12)
        seedStatus.textColor = Theme.textFaint
        seedStatus.numberOfLines = 0
        let apply = pillButton("Apply", color: Theme.accent, textColor: Theme.onAccent, action: #selector(applySeedLink))
        let applyRow = UIStackView(arrangedSubviews: [apply, UIView()])
        applyRow.axis = .horizontal
        return card([seedField, applyRow, seedStatus])
    }

    @objc private func applySeedLink() {
        diag.tap("Apply seed link")
        switch LiveConfig.shared.applySeedLink(seedField.text ?? "", source: "paste") {
        case .applied(let keys):
            seedStatus.text = "Applied \(keys.count) value\(keys.count == 1 ? "" : "s")"
            seedStatus.textColor = Theme.green
            seedField.text = ""
        case .rejected(let reason):
            // The contract line first, then why — so a link meant for another example says so.
            seedStatus.text = "Not a wirexqa://seed link — \(reason)"
            seedStatus.textColor = Theme.pink
        }
        view.endEditing(true)
        syncFields()
    }

    // MARK: - Diagnostic log

    private let diagView = EventLogView()
    private let diagCount = UILabel()

    /// The process-wide `DiagLog`, live, with Share / Copy / Clear. What goes with a bug report.
    private func diagnosticCard() -> UIView {
        let hint = caption(
            "Everything the example and the SDK reported this run: taps, deep links, config changes, "
                + "keyboard, SDK events. No secrets, no card data. Share it with a bug report."
        )
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = Theme.textFaint
        diagView.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        diagView.backgroundColor = Theme.surfaceAlt
        diagView.textColor = Theme.textDim
        diagView.heightAnchor.constraint(equalToConstant: 220).isActive = true
        diagCount.font = .systemFont(ofSize: 12)
        diagCount.textColor = Theme.textFaint
        let buttons = UIStackView(arrangedSubviews: [
            pillButton("Share log", color: Theme.accent, textColor: Theme.onAccent, action: #selector(shareDiag)),
            pillButton("Copy", color: Theme.surfaceAlt, textColor: Theme.teal, action: #selector(copyDiag)),
            pillButton("Clear", color: Theme.surfaceAlt, textColor: Theme.pink, action: #selector(clearDiag)),
            UIView(),
        ])
        buttons.axis = .horizontal
        buttons.spacing = 8
        DiagLog.shared.observe(self) { [weak self] in self?.scheduleDiagRender() }
        renderDiag(force: true)
        return card([hint, diagView, diagCount, buttons])
    }

    // The card draws the newest lines only, at most every `diagRenderInterval`, and only while the screen is in a
    // window. Redrawing the whole log on every line froze the app: the log keeps up to 2000 lines, a trade adds several
    // a second, and this screen stays alive after the first open. Share and Copy still hand over the whole log.
    private static let diagShownLines = 200
    private static let diagShownLineChars = 300
    private static let diagRenderInterval: TimeInterval = 0.5
    private var diagDirty = true
    private var diagScheduled = false

    private func scheduleDiagRender() {
        diagDirty = true
        guard !diagScheduled else { return }
        diagScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.diagRenderInterval) { [weak self] in
            self?.diagScheduled = false
            self?.renderDiag(force: false)
        }
    }

    /// `force` draws even before the view is in a window: the build of the card, and `viewWillAppear`.
    private func renderDiag(force: Bool) {
        guard diagDirty, force || viewIfLoaded?.window != nil else { return }
        diagDirty = false
        diagView.replace(DiagLog.shared.tail(Self.diagShownLines, maxLineChars: Self.diagShownLineChars))
        let total = DiagLog.shared.count
        diagCount.text = total > Self.diagShownLines
            ? "\(total) lines · the last \(Self.diagShownLines) shown; Share and Copy take all"
            : "\(total) lines"
    }

    @objc private func shareDiag() {
        diag.tap("Share log")
        let text = DiagLog.shared.exportText
        // A file, not a text item: a long text is refused by AirDrop to a Mac.
        let item: Any = DiagLogFile.write(text, stack: "ios-native") ?? text
        let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        // iPad presents this as a popover and needs an anchor.
        sheet.popoverPresentationController?.sourceView = diagView
        sheet.popoverPresentationController?.sourceRect = diagView.bounds
        present(sheet, animated: true)
    }

    @objc private func copyDiag() {
        diag.tap("Copy log")
        UIPasteboard.general.string = DiagLog.shared.exportText
        diagCount.text = "\(DiagLog.shared.count) lines — copied"
    }

    @objc private func clearDiag() {
        DiagLog.shared.clear()
    }

    private func environmentRow() -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 10
        for name in ["test", "production"] {
            let chip = UIButton(type: .custom)
            chip.setTitle(name, for: .normal)
            chip.titleLabel?.font = .systemFont(ofSize: 15, weight: .bold)
            chip.contentEdgeInsets = UIEdgeInsets(top: 10, left: 20, bottom: 10, right: 20)
            chip.layer.cornerRadius = 20
            chip.layer.borderWidth = 1
            chip.accessibilityIdentifier = name
            chip.addTarget(self, action: #selector(pickEnvironment(_:)), for: .touchUpInside)
            environmentChips.append(chip)
            row.addArrangedSubview(chip)
        }
        row.addArrangedSubview(UIView())
        syncEnvironmentChips()
        return row
    }

    private let captureSwitch = UISwitch()

    /// DEV/TEST ONLY. Off = `dangerouslyDisableScreenProtection: true` on Reveal, Collect and 3DS, so a test can
    /// capture the surfaces (the Simulator renders the secure layer blank otherwise). A seed link can set
    /// the same key (`disableScreenProtection`). Never ship a build with it off to cardholders.
    private func screenCaptureCard() -> UIView {
        let label = UILabel()
        label.text = "Screen-capture protection"
        label.font = .systemFont(ofSize: 14, weight: .bold)
        label.textColor = Theme.text
        let hint = UILabel()
        hint.text = "On — card data is HIDDEN from screenshots / recording on Reveal, Collect & 3DS (the secure default).\nOff — data is VISIBLE, so a screenshot or a recording captures it."
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = Theme.textFaint
        hint.numberOfLines = 0
        let texts = UIStackView(arrangedSubviews: [label, hint])
        texts.axis = .vertical
        texts.spacing = 2
        captureSwitch.onTintColor = Theme.accent
        captureSwitch.isOn = !LiveConfig.shared.isScreenProtectionDisabled
        captureSwitch.addTarget(self, action: #selector(captureSwitchChanged), for: .valueChanged)
        captureSwitch.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [texts, captureSwitch])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 12
        return card([row])
    }

    @objc private func captureSwitchChanged() {
        diag.config("screen-capture protection \(captureSwitch.isOn ? "on" : "off")")
        LiveConfig.shared.setCredential("disableScreenProtection", captureSwitch.isOn ? "" : "true")
    }

    private func group(_ specs: [FieldSpec]) -> UIView {
        var views: [UIView] = []
        for spec in specs {
            let field = ConfigField()
            field.configKey = spec.key
            field.text = LiveConfig.shared.credential(spec.key)
            field.isSecureTextEntry = spec.secure
            field.placeholder = spec.secure ? "paste…" : ""
            field.addTarget(self, action: #selector(fieldChanged(_:)), for: .editingChanged)
            field.addTarget(self, action: #selector(fieldEnded(_:)), for: .editingDidEnd)
            fields.append(field)

            let label = UILabel()
            label.text = spec.label
            label.font = .systemFont(ofSize: 14, weight: .bold)
            label.textColor = Theme.text

            var stack: [UIView] = [label]
            if let hint = spec.hint {
                let hintLabel = UILabel()
                hintLabel.text = hint
                hintLabel.font = .systemFont(ofSize: 12)
                hintLabel.textColor = Theme.textFaint
                hintLabel.numberOfLines = 0
                stack.append(hintLabel)
            }
            stack.append(field)
            let fieldStack = UIStackView(arrangedSubviews: stack)
            fieldStack.axis = .vertical
            fieldStack.spacing = 4
            views.append(fieldStack)
        }
        return card(views, spacing: 12)
    }

    // MARK: - Actions

    @objc private func pickEnvironment(_ sender: UIButton) {
        diag.tap("environment '\(sender.currentTitle ?? "test")'")
        LiveConfig.shared.setCredential("environment", sender.currentTitle ?? "test")
        syncEnvironmentChips()
    }

    private func syncEnvironmentChips() {
        let current = LiveConfig.shared.environment
        for chip in environmentChips {
            let on = chip.currentTitle == current
            chip.backgroundColor = on ? Theme.accent : Theme.surface
            chip.layer.borderColor = (on ? Theme.accent : Theme.border).cgColor
            chip.setTitleColor(on ? Theme.onAccent : Theme.textDim, for: .normal)
        }
    }

    /// Mid-edit: keep the store live without posting, so screens do not rebuild on every keystroke.
    @objc private func fieldChanged(_ sender: ConfigField) {
        LiveConfig.shared.setCredential(sender.configKey, sender.text ?? "", notify: false)
    }

    /// On blur: post the change, so a screen that captured the value (the card id) rebuilds once.
    @objc private func fieldEnded(_ sender: ConfigField) {
        LiveConfig.shared.setCredential(sender.configKey, sender.text ?? "", notify: true)
        refreshStatus()
    }

    @objc private func refreshStatus() {
        statusLabel.text = LiveConfig.shared.credentialsStatus()
    }

    @objc private func resetAll() {
        diag.tap("Reset all")
        // The field being edited commits first: ending the edit after the reset would write its old text back.
        view.endEditing(true)
        LiveConfig.shared.resetCredentials()
        syncFields()
    }

    @objc private func dismissKeyboard() { view.endEditing(true) }

    // MARK: - Styling helpers (the RN example's dark palette)

    private func titleLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 24, weight: .heavy)
        label.textColor = Theme.text
        return label
    }

    private func caption(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 13)
        label.textColor = Theme.textDim
        label.numberOfLines = 0
        return label
    }

    private func sectionLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text.uppercased()
        label.font = .systemFont(ofSize: 12, weight: .heavy)
        label.textColor = Theme.textFaint
        return label
    }

    private func card(_ views: [UIView], spacing: CGFloat = 12) -> UIView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = .vertical
        stack.spacing = spacing
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14)
        stack.backgroundColor = Theme.surface
        stack.layer.cornerRadius = 20
        stack.layer.borderWidth = 1
        stack.layer.borderColor = Theme.border.cgColor
        return stack
    }

    private func pillButton(_ title: String, color: UIColor, textColor: UIColor, action: Selector) -> UIButton {
        let button = UIButton(type: .custom)
        button.setTitle(title, for: .normal)
        button.setTitleColor(textColor, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        button.backgroundColor = color
        button.contentEdgeInsets = UIEdgeInsets(top: 12, left: 18, bottom: 12, right: 18)
        button.layer.cornerRadius = 14
        button.addTarget(self, action: action, for: .touchUpInside)
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }
}

/// A text field that carries the `LiveConfig` key it edits, so one `@objc` handler serves every field.
final class ConfigField: UITextField {
    var configKey = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        font = .systemFont(ofSize: 15)
        textColor = Theme.text
        backgroundColor = Theme.surfaceAlt
        autocapitalizationType = .none
        autocorrectionType = .no
        // A JWT is base64url (`-`, `_`) and JSON needs straight quotes; iOS substitution corrupts both
        // into something that still looks right and is rejected by the backend.
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        clearButtonMode = .whileEditing
        layer.cornerRadius = 10
        layer.borderWidth = 1
        layer.borderColor = Theme.border.cgColor
        heightAnchor.constraint(equalToConstant: 44).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    private let inset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
    override func textRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: inset) }
    override func editingRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: inset) }
    override func placeholderRect(forBounds bounds: CGRect) -> CGRect { bounds.inset(by: inset) }
}

/// The React Native example's palette, so the Config screen reads as the same product on every platform.
enum Theme {
    static let bg = UIColor(red: 0x0E / 255, green: 0x0E / 255, blue: 0x1A / 255, alpha: 1)
    static let surface = UIColor(red: 0x17 / 255, green: 0x17 / 255, blue: 0x2A / 255, alpha: 1)
    static let surfaceAlt = UIColor(red: 0x1F / 255, green: 0x1F / 255, blue: 0x38 / 255, alpha: 1)
    static let border = UIColor(red: 0x2A / 255, green: 0x2A / 255, blue: 0x47 / 255, alpha: 1)
    static let accent = UIColor(red: 0x57 / 255, green: 0x53 / 255, blue: 0xEA / 255, alpha: 1)
    static let pink = UIColor(red: 0xFF / 255, green: 0x40 / 255, blue: 0x7F / 255, alpha: 1)
    static let green = UIColor(red: 0x3C / 255, green: 0xC6 / 255, blue: 0x5E / 255, alpha: 1)
    static let teal = UIColor(red: 0x57 / 255, green: 0xC9 / 255, blue: 0xF9 / 255, alpha: 1)
    static let text = UIColor.white
    static let textDim = UIColor(red: 0xA0 / 255, green: 0xA0 / 255, blue: 0xC0 / 255, alpha: 1)
    static let textFaint = UIColor(red: 0x6D / 255, green: 0x6D / 255, blue: 0x8A / 255, alpha: 1)
    static let onAccent = UIColor.white
}

/// The log as a `.txt` file in the app's temporary folder, so the share sheet hands over a file: AirDrop to a Mac and
/// mail take a file of any size, while a long text item is refused.
enum DiagLogFile {
    static func write(_ text: String, stack: String) -> URL? {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wirex-\(stack)-log-\(stamp).txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}
