import ObjectiveC
import UIKit

@MainActor
@objc(DGSwiftAppearance)
public final class DGSwiftAppearance: NSObject {
    private static let lightKey = "douglass.appearance.light"
    private static let darkKey = "douglass.appearance.dark"
    private static let glassKey = "douglass.appearance.glass"
    private static let selectionKey = "douglass.appearance.selection"
    private static var surfaceAssociation: UInt8 = 0
    private static var glassAssociation: UInt8 = 0
    private static var updatePending = false

    @objc(levelForKey:fallback:)
    public static func level(for key: String, fallback: CGFloat) -> CGFloat {
        let value = UserDefaults.standard.object(forKey: key)
        let number: CGFloat
        switch value {
        case let value as NSNumber: number = CGFloat(value.doubleValue)
        case let value as String: number = CGFloat((value as NSString).doubleValue)
        case nil: number = fallback
        default: number = 0
        }
        return number.isFinite ? min(1, max(0, number)) : fallback
    }

    @objc public static func preferredStyle() -> UIUserInterfaceStyle {
        switch UserDefaults.standard.integer(forKey: "douglass.appearance") {
        case 1: return .light
        case 2: return .unspecified
        default: return .dark
        }
    }

    @objc(surfaceColorForCard:alpha:)
    public static func surfaceColor(card: Bool, alpha: CGFloat) -> UIColor {
        let light = level(for: lightKey, fallback: 1)
        let dark = level(for: darkKey, fallback: 0)
        return UIColor { traits in
            let white: CGFloat
            if traits.userInterfaceStyle == .dark {
                white = dark * 0.25 + (card ? 0.12 : 0)
            } else {
                white = (card ? 0.66 : 0.68) + light * (card ? 0.29 : 0.32)
            }
            return UIColor(white: white, alpha: alpha)
        }
    }

    @objc public static func commentColor() -> UIColor {
        let page = surfaceColor(card: false, alpha: 1)
        return UIColor { traits in
            page.resolvedColor(with: traits).withAlphaComponent(traits.userInterfaceStyle == .dark ? 0.28 : 1)
        }
    }

    @objc public static func selectedControlColor() -> UIColor {
        let defaultSelection: CGFloat = 0.50
        let selection = level(for: selectionKey, fallback: defaultSelection)
        let light = level(for: lightKey, fallback: 1)
        let dark = level(for: darkKey, fallback: 0)
        return UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let base = isDark ? 0.12 + dark * 0.25 : 0.647 + light * 0.35
            let offset = (selection - defaultSelection) * (isDark ? 0.30 : 0.32)
            let white = min(isDark ? 0.50 : 0.99, max(isDark ? 0.05 : 0.50, base + offset))
            return UIColor(white: white, alpha: 1)
        }
    }

    @objc(styleSurface:card:alpha:)
    public static func styleSurface(_ view: UIView?, card: Bool, alpha: CGFloat) {
        guard let view else { return }
        let settings = [NSNumber(value: card), NSNumber(value: Double(alpha))]
        objc_setAssociatedObject(view, &surfaceAssociation, settings, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        view.backgroundColor = surfaceColor(card: card, alpha: alpha)
    }

    @objc public static func unstyleSurface(_ view: UIView?) {
        guard let view else { return }
        objc_setAssociatedObject(view, &surfaceAssociation, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }

    @objc(styleGlass:card:)
    public static func styleGlass(_ view: UIVisualEffectView?, card: Bool) {
        guard let view else { return }
        objc_setAssociatedObject(view, &glassAssociation, NSNumber(value: card), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        let amount = level(for: glassKey, fallback: 0.38)
        view.contentView.backgroundColor = surfaceColor(card: true, alpha: card ? 0.28 + amount * 0.66 : amount * 0.68)
    }

    @objc public static func unstyleGlass(_ view: UIVisualEffectView?) {
        guard let view else { return }
        objc_setAssociatedObject(view, &glassAssociation, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        view.contentView.backgroundColor = .clear
    }

    @objc public static func apply() {
        guard !updatePending else { return }
        updatePending = true
        DispatchQueue.main.async {
            updatePending = false
            let style = preferredStyle()
            UISegmentedControl.appearance().selectedSegmentTintColor = selectedControlColor()
            UIView.performWithoutAnimation {
                for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
                    for window in scene.windows {
                        guard let root = window.rootViewController else { continue }
                        if window.overrideUserInterfaceStyle != style { window.overrideUserInterfaceStyle = style }
                        refresh(window)
                        root.setNeedsStatusBarAppearanceUpdate()
                        root.presentedViewController?.setNeedsStatusBarAppearanceUpdate()
                    }
                }
                NotificationCenter.default.post(name: Notification.Name("DGAppearanceChanged"), object: nil)
            }
        }
    }

    private static func refresh(_ view: UIView) {
        if let surface = objc_getAssociatedObject(view, &surfaceAssociation) as? [NSNumber] {
            view.backgroundColor = surfaceColor(card: surface[0].boolValue, alpha: CGFloat(surface[1].doubleValue))
        }
        if let glassView = view as? UIVisualEffectView,
           let glass = objc_getAssociatedObject(glassView, &glassAssociation) as? NSNumber {
            styleGlass(glassView, card: glass.boolValue)
        }
        if let control = view as? UISegmentedControl {
            control.selectedSegmentTintColor = selectedControlColor()
        }
        for child in view.subviews { refresh(child) }
    }
}
