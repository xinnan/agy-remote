import UIKit

final class ToastPresenter {
    private static weak var currentToast: UIView?

    static func show(_ message: String, in viewController: UIViewController? = nil, duration: TimeInterval = 2.2) {
        let showBlock = {
            guard let hostView = ToastPresenter.resolveHostView(from: viewController) else { return }

            ToastPresenter.currentToast?.removeFromSuperview()

            let glassToast = LiquidGlassFactory.makeGlassCapsule(style: .regular, interactive: false)
            glassToast.isUserInteractionEnabled = false
            glassToast.alpha = 0
            glassToast.transform = CGAffineTransform(translationX: 0, y: 12).scaledBy(x: 0.94, y: 0.94)

            let label = UILabel()
            label.translatesAutoresizingMaskIntoConstraints = false
            label.text = message
            label.textColor = .label
            label.font = .systemFont(ofSize: 13.5, weight: .semibold)
            label.numberOfLines = 3
            label.textAlignment = .center

            glassToast.contentView.addSubview(label)
            hostView.addSubview(glassToast)

            NSLayoutConstraint.activate([
                label.topAnchor.constraint(equalTo: glassToast.contentView.topAnchor, constant: 11),
                label.bottomAnchor.constraint(equalTo: glassToast.contentView.bottomAnchor, constant: -11),
                label.leadingAnchor.constraint(equalTo: glassToast.contentView.leadingAnchor, constant: 18),
                label.trailingAnchor.constraint(equalTo: glassToast.contentView.trailingAnchor, constant: -18),

                glassToast.centerXAnchor.constraint(equalTo: hostView.centerXAnchor),
                glassToast.leadingAnchor.constraint(greaterThanOrEqualTo: hostView.safeAreaLayoutGuide.leadingAnchor, constant: 24),
                glassToast.trailingAnchor.constraint(lessThanOrEqualTo: hostView.safeAreaLayoutGuide.trailingAnchor, constant: -24),
                glassToast.bottomAnchor.constraint(equalTo: hostView.safeAreaLayoutGuide.bottomAnchor, constant: -64)
            ])

            ToastPresenter.currentToast = glassToast
            UIView.animate(
                withDuration: 0.32,
                delay: 0,
                usingSpringWithDamping: 0.82,
                initialSpringVelocity: 0.4,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                glassToast.alpha = 1
                glassToast.transform = .identity
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
                guard ToastPresenter.currentToast === glassToast else { return }
                UIView.animate(withDuration: 0.24, animations: {
                    glassToast.alpha = 0
                    glassToast.transform = CGAffineTransform(translationX: 0, y: 8).scaledBy(x: 0.96, y: 0.96)
                }, completion: { _ in
                    glassToast.removeFromSuperview()
                    if ToastPresenter.currentToast === glassToast {
                        ToastPresenter.currentToast = nil
                    }
                })
            }
        }

        if Thread.isMainThread {
            showBlock()
        } else {
            DispatchQueue.main.async(execute: showBlock)
        }
    }

    private static func resolveHostView(from viewController: UIViewController?) -> UIView? {
        if let vc = viewController, vc.isViewLoaded, let window = vc.view.window {
            return window
        }
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        return activeScene?.windows.first(where: { $0.isKeyWindow }) ?? activeScene?.windows.first
    }
}
