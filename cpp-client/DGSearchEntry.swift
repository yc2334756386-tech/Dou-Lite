import UIKit

@objc(DGSearchEntry)
public final class DGSearchEntry: UIView {
    @objc public let glass = DGSwiftMakeGlass(22)
    @objc public let icon = UIButton(type: .system)
    @objc public let field = UITextField()
    @objc public let submit = UIButton(type: .system)
    private var collapse: CGFloat = 0

    public override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(glass)

        let symbol = UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)
        icon.setImage(UIImage(systemName: "magnifyingglass", withConfiguration: symbol), for: .normal)
        icon.tintColor = .label
        icon.accessibilityLabel = "展开搜索"
        glass.contentView.addSubview(icon)

        field.font = .systemFont(ofSize: 16, weight: .semibold)
        field.textColor = .label
        field.placeholder = "搜索视频与图文"
        field.clearButtonMode = .whileEditing
        field.returnKeyType = .search
        field.accessibilityLabel = "搜索关键词"
        glass.contentView.addSubview(field)

        submit.setTitle("搜索", for: .normal)
        submit.setTitleColor(.label, for: .normal)
        submit.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold)
        glass.contentView.addSubview(submit)
    }

    public required init?(coder: NSCoder) { return nil }

    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard glass.frame.contains(point) else { return nil }
        return super.hitTest(point, with: event)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let width = max(44, bounds.width)
        let visibleWidth = width + (44 - width) * collapse
        glass.frame = CGRect(x: width - visibleWidth, y: 0, width: visibleWidth, height: 44)
        icon.frame = CGRect(x: visibleWidth - 44, y: 0, width: 44, height: 44)
        field.frame = CGRect(x: 12, y: 0, width: max(1, visibleWidth - 74), height: 44)
        submit.frame = CGRect(x: visibleWidth - 56, y: 0, width: 56, height: 44)
        icon.alpha = max(0, (collapse - 0.45) / 0.55)
        field.alpha = max(0, 1 - collapse / 0.70)
        submit.alpha = field.alpha
    }

    @objc(setCollapseProgress:)
    public func setCollapseProgress(_ progress: CGFloat) {
        let next = min(1, max(0, progress))
        guard abs(collapse - next) >= 0.001 else { return }
        collapse = next
        updateInteraction(compact: collapse >= 0.72)
        UIView.performWithoutAnimation { layoutSubviews() }
    }

    @objc(setCompact:animated:)
    public func setCompact(_ compact: Bool, animated: Bool) {
        let next: CGFloat = compact ? 1 : 0
        guard collapse != next else { return }
        collapse = next
        updateInteraction(compact: compact)
        if animated && window != nil && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.48, delay: 0, usingSpringWithDamping: 0.82,
                           initialSpringVelocity: 0, options: [.beginFromCurrentState, .allowUserInteraction],
                           animations: { self.layoutSubviews() })
        } else {
            UIView.performWithoutAnimation { layoutSubviews() }
        }
    }

    private func updateInteraction(compact: Bool) {
        icon.isUserInteractionEnabled = compact
        icon.isAccessibilityElement = compact
        for control in [field as UIControl, submit] {
            control.isUserInteractionEnabled = !compact
            control.isAccessibilityElement = !compact
        }
    }
}
