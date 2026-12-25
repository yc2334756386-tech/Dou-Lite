import UIKit

@MainActor
@objc(DGSwiftToast)
public final class DGSwiftToast: NSObject {
    private static let visible = NSMapTable<UIWindow, UIVisualEffectView>(keyOptions: .weakMemory, valueOptions: .weakMemory)

    @objc(show:from:)
    public nonisolated static func show(_ message: String?, from host: UIViewController?) {
        guard let host, let message, !message.isEmpty else { return }
        DispatchQueue.main.async { present(message, from: host) }
    }

    private static func present(_ message: String, from host: UIViewController) {
        guard let surface = host.viewIfLoaded, let window = surface.window else { return }
        if let previous = visible.object(forKey: window) {
            previous.layer.removeAllAnimations()
            previous.removeFromSuperview()
        }

        let label = UILabel()
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .label
        label.text = message
        label.numberOfLines = 0
        label.textAlignment = .center

        let glass = DGSwiftMakeGlass(18)
        glass.isUserInteractionEnabled = false
        visible.setObject(glass, forKey: window)
        glass.contentView.addSubview(label)
        surface.addSubview(glass)

        let width = min(max(28, surface.bounds.width - 40), 360)
        let size = label.sizeThatFits(CGSize(width: width - 28, height: 150))
        let top = max(90, surface.safeAreaInsets.top + 76, DGSwiftFeedNotificationTop(host))
        glass.frame = CGRect(x: (surface.bounds.width - width) / 2, y: top, width: width, height: size.height + 28)
        label.frame = glass.bounds.insetBy(dx: 14, dy: 14)
        glass.alpha = 0
        UIView.animate(withDuration: 0.2) { glass.alpha = 1 }
        UIAccessibility.post(notification: .announcement, argument: message)

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { [weak window] in
            guard let window, visible.object(forKey: window) === glass else { return }
            UIView.animate(withDuration: 0.25, delay: 0, options: .beginFromCurrentState) {
                glass.alpha = 0
            } completion: { [weak window] _ in
                if let window, visible.object(forKey: window) === glass {
                    visible.removeObject(forKey: window)
                }
                glass.removeFromSuperview()
            }
        }
    }
}
