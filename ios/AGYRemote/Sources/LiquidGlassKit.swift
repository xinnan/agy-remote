import UIKit

enum LiquidGlassPalette {
    static let accentTeal = UIColor { trait in
        if trait.userInterfaceStyle == .dark {
            return UIColor(red: 20.0 / 255.0, green: 184.0 / 255.0, blue: 166.0 / 255.0, alpha: 1.0)
        }
        return UIColor(red: 15.0 / 255.0, green: 118.0 / 255.0, blue: 110.0 / 255.0, alpha: 1.0)
    }

    static let errorRed = UIColor { trait in
        if trait.userInterfaceStyle == .dark {
            return UIColor(red: 248.0 / 255.0, green: 113.0 / 255.0, blue: 113.0 / 255.0, alpha: 1.0)
        }
        return UIColor(red: 220.0 / 255.0, green: 38.0 / 255.0, blue: 38.0 / 255.0, alpha: 1.0)
    }

    static let warningAmber = UIColor { trait in
        if trait.userInterfaceStyle == .dark {
            return UIColor(red: 251.0 / 255.0, green: 191.0 / 255.0, blue: 36.0 / 255.0, alpha: 1.0)
        }
        return UIColor(red: 217.0 / 255.0, green: 119.0 / 255.0, blue: 6.0 / 255.0, alpha: 1.0)
    }
}

/// Subtle ambient luminous gradient layer placed behind Liquid Glass surfaces so
/// `UIGlassEffect` has rich color depth and specular highlights to refract.
final class AmbientBackdropView: UIView {
    enum Mood {
        case teal
        case warning
    }

    private let baseGradient = CAGradientLayer()
    private let topOrb = CAGradientLayer()
    private let bottomOrb = CAGradientLayer()
    private var mood: Mood = .teal

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false

        baseGradient.startPoint = CGPoint(x: 0.0, y: 0.0)
        baseGradient.endPoint = CGPoint(x: 1.0, y: 1.0)
        layer.addSublayer(baseGradient)

        topOrb.type = .radial
        topOrb.startPoint = CGPoint(x: 0.5, y: 0.5)
        topOrb.endPoint = CGPoint(x: 1.0, y: 1.0)
        layer.addSublayer(topOrb)

        bottomOrb.type = .radial
        bottomOrb.startPoint = CGPoint(x: 0.5, y: 0.5)
        bottomOrb.endPoint = CGPoint(x: 1.0, y: 1.0)
        layer.addSublayer(bottomOrb)

        updateColors()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: AmbientBackdropView, _) in
            self.updateColors()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setMood(_ mood: Mood) {
        self.mood = mood
        updateColors()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        baseGradient.frame = bounds
        let side = max(bounds.width, bounds.height) * 0.85
        topOrb.frame = CGRect(x: bounds.width * 0.18, y: -side * 0.25, width: side, height: side)
        bottomOrb.frame = CGRect(x: -side * 0.30, y: bounds.height * 0.45, width: side, height: side)
        CATransaction.commit()
    }

    private func updateColors() {
        let isDark = traitCollection.userInterfaceStyle == .dark
        if isDark {
            baseGradient.colors = [
                UIColor(red: 7.0 / 255.0, green: 14.0 / 255.0, blue: 20.0 / 255.0, alpha: 1.0).cgColor,
                UIColor(red: 12.0 / 255.0, green: 19.0 / 255.0, blue: 27.0 / 255.0, alpha: 1.0).cgColor,
                UIColor(red: 8.0 / 255.0, green: 12.0 / 255.0, blue: 18.0 / 255.0, alpha: 1.0).cgColor
            ]
            if mood == .warning {
                topOrb.colors = [
                    UIColor(red: 245.0 / 255.0, green: 158.0 / 255.0, blue: 11.0 / 255.0, alpha: 0.28).cgColor,
                    UIColor.clear.cgColor
                ]
            } else {
                topOrb.colors = [
                    UIColor(red: 20.0 / 255.0, green: 184.0 / 255.0, blue: 166.0 / 255.0, alpha: 0.32).cgColor,
                    UIColor.clear.cgColor
                ]
            }
            bottomOrb.colors = [
                UIColor(red: 14.0 / 255.0, green: 165.0 / 255.0, blue: 233.0 / 255.0, alpha: 0.24).cgColor,
                UIColor.clear.cgColor
            ]
        } else {
            baseGradient.colors = [
                UIColor(red: 236.0 / 255.0, green: 248.0 / 255.0, blue: 246.0 / 255.0, alpha: 1.0).cgColor,
                UIColor(red: 244.0 / 255.0, green: 248.0 / 255.0, blue: 252.0 / 255.0, alpha: 1.0).cgColor,
                UIColor(red: 237.0 / 255.0, green: 243.0 / 255.0, blue: 249.0 / 255.0, alpha: 1.0).cgColor
            ]
            if mood == .warning {
                topOrb.colors = [
                    UIColor(red: 251.0 / 255.0, green: 191.0 / 255.0, blue: 36.0 / 255.0, alpha: 0.30).cgColor,
                    UIColor.clear.cgColor
                ]
            } else {
                topOrb.colors = [
                    UIColor(red: 45.0 / 255.0, green: 212.0 / 255.0, blue: 191.0 / 255.0, alpha: 0.34).cgColor,
                    UIColor.clear.cgColor
                ]
            }
            bottomOrb.colors = [
                UIColor(red: 56.0 / 255.0, green: 189.0 / 255.0, blue: 248.0 / 255.0, alpha: 0.26).cgColor,
                UIColor.clear.cgColor
            ]
        }
    }
}

enum LiquidGlassFactory {
    static func makeGlassView(
        style: UIGlassEffect.Style = .regular,
        interactive: Bool = false,
        tintColor: UIColor? = nil,
        cornerRadius: CGFloat = 24
    ) -> UIVisualEffectView {
        let effect = UIGlassEffect(style: style)
        effect.isInteractive = interactive
        effect.tintColor = tintColor
        let view = UIVisualEffectView(effect: effect)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.cornerConfiguration = .uniformCorners(radius: .fixed(cornerRadius))
        return view
    }

    static func makeGlassCapsule(
        style: UIGlassEffect.Style = .regular,
        interactive: Bool = false,
        tintColor: UIColor? = nil
    ) -> UIVisualEffectView {
        let effect = UIGlassEffect(style: style)
        effect.isInteractive = interactive
        effect.tintColor = tintColor
        let view = UIVisualEffectView(effect: effect)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.cornerConfiguration = .capsule()
        return view
    }

    static func makeGlassContainer(spacing: CGFloat = 12) -> UIVisualEffectView {
        let containerEffect = UIGlassContainerEffect()
        containerEffect.spacing = spacing
        let view = UIVisualEffectView(effect: containerEffect)
        view.translatesAutoresizingMaskIntoConstraints = false
        return view
    }

    static func makePrimaryGlassConfiguration(title: String, systemImage: String? = nil) -> UIButton.Configuration {
        var config = UIButton.Configuration.prominentGlass()
        config.title = title
        config.baseBackgroundColor = LiquidGlassPalette.accentTeal
        config.baseForegroundColor = .white
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 13, leading: 18, bottom: 13, trailing: 18)
        if let systemImage {
            config.image = UIImage(systemName: systemImage)
            config.imagePadding = 8
        }
        return config
    }

    static func makeSecondaryGlassConfiguration(title: String, systemImage: String? = nil) -> UIButton.Configuration {
        var config = UIButton.Configuration.glass()
        config.title = title
        config.cornerStyle = .capsule
        config.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
        if let systemImage {
            config.image = UIImage(systemName: systemImage)
            config.imagePadding = 7
        }
        return config
    }
}

/// Native iOS 27 Liquid Glass welcome & offline screen rendered over an ambient backdrop.
final class GlassStatusOverlayView: UIView {
    enum Mode {
        case welcome
        case offline(origin: String, reason: String)
    }

    var onPrimaryAction: (() -> Void)?
    var onSecondaryAction: (() -> Void)?

    private let backdropView = AmbientBackdropView()
    private let cardView = LiquidGlassFactory.makeGlassView(style: .regular, interactive: false, cornerRadius: 30)
    private let iconBadge = LiquidGlassFactory.makeGlassCapsule(style: .clear, interactive: true)
    private let iconImageView = UIImageView()
    private let titleLabel = UILabel()
    private let originBadge = LiquidGlassFactory.makeGlassCapsule(style: .clear, interactive: false)
    private let originLabel = UILabel()
    private let messageLabel = UILabel()
    private let buttonContainer = LiquidGlassFactory.makeGlassContainer(spacing: 10)
    private let primaryButton = UIButton(type: .system)
    private let secondaryButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        backdropView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(backdropView)
        addSubview(cardView)

        NSLayoutConstraint.activate([
            backdropView.topAnchor.constraint(equalTo: topAnchor),
            backdropView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backdropView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backdropView.bottomAnchor.constraint(equalTo: bottomAnchor),

            cardView.centerXAnchor.constraint(equalTo: centerXAnchor),
            cardView.centerYAnchor.constraint(equalTo: centerYAnchor),
            cardView.leadingAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.leadingAnchor, constant: 24),
            cardView.trailingAnchor.constraint(lessThanOrEqualTo: safeAreaLayoutGuide.trailingAnchor, constant: -24),
            cardView.widthAnchor.constraint(lessThanOrEqualToConstant: 380)
        ])

        let preferredWidth = cardView.widthAnchor.constraint(equalTo: safeAreaLayoutGuide.widthAnchor, constant: -48)
        preferredWidth.priority = .defaultHigh
        preferredWidth.isActive = true

        // Icon badge
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        iconImageView.contentMode = .scaleAspectFit
        iconBadge.contentView.addSubview(iconImageView)
        NSLayoutConstraint.activate([
            iconBadge.widthAnchor.constraint(equalToConstant: 64),
            iconBadge.heightAnchor.constraint(equalToConstant: 64),
            iconImageView.centerXAnchor.constraint(equalTo: iconBadge.contentView.centerXAnchor),
            iconImageView.centerYAnchor.constraint(equalTo: iconBadge.contentView.centerYAnchor),
            iconImageView.widthAnchor.constraint(equalToConstant: 28),
            iconImageView.heightAnchor.constraint(equalToConstant: 28)
        ])

        titleLabel.font = .systemFont(ofSize: 21, weight: .bold)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        originLabel.translatesAutoresizingMaskIntoConstraints = false
        originLabel.font = .monospacedSystemFont(ofSize: 12.5, weight: .medium)
        originLabel.textColor = .label
        originLabel.textAlignment = .center
        originLabel.lineBreakMode = .byTruncatingMiddle
        originBadge.contentView.addSubview(originLabel)
        NSLayoutConstraint.activate([
            originLabel.topAnchor.constraint(equalTo: originBadge.contentView.topAnchor, constant: 6),
            originLabel.bottomAnchor.constraint(equalTo: originBadge.contentView.bottomAnchor, constant: -6),
            originLabel.leadingAnchor.constraint(equalTo: originBadge.contentView.leadingAnchor, constant: 12),
            originLabel.trailingAnchor.constraint(equalTo: originBadge.contentView.trailingAnchor, constant: -12)
        ])

        messageLabel.font = .systemFont(ofSize: 13.5, weight: .regular)
        messageLabel.textColor = .secondaryLabel
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0

        primaryButton.addTarget(self, action: #selector(handlePrimary), for: .touchUpInside)
        secondaryButton.addTarget(self, action: #selector(handleSecondary), for: .touchUpInside)

        let buttonStack = UIStackView(arrangedSubviews: [primaryButton, secondaryButton])
        buttonStack.translatesAutoresizingMaskIntoConstraints = false
        buttonStack.axis = .vertical
        buttonStack.spacing = 10
        buttonContainer.contentView.addSubview(buttonStack)
        NSLayoutConstraint.activate([
            buttonStack.topAnchor.constraint(equalTo: buttonContainer.contentView.topAnchor),
            buttonStack.leadingAnchor.constraint(equalTo: buttonContainer.contentView.leadingAnchor),
            buttonStack.trailingAnchor.constraint(equalTo: buttonContainer.contentView.trailingAnchor),
            buttonStack.bottomAnchor.constraint(equalTo: buttonContainer.contentView.bottomAnchor)
        ])

        let cardStack = UIStackView(arrangedSubviews: [
            iconBadge,
            titleLabel,
            originBadge,
            messageLabel,
            buttonContainer
        ])
        cardStack.translatesAutoresizingMaskIntoConstraints = false
        cardStack.axis = .vertical
        cardStack.alignment = .center
        cardStack.spacing = 12
        cardStack.setCustomSpacing(18, after: messageLabel)

        cardView.contentView.addSubview(cardStack)
        NSLayoutConstraint.activate([
            cardStack.topAnchor.constraint(equalTo: cardView.contentView.topAnchor, constant: 28),
            cardStack.leadingAnchor.constraint(equalTo: cardView.contentView.leadingAnchor, constant: 22),
            cardStack.trailingAnchor.constraint(equalTo: cardView.contentView.trailingAnchor, constant: -22),
            cardStack.bottomAnchor.constraint(equalTo: cardView.contentView.bottomAnchor, constant: -24),
            buttonContainer.widthAnchor.constraint(equalTo: cardStack.widthAnchor)
        ])
    }

    func configure(mode: Mode) {
        switch mode {
        case .welcome:
            backdropView.setMood(.teal)
            let symbolConfig = UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
            iconImageView.image = UIImage(systemName: "dot.radiowaves.left.and.right", withConfiguration: symbolConfig)
            iconImageView.tintColor = LiquidGlassPalette.accentTeal
            let badgeEffect = UIGlassEffect(style: .clear)
            badgeEffect.isInteractive = true
            badgeEffect.tintColor = LiquidGlassPalette.accentTeal.withAlphaComponent(0.18)
            iconBadge.effect = badgeEffect

            titleLabel.text = "欢迎使用 AGY Remote"
            originBadge.isHidden = true
            messageLabel.text = "通过你的个人内网组网（EasyTier / Tailscale / WireGuard / 局域网）远程查看并控制桌面端 Antigravity 会话。"
            primaryButton.configuration = LiquidGlassFactory.makePrimaryGlassConfiguration(
                title: "配置电脑端服务器",
                systemImage: "server.rack"
            )
            secondaryButton.isHidden = true

        case let .offline(origin, reason):
            backdropView.setMood(.warning)
            let symbolConfig = UIImage.SymbolConfiguration(pointSize: 26, weight: .semibold)
            iconImageView.image = UIImage(systemName: "wifi.exclamationmark", withConfiguration: symbolConfig)
            iconImageView.tintColor = LiquidGlassPalette.warningAmber
            let badgeEffect = UIGlassEffect(style: .clear)
            badgeEffect.isInteractive = true
            badgeEffect.tintColor = LiquidGlassPalette.warningAmber.withAlphaComponent(0.18)
            iconBadge.effect = badgeEffect

            titleLabel.text = "暂未连上 AGY Remote"
            originLabel.text = origin
            originBadge.isHidden = origin.isEmpty
            messageLabel.text = "请确认内网组网已连接，且桌面端 Antigravity 正在运行。\n(\(reason))"
            primaryButton.configuration = LiquidGlassFactory.makePrimaryGlassConfiguration(
                title: "重新连接",
                systemImage: "arrow.clockwise"
            )
            secondaryButton.configuration = LiquidGlassFactory.makeSecondaryGlassConfiguration(
                title: "修改服务器地址",
                systemImage: "gearshape"
            )
            secondaryButton.isHidden = false
        }
    }

    func animateAppear() {
        alpha = 0
        cardView.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        UIView.animate(
            withDuration: 0.38,
            delay: 0,
            usingSpringWithDamping: 0.84,
            initialSpringVelocity: 0.3,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.alpha = 1
            self.cardView.transform = .identity
        }
    }

    @objc private func handlePrimary() {
        onPrimaryAction?()
    }

    @objc private func handleSecondary() {
        onSecondaryAction?()
    }
}
