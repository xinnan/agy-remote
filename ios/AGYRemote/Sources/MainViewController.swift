import Network
import UIKit
import WebKit

private final class WeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

final class MainViewController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    private static let bridgeHandlerName = "agyBridge"
    private static let authCookieName = "agy_remote_token"
    private static let keyNotifAsked = "agy_remote_notif_perm_asked"
    private static let colorLightBar = UIColor(red: 238.0 / 255.0, green: 246.0 / 255.0, blue: 245.0 / 255.0, alpha: 1.0)
    private static let colorDarkBar = UIColor(red: 7.0 / 255.0, green: 13.0 / 255.0, blue: 20.0 / 255.0, alpha: 1.0)
    private static let uuidRegex = try? NSRegularExpression(
        pattern: "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
    )

    private var webView: WKWebView!
    private var userContentController: WKUserContentController!
    private var webViewBottomConstraint: NSLayoutConstraint!

    private let statusOverlay = GlassStatusOverlayView()
    private let edgeBackPill = LiquidGlassFactory.makeGlassCapsule(style: .regular, interactive: true)
    private let edgeBackChevron = UIImageView()
    private var edgeBackLeadingConstraint: NSLayoutConstraint!
    private var edgeBackCenterYConstraint: NSLayoutConstraint!
    private var edgeBackThresholdTriggered = false
    private let edgeBackHaptic = UIImpactFeedbackGenerator(style: .light)

    private var isDarkTheme: Bool = false
    private var hasBeenBackgrounded: Bool = false
    private var webReady: Bool = false
    private var showingLocalOverlay: Bool = false

    private var pendingDeepLinkCid: String?
    private var pendingPairingPrefill: BoardConfig.ParsedPairing?
    private var initialPresentationDone: Bool = false

    private var pathMonitor: NWPathMonitor?
    private let pathMonitorQueue = DispatchQueue(label: "dev.agyremote.network.monitor")
    private var lastPathSignature: String?
    private var networkWasUnsatisfied: Bool = false
    private var pendingNetRetry1: DispatchWorkItem?
    private var pendingNetRetry2: DispatchWorkItem?

    override var preferredStatusBarStyle: UIStatusBarStyle {
        isDarkTheme ? .lightContent : .darkContent
    }

    deinit {
        cancelPendingNetRetries()
        pathMonitor?.cancel()
        pathMonitor = nil
        NotificationCenter.default.removeObserver(self)
        userContentController?.removeScriptMessageHandler(forName: Self.bridgeHandlerName)
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        isDarkTheme = (traitCollection.userInterfaceStyle == .dark)

        configureWebView()
        configureStatusOverlay()
        configureEdgeBackIndicator()
        applyBarTheme(dark: isDarkTheme)
        setupEdgeSwipeBack()
        observeKeyboard()
        startNetworkMonitor()

        NotifyWatchManager.shared.onOpenConversation = { [weak self] cid in
            self?.deliverDeepLinkToWeb(cid)
        }
        NotifyWatchManager.shared.onStatusChanged = { [weak self] in
            self?.pushNativeStatusToWeb()
        }
        NotifyWatchManager.shared.refreshAuthorizationStatus { [weak self] _ in
            self?.pushNativeStatusToWeb()
        }

        if !BoardConfig.isConfigured() {
            showSetupWelcomeOverlay()
        } else {
            loadConfiguredBoard()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !initialPresentationDone else { return }
        initialPresentationDone = true

        if let prefill = pendingPairingPrefill {
            pendingPairingPrefill = nil
            showServerConfigSheet(required: !BoardConfig.isConfigured(), prefill: prefill)
        } else if !BoardConfig.isConfigured() {
            showServerConfigSheet(required: true, prefill: nil)
        }
    }

    // MARK: - WebView & Bridge Configuration

    private func configureWebView() {
        let controller = WKUserContentController()
        controller.add(WeakScriptMessageHandler(delegate: self), name: Self.bridgeHandlerName)
        userContentController = controller
        installInjectedUserScripts()

        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.upgradeKnownHostsToHTTPS = false
        config.applicationNameForUserAgent = "AGYRemoteApp/\(BoardConfig.appVersion)"
        config.defaultWebpagePreferences.allowsContentJavaScript = true

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.translatesAutoresizingMaskIntoConstraints = false
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.isOpaque = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.scrollView.bounces = false
        wv.allowsBackForwardNavigationGestures = false
        #if DEBUG
        wv.isInspectable = true
        #endif

        view.addSubview(wv)
        webViewBottomConstraint = wv.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        NSLayoutConstraint.activate([
            wv.topAnchor.constraint(equalTo: view.topAnchor),
            wv.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            wv.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webViewBottomConstraint
        ])

        webView = wv
    }

    private func configureStatusOverlay() {
        statusOverlay.translatesAutoresizingMaskIntoConstraints = false
        statusOverlay.isHidden = true
        view.addSubview(statusOverlay)
        NSLayoutConstraint.activate([
            statusOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            statusOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            statusOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
    }

    private func configureEdgeBackIndicator() {
        edgeBackPill.isUserInteractionEnabled = false
        edgeBackPill.alpha = 0

        let symbolConfig = UIImage.SymbolConfiguration(pointSize: 16, weight: .bold)
        edgeBackChevron.translatesAutoresizingMaskIntoConstraints = false
        edgeBackChevron.image = UIImage(systemName: "chevron.left", withConfiguration: symbolConfig)
        edgeBackChevron.tintColor = .label
        edgeBackChevron.contentMode = .scaleAspectFit
        edgeBackPill.contentView.addSubview(edgeBackChevron)

        view.addSubview(edgeBackPill)
        edgeBackLeadingConstraint = edgeBackPill.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: -52)
        edgeBackCenterYConstraint = edgeBackPill.centerYAnchor.constraint(equalTo: view.topAnchor, constant: 300)

        NSLayoutConstraint.activate([
            edgeBackPill.widthAnchor.constraint(equalToConstant: 44),
            edgeBackPill.heightAnchor.constraint(equalToConstant: 44),
            edgeBackLeadingConstraint,
            edgeBackCenterYConstraint,
            edgeBackChevron.centerXAnchor.constraint(equalTo: edgeBackPill.contentView.centerXAnchor, constant: -1),
            edgeBackChevron.centerYAnchor.constraint(equalTo: edgeBackPill.contentView.centerYAnchor)
        ])
    }

    private func buildNativeStatusJSON() -> String {
        let dict: [String: Any] = [
            "version": BoardConfig.appVersion,
            "notifGranted": NotifyWatchManager.shared.notificationGranted,
            "watching": NotifyWatchManager.shared.isRunning,
            "serverName": BoardConfig.getName(),
            "serverOrigin": BoardConfig.getOrigin(),
            "liquidGlass": BoardConfig.isLiquidGlassEnabled()
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let raw = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return raw
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }

    private func installInjectedUserScripts() {
        let statusJson = buildNativeStatusJSON()
        let bridgeJS = """
        (function() {
          var status = \(statusJson);
          window.__agySetNativeStatus = function(next) {
            if (next && typeof next === 'object') {
              status = next;
            }
          };
          function post(method, args) {
            try {
              window.webkit.messageHandlers.\(Self.bridgeHandlerName).postMessage({
                method: method,
                args: args || []
              });
            } catch (e) {}
          }
          window.AndroidBridge = {
            setTheme: function(dark) { post('setTheme', [Boolean(dark)]); },
            copyText: function(text) { post('copyText', [String(text == null ? '' : text)]); },
            onWebReady: function() { post('onWebReady', []); },
            setActiveConversation: function(cid) { post('setActiveConversation', [String(cid == null ? '' : cid)]); },
            setWatching: function(active, activeCount) { post('setWatching', [Boolean(active), Number(activeCount || 0)]); },
            stopWatching: function() { post('stopWatching', []); },
            requestNotificationPermission: function() { post('requestNotificationPermission', []); },
            openServerSettings: function() { post('openServerSettings', []); },
            reconnectServer: function() { post('reconnectServer', []); },
            getAppStatus: function() { return JSON.stringify(status); }
          };
        })();
        """

        let glassJS = LiquidGlassWebTheme.makeInjectorScript(enabled: BoardConfig.isLiquidGlassEnabled())

        userContentController.removeAllUserScripts()
        userContentController.addUserScript(
            WKUserScript(source: bridgeJS, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
        userContentController.addUserScript(
            WKUserScript(source: glassJS, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )
    }

    private func pushNativeStatusToWeb() {
        installInjectedUserScripts()
        guard let webView, webReady, isTrustedWebUrl() else { return }
        let statusJson = buildNativeStatusJSON()
        webView.evaluateJavaScript(
            "window.__agySetNativeStatus && window.__agySetNativeStatus(\(statusJson));",
            completionHandler: nil
        )
    }

    private func applyLiquidGlassPreferenceToWeb(_ enabled: Bool) {
        installInjectedUserScripts()
        guard let webView, isTrustedWebUrl() else { return }
        let flag = enabled ? "true" : "false"
        webView.evaluateJavaScript(
            "window.__agySetLiquidGlass && window.__agySetLiquidGlass(\(flag));",
            completionHandler: nil
        )
    }

    // MARK: - Theme & Bars

    private func applyBarTheme(dark: Bool) {
        isDarkTheme = dark
        let bg = dark ? Self.colorDarkBar : Self.colorLightBar
        view.backgroundColor = bg
        webView?.backgroundColor = bg
        webView?.scrollView.backgroundColor = bg
        overrideUserInterfaceStyle = dark ? .dark : .light
        setNeedsStatusBarAppearanceUpdate()
    }

    // MARK: - Board Loading & Cookie Sync

    private func loadConfiguredBoard() {
        let origin = BoardConfig.getOrigin()
        guard !origin.isEmpty else {
            showSetupWelcomeOverlay()
            return
        }
        webReady = false
        hideStatusOverlay()
        installInjectedUserScripts()
        syncAuthCookieAndLoad(origin: origin, token: BoardConfig.getToken())
    }

    private func syncAuthCookieAndLoad(origin: String, token: String) {
        guard let baseURL = URL(string: "\(origin)/"),
              let host = baseURL.host else {
            showOfflineOverlay(reason: "无效的服务器地址")
            return
        }

        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let cookieStore = webView.configuration.websiteDataStore.httpCookieStore

        let loadBoard: () -> Void = { [weak self] in
            guard let self else { return }
            let targetURL: URL
            if !cleanToken.isEmpty {
                let encoded = Self.encodeURIComponent(cleanToken)
                targetURL = URL(string: "\(origin)/#token=\(encoded)") ?? baseURL
            } else {
                targetURL = baseURL
            }
            var request = URLRequest(url: targetURL)
            if !cleanToken.isEmpty {
                request.setValue("\(Self.authCookieName)=\(cleanToken)", forHTTPHeaderField: "Cookie")
            }
            self.webView.load(request)
        }

        if !cleanToken.isEmpty {
            var props: [HTTPCookiePropertyKey: Any] = [
                .name: Self.authCookieName,
                .value: cleanToken,
                .domain: host,
                .path: "/",
                .expires: Date(timeIntervalSinceNow: 30 * 24 * 3600),
                .sameSitePolicy: HTTPCookieStringPolicy.sameSiteLax
            ]
            if baseURL.scheme?.lowercased() == "https" {
                props[.secure] = "TRUE"
            }
            if let cookie = HTTPCookie(properties: props) {
                cookieStore.setCookie(cookie) {
                    DispatchQueue.main.async(execute: loadBoard)
                }
                return
            }
            loadBoard()
        } else {
            cookieStore.getAllCookies { cookies in
                let stale = cookies.filter {
                    $0.name == Self.authCookieName && $0.domain.caseInsensitiveCompare(host) == .orderedSame
                }
                guard !stale.isEmpty else {
                    DispatchQueue.main.async(execute: loadBoard)
                    return
                }
                let group = DispatchGroup()
                for c in stale {
                    group.enter()
                    cookieStore.delete(c) {
                        group.leave()
                    }
                }
                group.notify(queue: .main, execute: loadBoard)
            }
        }
    }

    private func isMatchingActiveOrigin(_ url: URL?) -> Bool {
        let origin = BoardConfig.getOrigin()
        guard !origin.isEmpty, let urlStr = url?.absoluteString else {
            return false
        }
        return urlStr == origin
            || urlStr.hasPrefix("\(origin)/")
            || urlStr.hasPrefix("\(origin)?")
            || urlStr.hasPrefix("\(origin)#")
    }

    private func isTrustedWebUrl() -> Bool {
        isMatchingActiveOrigin(webView?.url)
    }

    // MARK: - Incoming URL & Deep Link

    func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "agyremote" else { return }
        guard let parsed = BoardConfig.parsePairingString(url.absoluteString), !parsed.origin.isEmpty else {
            ToastPresenter.show("未识别到有效的配对链接", in: self)
            return
        }
        if isViewLoaded && view.window != nil && initialPresentationDone {
            showServerConfigSheet(required: !BoardConfig.isConfigured(), prefill: parsed)
        } else {
            pendingPairingPrefill = parsed
        }
    }

    private func deliverDeepLinkToWeb(_ cid: String) {
        let clean = cid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidUUID(clean) else { return }
        if webReady, isTrustedWebUrl() {
            webView.evaluateJavaScript(
                "window.__agyOpenConversation && window.__agyOpenConversation('\(clean)');",
                completionHandler: nil
            )
        } else {
            pendingDeepLinkCid = clean
        }
    }

    private func flushPendingWebDeliveries() {
        guard webReady, isTrustedWebUrl() else { return }
        if let cid = pendingDeepLinkCid {
            pendingDeepLinkCid = nil
            deliverDeepLinkToWeb(cid)
        }
    }

    // MARK: - Server Config Liquid Glass Sheet

    private func showServerConfigSheet(required: Bool, prefill: BoardConfig.ParsedPairing?) {
        let presentBlock = { [weak self] in
            guard let self else { return }
            let vc = ServerConfigViewController(
                required: required,
                prefill: prefill,
                onSaved: { [weak self] name, origin, token in
                    self?.applyAndLoadServer(name: name, origin: origin, token: token)
                },
                onLiquidGlassChanged: { [weak self] enabled in
                    self?.applyLiquidGlassPreferenceToWeb(enabled)
                }
            )
            let nav = UINavigationController(rootViewController: vc)
            nav.modalPresentationStyle = .pageSheet
            nav.isModalInPresentation = required
            nav.overrideUserInterfaceStyle = self.overrideUserInterfaceStyle
            if let sheet = nav.sheetPresentationController {
                sheet.detents = [.large()]
                sheet.prefersGrabberVisible = !required
                sheet.preferredCornerRadius = 32
            }
            self.present(nav, animated: true)
        }

        if presentedViewController != nil {
            dismiss(animated: false, completion: presentBlock)
        } else {
            presentBlock()
        }
    }

    private func applyAndLoadServer(name: String, origin: String, token: String) {
        do {
            try BoardConfig.saveActive(name: name, rawOrigin: origin, token: token)
            NotifyWatchManager.shared.notifyConfigChanged()
            loadConfiguredBoard()
        } catch {
            ToastPresenter.show(error.localizedDescription, in: self)
        }
    }

    // MARK: - Notification Permissions & Watcher Triggers

    private func maybeStartWatchService(active: Bool, activeCount: Int) {
        guard active, BoardConfig.isConfigured() else { return }
        NotifyWatchManager.shared.userStoppedExplicitly = false

        if NotifyWatchManager.shared.notificationGranted {
            NotifyWatchManager.shared.startWatching(hintActiveCount: activeCount)
            return
        }

        let defaults = UserDefaults.standard
        let alreadyAsked = defaults.bool(forKey: Self.keyNotifAsked)
        if !alreadyAsked {
            defaults.set(true, forKey: Self.keyNotifAsked)
            let count = max(1, activeCount)
            NotifyWatchManager.shared.requestAuthorization { [weak self] granted, _ in
                guard let self else { return }
                self.pushNativeStatusToWeb()
                if granted {
                    ToastPresenter.show("已开启完成与待确认提醒", in: self)
                    NotifyWatchManager.shared.startWatching(hintActiveCount: count)
                } else {
                    ToastPresenter.show("未开启通知权限，可随时在会话菜单中开启", in: self)
                }
            }
        }
    }

    private func requestOrOpenNotificationSettings() {
        UserDefaults.standard.set(true, forKey: Self.keyNotifAsked)
        NotifyWatchManager.shared.requestAuthorization { [weak self] granted, status in
            guard let self else { return }
            self.pushNativeStatusToWeb()
            if granted {
                ToastPresenter.show("手机通知权限已开启", in: self)
                if BoardConfig.isConfigured() {
                    NotifyWatchManager.shared.startWatching(hintActiveCount: 1)
                }
                return
            }
            if status == .denied, let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(settingsURL, options: [:], completionHandler: nil)
            } else {
                ToastPresenter.show("请在系统设置中开启 AGY Remote 通知权限", in: self)
            }
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == Self.bridgeHandlerName,
              let body = message.body as? [String: Any],
              let method = body["method"] as? String else {
            return
        }
        let args = body["args"] as? [Any] ?? []

        switch method {
        case "setTheme":
            guard isTrustedWebUrl() else { return }
            let dark = (args.first as? Bool) ?? ((args.first as? NSNumber)?.boolValue ?? false)
            applyBarTheme(dark: dark)

        case "copyText":
            guard isTrustedWebUrl(), let text = args.first as? String else { return }
            UIPasteboard.general.string = text

        case "onWebReady":
            guard isTrustedWebUrl() else { return }
            webReady = true
            hideStatusOverlay()
            pushNativeStatusToWeb()
            flushPendingWebDeliveries()

        case "setActiveConversation":
            guard isTrustedWebUrl() else { return }
            let cid = (args.first as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            NotifyWatchManager.shared.currentForegroundConvId = cid
            if !cid.isEmpty && NotifyWatchManager.shared.appInForeground {
                NotifyWatchManager.shared.clearConversationNotifications(cid: cid)
            }

        case "setWatching":
            guard isTrustedWebUrl() else { return }
            let active = (args.first as? Bool) ?? ((args.first as? NSNumber)?.boolValue ?? false)
            let count: Int
            if args.count > 1 {
                count = (args[1] as? Int) ?? ((args[1] as? NSNumber)?.intValue ?? 0)
            } else {
                count = 0
            }
            maybeStartWatchService(active: active, activeCount: count)

        case "stopWatching":
            guard isTrustedWebUrl() else { return }
            NotifyWatchManager.shared.stopWatching(explicit: true)

        case "requestNotificationPermission":
            guard isTrustedWebUrl() else { return }
            requestOrOpenNotificationSettings()

        case "openServerSettings":
            guard isTrustedWebUrl() || showingLocalOverlay else { return }
            showServerConfigSheet(required: !BoardConfig.isConfigured(), prefill: nil)

        case "reconnectServer":
            guard showingLocalOverlay && BoardConfig.isConfigured() else { return }
            loadConfiguredBoard()

        default:
            break
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }

        if url.absoluteString == "about:blank" || isMatchingActiveOrigin(url) {
            decisionHandler(.allow)
            return
        }

        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "http" || scheme == "https" || scheme == "mailto" {
            if navigationAction.targetFrame?.isMainFrame != false || navigationAction.navigationType == .linkActivated {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                decisionHandler(.cancel)
                return
            }
        }

        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleMainFrameLoadError(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleMainFrameLoadError(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webReady = false
        if BoardConfig.isConfigured() {
            loadConfiguredBoard()
        } else {
            showSetupWelcomeOverlay()
        }
    }

    private func handleMainFrameLoadError(_ error: Error) {
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
            return
        }
        if nsErr.domain == "WebKitErrorDomain" && nsErr.code == 102 {
            return
        }
        webReady = false
        let desc = error.localizedDescription.isEmpty ? "无法连接到服务" : error.localizedDescription
        showOfflineOverlay(reason: desc)
    }

    // MARK: - WKUIDelegate

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            if isMatchingActiveOrigin(url) {
                webView.load(navigationAction.request)
            } else {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        }
        return nil
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            completionHandler()
        })
        presentAlertSafely(alert, fallback: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in
            completionHandler(false)
        })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            completionHandler(true)
        })
        presentAlertSafely(alert) {
            completionHandler(false)
        }
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        let alert = UIAlertController(title: prompt, message: nil, preferredStyle: .alert)
        alert.addTextField { tf in
            tf.text = defaultText ?? ""
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in
            completionHandler(nil)
        })
        alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
            completionHandler(alert.textFields?.first?.text ?? "")
        })
        presentAlertSafely(alert) {
            completionHandler(nil)
        }
    }

    private func presentAlertSafely(_ alert: UIAlertController, fallback: () -> Void) {
        guard presentedViewController == nil else {
            fallback()
            return
        }
        present(alert, animated: true)
    }

    // MARK: - Native Liquid Glass Welcome & Offline Overlays

    private func showSetupWelcomeOverlay() {
        showingLocalOverlay = true
        webReady = false
        statusOverlay.configure(mode: .welcome)
        statusOverlay.onPrimaryAction = { [weak self] in
            self?.showServerConfigSheet(required: !BoardConfig.isConfigured(), prefill: nil)
        }
        statusOverlay.onSecondaryAction = nil
        if statusOverlay.isHidden {
            statusOverlay.isHidden = false
            statusOverlay.animateAppear()
        }
    }

    private func showOfflineOverlay(reason: String) {
        showingLocalOverlay = true
        statusOverlay.configure(mode: .offline(origin: BoardConfig.getOrigin(), reason: reason))
        statusOverlay.onPrimaryAction = { [weak self] in
            self?.loadConfiguredBoard()
        }
        statusOverlay.onSecondaryAction = { [weak self] in
            self?.showServerConfigSheet(required: !BoardConfig.isConfigured(), prefill: nil)
        }
        if statusOverlay.isHidden {
            statusOverlay.isHidden = false
            statusOverlay.animateAppear()
        }
    }

    private func hideStatusOverlay() {
        showingLocalOverlay = false
        guard !statusOverlay.isHidden else { return }
        UIView.animate(withDuration: 0.24, animations: {
            self.statusOverlay.alpha = 0
        }, completion: { _ in
            if !self.showingLocalOverlay {
                self.statusOverlay.isHidden = true
            }
        })
    }

    // MARK: - Left-Edge Swipe Back with Liquid Glass Tactile Indicator

    private func setupEdgeSwipeBack() {
        let edgePan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgeSwipeBack(_:)))
        edgePan.edges = .left
        view.addGestureRecognizer(edgePan)
    }

    @objc private func handleEdgeSwipeBack(_ gesture: UIScreenEdgePanGestureRecognizer) {
        guard !showingLocalOverlay else { return }
        let translation = gesture.translation(in: view)
        let velocity = gesture.velocity(in: view)
        let location = gesture.location(in: view)

        switch gesture.state {
        case .began:
            edgeBackThresholdTriggered = false
            edgeBackHaptic.prepare()
            let clampedY = min(max(location.y, view.safeAreaInsets.top + 60), view.bounds.height - view.safeAreaInsets.bottom - 60)
            edgeBackCenterYConstraint.constant = clampedY
            edgeBackLeadingConstraint.constant = -48
            view.layoutIfNeeded()

        case .changed:
            let progress = min(max(translation.x / 80.0, 0.0), 1.0)
            let easedOffset = -44.0 + (progress * 60.0)
            edgeBackLeadingConstraint.constant = easedOffset
            edgeBackPill.alpha = progress
            let scale = 0.82 + (0.22 * progress)
            edgeBackPill.transform = CGAffineTransform(scaleX: scale, y: scale)
            let crossed = translation.x > 55
            if crossed && !edgeBackThresholdTriggered {
                edgeBackThresholdTriggered = true
                edgeBackHaptic.impactOccurred()
                edgeBackChevron.tintColor = LiquidGlassPalette.accentTeal
            } else if !crossed && edgeBackThresholdTriggered {
                edgeBackThresholdTriggered = false
                edgeBackChevron.tintColor = .label
            }

        case .ended, .cancelled, .failed:
            let shouldGoBack = gesture.state == .ended && (translation.x > 55 || velocity.x > 300)
            edgeBackLeadingConstraint.constant = -52
            UIView.animate(
                withDuration: 0.28,
                delay: 0,
                usingSpringWithDamping: 0.82,
                initialSpringVelocity: 0.4,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                self.edgeBackPill.alpha = 0
                self.edgeBackPill.transform = CGAffineTransform(scaleX: 0.78, y: 0.78)
                self.edgeBackChevron.tintColor = .label
                self.view.layoutIfNeeded()
            }
            if shouldGoBack {
                handleBackAction()
            }

        default:
            break
        }
    }

    private func handleBackAction() {
        guard let webView, !showingLocalOverlay else { return }
        let boardUrl = BoardConfig.getBoardUrl()
        let js = "(function(){try{return Boolean(window.__agyHandleBack && window.__agyHandleBack());}catch(e){return false;}})()"
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self else { return }
            let handled = (result as? Bool) ?? ((result as? NSNumber)?.boolValue ?? false)
            if handled { return }
            if self.webView.canGoBack, let cur = self.webView.url?.absoluteString, cur != boardUrl {
                self.webView.goBack()
            }
        }
    }

    // MARK: - Keyboard Inset Handling

    private func observeKeyboard() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardWillChangeFrame(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
    }

    @objc private func handleKeyboardWillChangeFrame(_ notification: Notification) {
        guard presentedViewController == nil,
              let userInfo = notification.userInfo,
              let endFrame = userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
            return
        }
        let converted = view.convert(endFrame, from: nil)
        let overlap = max(0, view.bounds.maxY - converted.minY)
        animateWebViewBottomInset(overlap, userInfo: userInfo)
    }

    @objc private func handleKeyboardWillHide(_ notification: Notification) {
        animateWebViewBottomInset(0, userInfo: notification.userInfo)
    }

    private func animateWebViewBottomInset(_ inset: CGFloat, userInfo: [AnyHashable: Any]?) {
        let targetConstant = -inset
        guard abs(webViewBottomConstraint.constant - targetConstant) > 0.5 else { return }
        let duration = (userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        let curveRaw = (userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt) ?? 7
        let options = UIView.AnimationOptions(rawValue: (curveRaw << 16) | UIView.AnimationOptions.beginFromCurrentState.rawValue)

        webViewBottomConstraint.constant = targetConstant
        UIView.animate(withDuration: duration, delay: 0, options: options) {
            self.view.layoutIfNeeded()
        }
    }

    // MARK: - Network Monitoring (NWPathMonitor)

    private func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let ifaces = path.availableInterfaces.map { $0.name }.sorted().joined(separator: ",")
            let sig = "\(path.status)|\(ifaces)"

            if self.lastPathSignature == nil {
                self.lastPathSignature = sig
                self.networkWasUnsatisfied = (path.status != .satisfied)
                return
            }

            if path.status != .satisfied {
                self.networkWasUnsatisfied = true
                self.lastPathSignature = sig
                return
            }

            let changed = (sig != self.lastPathSignature) || self.networkWasUnsatisfied
            self.lastPathSignature = sig
            self.networkWasUnsatisfied = false
            if changed {
                self.scheduleNetworkReconnect()
            }
        }
        monitor.start(queue: pathMonitorQueue)
        pathMonitor = monitor
    }

    private func cancelPendingNetRetries() {
        pendingNetRetry1?.cancel()
        pendingNetRetry1 = nil
        pendingNetRetry2?.cancel()
        pendingNetRetry2 = nil
    }

    private func scheduleNetworkReconnect() {
        DispatchQueue.main.async { [weak self] in
            guard let self, BoardConfig.isConfigured() else { return }
            self.cancelPendingNetRetries()
            if NotifyWatchManager.shared.isRunning {
                NotifyWatchManager.shared.triggerReconnect()
            }

            let r1 = DispatchWorkItem { [weak self] in
                self?.triggerWebReconnect()
            }
            let r2 = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if !self.webReady {
                    self.triggerWebReconnect()
                } else if NotifyWatchManager.shared.appInForeground && self.isTrustedWebUrl() {
                    self.webView.evaluateJavaScript(
                        "window.__agyOnNetworkChange && window.__agyOnNetworkChange();",
                        completionHandler: nil
                    )
                }
            }
            self.pendingNetRetry1 = r1
            self.pendingNetRetry2 = r2
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: r1)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.0, execute: r2)
        }
    }

    private func triggerWebReconnect() {
        guard isViewLoaded, BoardConfig.isConfigured() else { return }
        if !webReady || !isTrustedWebUrl() {
            loadConfiguredBoard()
        } else if NotifyWatchManager.shared.appInForeground {
            webView.evaluateJavaScript(
                "window.__agyOnNetworkChange && window.__agyOnNetworkChange();",
                completionHandler: nil
            )
        }
    }

    // MARK: - Scene Lifecycle

    func onAppDidBecomeActive() {
        NotifyWatchManager.shared.appInForeground = true
        NotifyWatchManager.shared.userStoppedExplicitly = false
        NotifyWatchManager.shared.onEnterForeground()
        NotifyWatchManager.shared.clearAllAlertNotifications()
        NotifyWatchManager.shared.refreshAuthorizationStatus { [weak self] _ in
            self?.pushNativeStatusToWeb()
        }

        if hasBeenBackgrounded && BoardConfig.isConfigured() {
            hasBeenBackgrounded = false
            if !webReady || !isTrustedWebUrl() {
                loadConfiguredBoard()
            } else {
                webView.evaluateJavaScript("window.__agyOnResume && window.__agyOnResume();", completionHandler: nil)
            }
        }
    }

    func onAppWillResignActive() {
        NotifyWatchManager.shared.appInForeground = false
    }

    func onAppDidEnterBackground() {
        NotifyWatchManager.shared.appInForeground = false
        hasBeenBackgrounded = true
        NotifyWatchManager.shared.onEnterBackground()
    }

    // MARK: - Utilities

    private static func isValidUUID(_ value: String) -> Bool {
        guard let regex = uuidRegex else { return false }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return regex.firstMatch(in: value, options: [], range: range) != nil
    }

    private static func encodeURIComponent(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
