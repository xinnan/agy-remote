import UIKit

final class ServerConfigViewController: UIViewController, UITextFieldDelegate {
    private let requiredConfig: Bool
    private let prefill: BoardConfig.ParsedPairing?
    private let onSaved: (_ name: String, _ origin: String, _ token: String) -> Void
    private let onLiquidGlassChanged: ((Bool) -> Void)?

    private let backdropView = AmbientBackdropView()
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    private let quickGlassContainer = LiquidGlassFactory.makeGlassContainer(spacing: 10)
    private let pasteButton = UIButton(type: .system)
    private let savedButton = UIButton(type: .system)

    private let originField = UITextField()
    private let tokenField = UITextField()
    private let nameField = UITextField()
    private let liquidGlassSwitch = UISwitch()
    private let statusLabel = UILabel()

    private let actionsGlassContainer = LiquidGlassFactory.makeGlassContainer(spacing: 10)
    private let testButton = UIButton(type: .system)
    private let saveOnlyButton = UIButton(type: .system)

    private var isTesting = false
    private var activeTestTask: URLSessionDataTask?

    init(
        required: Bool,
        prefill: BoardConfig.ParsedPairing?,
        onSaved: @escaping (_ name: String, _ origin: String, _ token: String) -> Void,
        onLiquidGlassChanged: ((Bool) -> Void)? = nil
    ) {
        self.requiredConfig = required
        self.prefill = prefill
        self.onSaved = onSaved
        self.onLiquidGlassChanged = onLiquidGlassChanged
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        activeTestTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "连接电脑端 AGY Remote"
        view.backgroundColor = .clear
        isModalInPresentation = requiredConfig

        if !requiredConfig {
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                title: "取消",
                style: .plain,
                target: self,
                action: #selector(handleCancel)
            )
        }

        setupLayout()
        populateInitialValues()
        refreshSavedButton()
        observeKeyboard()

        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: ServerConfigViewController, _) in
            self.updateFieldAppearance()
        }

        let dismissTap = UITapGestureRecognizer(target: self, action: #selector(dismissKeyboard))
        dismissTap.cancelsTouchesInView = false
        view.addGestureRecognizer(dismissTap)
    }

    // MARK: - UI Setup (iOS 27 Liquid Glass)

    private func setupLayout() {
        backdropView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(backdropView)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        scrollView.backgroundColor = .clear
        view.addSubview(scrollView)

        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.alignment = .fill
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            backdropView.topAnchor.constraint(equalTo: view.topAnchor),
            backdropView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backdropView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            backdropView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 14),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.leadingAnchor, constant: 18),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.frameLayoutGuide.trailingAnchor, constant: -18),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -28)
        ])

        let tipLabel = UILabel()
        tipLabel.text = "请输入电脑端组网 IP 与端口（如 10.x.x.x:4090），或点击下方直接导入桌面端安装脚本生成的配对串。"
        tipLabel.font = .systemFont(ofSize: 13)
        tipLabel.textColor = .secondaryLabel
        tipLabel.numberOfLines = 0
        contentStack.addArrangedSubview(tipLabel)

        // Quick action glass cluster
        pasteButton.configuration = LiquidGlassFactory.makeSecondaryGlassConfiguration(
            title: "粘贴配对串",
            systemImage: "doc.on.clipboard"
        )
        pasteButton.addTarget(self, action: #selector(handlePastePairing), for: .touchUpInside)

        savedButton.configuration = LiquidGlassFactory.makeSecondaryGlassConfiguration(
            title: "已保存 (0)",
            systemImage: "desktopcomputer"
        )
        savedButton.addTarget(self, action: #selector(handleOpenSavedProfiles), for: .touchUpInside)

        let quickRow = UIStackView(arrangedSubviews: [pasteButton, savedButton])
        quickRow.translatesAutoresizingMaskIntoConstraints = false
        quickRow.axis = .horizontal
        quickRow.spacing = 10
        quickRow.distribution = .fillEqually
        quickGlassContainer.contentView.addSubview(quickRow)
        NSLayoutConstraint.activate([
            quickRow.topAnchor.constraint(equalTo: quickGlassContainer.contentView.topAnchor),
            quickRow.leadingAnchor.constraint(equalTo: quickGlassContainer.contentView.leadingAnchor),
            quickRow.trailingAnchor.constraint(equalTo: quickGlassContainer.contentView.trailingAnchor),
            quickRow.bottomAnchor.constraint(equalTo: quickGlassContainer.contentView.bottomAnchor)
        ])
        contentStack.addArrangedSubview(quickGlassContainer)

        // Form Liquid Glass Card
        let formCard = LiquidGlassFactory.makeGlassView(style: .regular, interactive: false, cornerRadius: 24)
        let formStack = UIStackView()
        formStack.translatesAutoresizingMaskIntoConstraints = false
        formStack.axis = .vertical
        formStack.spacing = 14
        formCard.contentView.addSubview(formStack)
        NSLayoutConstraint.activate([
            formStack.topAnchor.constraint(equalTo: formCard.contentView.topAnchor, constant: 18),
            formStack.leadingAnchor.constraint(equalTo: formCard.contentView.leadingAnchor, constant: 16),
            formStack.trailingAnchor.constraint(equalTo: formCard.contentView.trailingAnchor, constant: -16),
            formStack.bottomAnchor.constraint(equalTo: formCard.contentView.bottomAnchor, constant: -18)
        ])

        configureTextField(
            originField,
            placeholder: "例如 http://10.0.0.2:4090",
            keyboardType: .URL,
            returnKeyType: .next,
            autocapitalization: .none
        )
        formStack.addArrangedSubview(makeFieldGroup(title: "服务器地址（必填）", field: originField))

        configureTextField(
            tokenField,
            placeholder: "BOARD_ACCESS_TOKEN",
            keyboardType: .asciiCapable,
            returnKeyType: .next,
            autocapitalization: .none
        )
        formStack.addArrangedSubview(makeFieldGroup(title: "访问口令 Token（免密模式可留空）", field: tokenField))

        configureTextField(
            nameField,
            placeholder: "例如 公司电脑 / 家里 Mac",
            keyboardType: .default,
            returnKeyType: .done,
            autocapitalization: .sentences
        )
        formStack.addArrangedSubview(makeFieldGroup(title: "电脑备注名（可选）", field: nameField))

        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.textColor = LiquidGlassPalette.errorRed
        statusLabel.numberOfLines = 0
        statusLabel.isHidden = true
        formStack.addArrangedSubview(statusLabel)

        contentStack.addArrangedSubview(formCard)

        // Appearance Liquid Glass Card
        let appearanceCard = LiquidGlassFactory.makeGlassView(style: .regular, interactive: false, cornerRadius: 22)
        let appearanceRow = UIStackView()
        appearanceRow.translatesAutoresizingMaskIntoConstraints = false
        appearanceRow.axis = .horizontal
        appearanceRow.alignment = .center
        appearanceRow.spacing = 12

        let appearanceTextStack = UIStackView()
        appearanceTextStack.axis = .vertical
        appearanceTextStack.spacing = 2

        let appearanceTitle = UILabel()
        appearanceTitle.text = "液态玻璃界面（Liquid Glass）"
        appearanceTitle.font = .systemFont(ofSize: 14.5, weight: .semibold)
        appearanceTitle.textColor = .label

        let appearanceSub = UILabel()
        appearanceSub.text = "为会话列表、顶栏、输入框与弹窗启用通透玻璃质感"
        appearanceSub.font = .systemFont(ofSize: 12)
        appearanceSub.textColor = .secondaryLabel
        appearanceSub.numberOfLines = 0

        appearanceTextStack.addArrangedSubview(appearanceTitle)
        appearanceTextStack.addArrangedSubview(appearanceSub)

        liquidGlassSwitch.onTintColor = LiquidGlassPalette.accentTeal
        liquidGlassSwitch.isOn = BoardConfig.isLiquidGlassEnabled()
        liquidGlassSwitch.addTarget(self, action: #selector(handleLiquidGlassToggle), for: .valueChanged)

        appearanceRow.addArrangedSubview(appearanceTextStack)
        appearanceRow.addArrangedSubview(liquidGlassSwitch)
        appearanceCard.contentView.addSubview(appearanceRow)
        NSLayoutConstraint.activate([
            appearanceRow.topAnchor.constraint(equalTo: appearanceCard.contentView.topAnchor, constant: 14),
            appearanceRow.leadingAnchor.constraint(equalTo: appearanceCard.contentView.leadingAnchor, constant: 16),
            appearanceRow.trailingAnchor.constraint(equalTo: appearanceCard.contentView.trailingAnchor, constant: -16),
            appearanceRow.bottomAnchor.constraint(equalTo: appearanceCard.contentView.bottomAnchor, constant: -14)
        ])
        contentStack.addArrangedSubview(appearanceCard)

        // Bottom actions glass cluster
        testButton.configuration = LiquidGlassFactory.makePrimaryGlassConfiguration(
            title: "测试并连接",
            systemImage: "antenna.radiowaves.left.and.right"
        )
        testButton.addTarget(self, action: #selector(handleTestAndConnect), for: .touchUpInside)

        saveOnlyButton.configuration = LiquidGlassFactory.makeSecondaryGlassConfiguration(
            title: "仅保存",
            systemImage: "square.and.arrow.down"
        )
        saveOnlyButton.addTarget(self, action: #selector(handleSaveOnly), for: .touchUpInside)

        let actionsStack = UIStackView(arrangedSubviews: [testButton, saveOnlyButton])
        actionsStack.translatesAutoresizingMaskIntoConstraints = false
        actionsStack.axis = .vertical
        actionsStack.spacing = 10
        actionsGlassContainer.contentView.addSubview(actionsStack)
        NSLayoutConstraint.activate([
            actionsStack.topAnchor.constraint(equalTo: actionsGlassContainer.contentView.topAnchor),
            actionsStack.leadingAnchor.constraint(equalTo: actionsGlassContainer.contentView.leadingAnchor),
            actionsStack.trailingAnchor.constraint(equalTo: actionsGlassContainer.contentView.trailingAnchor),
            actionsStack.bottomAnchor.constraint(equalTo: actionsGlassContainer.contentView.bottomAnchor)
        ])
        contentStack.addArrangedSubview(actionsGlassContainer)

        updateFieldAppearance()
    }

    private func makeFieldGroup(title: String, field: UITextField) -> UIStackView {
        let lbl = UILabel()
        lbl.text = title
        lbl.font = .systemFont(ofSize: 12.5, weight: .semibold)
        lbl.textColor = .secondaryLabel

        let group = UIStackView(arrangedSubviews: [lbl, field])
        group.axis = .vertical
        group.spacing = 6
        return group
    }

    private func configureTextField(
        _ field: UITextField,
        placeholder: String,
        keyboardType: UIKeyboardType,
        returnKeyType: UIReturnKeyType,
        autocapitalization: UITextAutocapitalizationType
    ) {
        field.placeholder = placeholder
        field.keyboardType = keyboardType
        field.returnKeyType = returnKeyType
        field.autocapitalizationType = autocapitalization
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.clearButtonMode = .whileEditing
        field.font = .systemFont(ofSize: 15)
        field.textColor = .label
        field.cornerConfiguration = .uniformCorners(radius: .fixed(14))
        field.layer.borderWidth = 0.75
        field.leftView = UIView(frame: CGRect(x: 0, y: 0, width: 12, height: 1))
        field.leftViewMode = .always
        field.delegate = self
        field.heightAnchor.constraint(equalToConstant: 44).isActive = true
    }

    private func updateFieldAppearance() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        let bgColor = isDark
            ? UIColor.white.withAlphaComponent(0.08)
            : UIColor.white.withAlphaComponent(0.55)
        let borderColor = isDark
            ? UIColor.white.withAlphaComponent(0.16).cgColor
            : UIColor.black.withAlphaComponent(0.08).cgColor

        for field in [originField, tokenField, nameField] {
            field.backgroundColor = bgColor
            field.layer.borderColor = borderColor
        }
    }

    private func populateInitialValues() {
        if let prefill {
            originField.text = prefill.origin
            tokenField.text = prefill.token
            nameField.text = prefill.name
        } else if BoardConfig.isConfigured() {
            originField.text = BoardConfig.getOrigin()
            tokenField.text = BoardConfig.getToken()
            nameField.text = BoardConfig.getName()
        }
    }

    private func refreshSavedButton() {
        let profiles = BoardConfig.getSavedProfiles()
        var cfg = savedButton.configuration ?? LiquidGlassFactory.makeSecondaryGlassConfiguration(
            title: "已保存 (\(profiles.count))",
            systemImage: "desktopcomputer"
        )
        cfg.title = "已保存 (\(profiles.count))"
        savedButton.configuration = cfg
        savedButton.isEnabled = !profiles.isEmpty
    }

    private func setTestingState(_ testing: Bool) {
        isTesting = testing
        var cfg = testButton.configuration ?? LiquidGlassFactory.makePrimaryGlassConfiguration(title: "测试并连接")
        cfg.title = testing ? "检测中…" : "测试并连接"
        cfg.image = testing ? nil : UIImage(systemName: "antenna.radiowaves.left.and.right")
        cfg.showsActivityIndicator = testing
        testButton.configuration = cfg
        testButton.isEnabled = !testing
        saveOnlyButton.isEnabled = !testing
        pasteButton.isEnabled = !testing
        savedButton.isEnabled = !testing && !BoardConfig.getSavedProfiles().isEmpty
    }

    private func showStatus(_ text: String, isError: Bool) {
        statusLabel.text = text
        statusLabel.textColor = isError ? LiquidGlassPalette.errorRed : LiquidGlassPalette.accentTeal
        statusLabel.isHidden = false
    }

    // MARK: - Actions

    @objc private func dismissKeyboard() {
        view.endEditing(true)
    }

    @objc private func handleCancel() {
        activeTestTask?.cancel()
        dismiss(animated: true)
    }

    @objc private func handleLiquidGlassToggle() {
        let enabled = liquidGlassSwitch.isOn
        BoardConfig.setLiquidGlassEnabled(enabled)
        onLiquidGlassChanged?(enabled)
    }

    @objc private func handlePastePairing() {
        let clipText = (UIPasteboard.general.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if clipText.isEmpty {
            ToastPresenter.show("剪贴板为空", in: self)
            return
        }
        guard let parsed = BoardConfig.parsePairingString(clipText), !parsed.origin.isEmpty else {
            ToastPresenter.show("剪贴板未识别到有效的服务器地址或配对串", in: self)
            return
        }
        originField.text = parsed.origin
        if !parsed.token.isEmpty {
            tokenField.text = parsed.token
        }
        if !parsed.name.isEmpty {
            nameField.text = parsed.name
        }
        statusLabel.isHidden = true
        ToastPresenter.show("已解析配对信息，点击连接测试", in: self)
    }

    @objc private func handleOpenSavedProfiles() {
        let profiles = BoardConfig.getSavedProfiles()
        guard !profiles.isEmpty else {
            ToastPresenter.show("暂无已保存的电脑节点", in: self)
            return
        }

        let sheet = UIAlertController(title: "选择已保存的电脑", message: nil, preferredStyle: .actionSheet)
        for profile in profiles {
            sheet.addAction(UIAlertAction(title: profile.displayLabel(), style: .default) { [weak self] _ in
                guard let self else { return }
                self.originField.text = profile.origin
                self.tokenField.text = profile.token
                self.nameField.text = profile.name
                self.statusLabel.isHidden = true
            })
        }
        sheet.addAction(UIAlertAction(title: "删除某一项", style: .destructive) { [weak self] _ in
            self?.presentDeleteProfileSheet(profiles: profiles)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))

        if let popover = sheet.popoverPresentationController {
            popover.sourceView = savedButton
            popover.sourceRect = savedButton.bounds
        }
        present(sheet, animated: true)
    }

    private func presentDeleteProfileSheet(profiles: [BoardConfig.ServerProfile]) {
        let sheet = UIAlertController(title: "点击要移除的节点", message: nil, preferredStyle: .actionSheet)
        for profile in profiles {
            sheet.addAction(UIAlertAction(title: profile.displayLabel(), style: .destructive) { [weak self] _ in
                BoardConfig.removeProfile(origin: profile.origin)
                self?.refreshSavedButton()
                ToastPresenter.show("已移除", in: self)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))

        if let popover = sheet.popoverPresentationController {
            popover.sourceView = savedButton
            popover.sourceRect = savedButton.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func handleSaveOnly() {
        view.endEditing(true)
        let norm = BoardConfig.normalizeOrigin(originField.text)
        if norm.isEmpty {
            showStatus("请输入有效的服务器地址（例如 http://10.x.x.x:4090）", isError: true)
            return
        }
        let name = (nameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let token = (tokenField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        dismiss(animated: true) { [onSaved] in
            onSaved(name, norm, token)
        }
    }

    @objc private func handleTestAndConnect() {
        guard !isTesting else { return }
        view.endEditing(true)

        let norm = BoardConfig.normalizeOrigin(originField.text)
        if norm.isEmpty {
            showStatus("请输入有效的服务器地址（例如 http://10.x.x.x:4090）", isError: true)
            return
        }
        let token = (tokenField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let name = (nameField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        setTestingState(true)
        showStatus("正在连接 \(norm) …", isError: false)

        verifyServerConnection(origin: norm, token: token) { [weak self] errorMsg in
            DispatchQueue.main.async {
                guard let self else { return }
                self.setTestingState(false)
                if let errorMsg {
                    self.showStatus(errorMsg, isError: true)
                } else {
                    self.dismiss(animated: true) { [onSaved = self.onSaved] in
                        onSaved(name, norm, token)
                        ToastPresenter.show("已连接到 \(norm)")
                    }
                }
            }
        }
    }

    // MARK: - Server Verification (matches Android MainActivity.verifyServerConnection)

    private func verifyServerConnection(origin: String, token: String, completion: @escaping (String?) -> Void) {
        guard let healthURL = URL(string: "\(origin)/api/health") else {
            completion("无效的服务器地址")
            return
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 15
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: cfg)

        var healthReq = URLRequest(url: healthURL)
        healthReq.httpMethod = "GET"

        activeTestTask?.cancel()
        let healthTask = session.dataTask(with: healthReq) { [weak self] data, response, error in
            if let error {
                session.finishTasksAndInvalidate()
                if (error as NSError).code == NSURLErrorCancelled { return }
                completion("无法连接到 \(origin)，请确认内网组网已连通且电脑端服务已启动 (\(error.localizedDescription))")
                return
            }
            guard let http = response as? HTTPURLResponse else {
                session.finishTasksAndInvalidate()
                completion("无法连接到 \(origin)")
                return
            }
            guard http.statusCode == 200 else {
                session.finishTasksAndInvalidate()
                completion("服务返回异常状态 (HTTP \(http.statusCode))")
                return
            }
            guard let data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  ((obj["ok"] as? Bool) ?? ((obj["ok"] as? NSNumber)?.boolValue ?? false)) else {
                session.finishTasksAndInvalidate()
                completion("目标服务不是有效的 AGY Remote 实例")
                return
            }

            let authRequired = (obj["auth_required"] as? Bool) ?? ((obj["auth_required"] as? NSNumber)?.boolValue ?? false)
            if !authRequired {
                session.finishTasksAndInvalidate()
                completion(nil)
                return
            }
            if token.isEmpty {
                session.finishTasksAndInvalidate()
                completion("该电脑已开启访问口令保护，请填写 Access Token")
                return
            }

            guard let loginURL = URL(string: "\(origin)/api/auth/login"),
                  let payloadData = try? JSONSerialization.data(withJSONObject: ["token": token]) else {
                session.finishTasksAndInvalidate()
                completion("校验口令失败")
                return
            }

            var loginReq = URLRequest(url: loginURL)
            loginReq.httpMethod = "POST"
            loginReq.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            loginReq.httpBody = payloadData

            let loginTask = session.dataTask(with: loginReq) { _, loginResp, loginErr in
                defer { session.finishTasksAndInvalidate() }
                if let loginErr {
                    if (loginErr as NSError).code == NSURLErrorCancelled { return }
                    completion("校验口令失败：\(loginErr.localizedDescription)")
                    return
                }
                guard let loginHttp = loginResp as? HTTPURLResponse else {
                    completion("校验口令失败")
                    return
                }
                if loginHttp.statusCode == 200 {
                    completion(nil)
                } else if loginHttp.statusCode == 401 {
                    completion("访问口令不正确，请核对电脑端 BOARD_ACCESS_TOKEN")
                } else {
                    completion("口令校验失败 (HTTP \(loginHttp.statusCode))")
                }
            }
            self?.activeTestTask = loginTask
            loginTask.resume()
        }

        activeTestTask = healthTask
        healthTask.resume()
    }

    // MARK: - UITextFieldDelegate

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if textField === originField {
            tokenField.becomeFirstResponder()
        } else if textField === tokenField {
            nameField.becomeFirstResponder()
        } else {
            textField.resignFirstResponder()
            handleTestAndConnect()
        }
        return true
    }

    // MARK: - Keyboard Scroll Insets

    private func observeKeyboard() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardNotification(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardHide(_:)),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
    }

    @objc private func handleKeyboardNotification(_ notification: Notification) {
        guard let endFrame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else {
            return
        }
        let converted = view.convert(endFrame, from: nil)
        let overlap = max(0, view.bounds.maxY - converted.minY)
        scrollView.contentInset.bottom = overlap
        scrollView.verticalScrollIndicatorInsets.bottom = overlap
    }

    @objc private func handleKeyboardHide(_ notification: Notification) {
        scrollView.contentInset.bottom = 0
        scrollView.verticalScrollIndicatorInsets.bottom = 0
    }
}
