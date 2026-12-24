import UIKit

@objc(DGDanmakuLabel)
public final class DGDanmakuLabel: UILabel {
    @objc public var born: CFTimeInterval = 0
    @objc public var plain: String?
    @objc public var emoticons: [Any]?
    @objc public var own = false {
        didSet {
            layer.cornerRadius = 5
            layer.borderWidth = own ? 1 : 0
            layer.borderColor = UIColor(white: 1, alpha: 0.88).cgColor
            backgroundColor = own ? UIColor(white: 0, alpha: 0.60) : .clear
            setNeedsLayout()
        }
    }
    @objc public var ownIdentifier: String? {
        didSet { updateTrashIcon() }
    }

    private static let inkCache: NSCache<NSNumber, UIColor> = {
        let cache = NSCache<NSNumber, UIColor>()
        cache.countLimit = 32
        return cache
    }()

    private var adaptive = false
    private var white: UILabel?
    private var black: UILabel?
    private var whiteMaskLayer: CALayer?
    private var blackMaskLayer: CALayer?
    private var trash: UIImageView?

    public override init(frame: CGRect) { super.init(frame: frame) }
    public required init?(coder: NSCoder) { super.init(coder: coder) }

    private var adaptiveEligible: Bool {
        !(plain?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    private var needsAdaptiveLayers: Bool { adaptive && adaptiveEligible && !own }

    private func updateTrashIcon() {
        let hasIdentifier = !(ownIdentifier?.isEmpty ?? true)
        if hasIdentifier, trash == nil {
            let configuration = UIImage.SymbolConfiguration(pointSize: 11, weight: .medium)
            let icon = UIImageView(image: UIImage(systemName: "trash", withConfiguration: configuration))
            icon.tintColor = .white
            icon.contentMode = .center
            icon.layer.zPosition = 3
            addSubview(icon)
            trash = icon
        }
        trash?.isHidden = !hasIdentifier
        setNeedsLayout()
    }

    public override func drawText(in rect: CGRect) {
        guard !needsAdaptiveLayers else { return }
        guard own else {
            super.drawText(in: rect)
            return
        }
        let width = bounds.width - ((ownIdentifier?.isEmpty ?? true) ? 0 : 22)
        let textBounds = CGRect(x: 0, y: 0, width: width, height: bounds.height).insetBy(dx: 5, dy: 0)
        super.drawText(in: textBounds)
    }

    @objc(adaptive:)
    public func setAdaptive(_ enabled: Bool) {
        guard adaptive != enabled else { return }
        adaptive = enabled
        refreshAppearance()
    }

    @objc public func refreshAppearance() {
        let settings = UserDefaults.standard
        let shadows = settings.object(forKey: "douglass.danmaku.shadow") == nil
            || settings.bool(forKey: "douglass.danmaku.shadow")
        guard needsAdaptiveLayers else {
            white?.removeFromSuperview()
            black?.removeFromSuperview()
            white = nil
            black = nil
            whiteMaskLayer = nil
            blackMaskLayer = nil
            layer.shadowOpacity = shadows ? 0.85 : 0
            setNeedsDisplay()
            return
        }

        if white == nil {
            let white = UILabel()
            let black = UILabel()
            self.white = white
            self.black = black
            whiteMaskLayer = CALayer()
            blackMaskLayer = CALayer()
            addSubview(white)
            addSubview(black)
        }
        if let white {
            styleCopy(white, ink: UIColor(white: 0.98, alpha: 1), dark: false, shadows: shadows)
        }
        if let black {
            styleCopy(black, ink: Self.charcoalInk(lineHeight: font.lineHeight), dark: true, shadows: shadows)
        }
        layer.shadowOpacity = 0
        setNeedsDisplay()
        setNeedsLayout()
    }

    private func styleCopy(_ copy: UILabel, ink: UIColor, dark: Bool, shadows: Bool) {
        let text = attributedText.map { NSMutableAttributedString(attributedString: $0) }
        if let text, text.length > 0 {
            let range = NSRange(location: 0, length: text.length)
            text.addAttribute(.foregroundColor, value: ink, range: range)
            if dark {
                text.addAttributes([.strokeColor: UIColor(white: 1, alpha: 0.25), .strokeWidth: -0.75], range: range)
            }
        }
        copy.font = font
        copy.numberOfLines = numberOfLines
        copy.lineBreakMode = lineBreakMode
        copy.textAlignment = textAlignment
        copy.attributedText = text
        copy.textColor = ink
        copy.layer.shadowColor = dark ? UIColor(white: 1, alpha: 0.65).cgColor : UIColor.black.cgColor
        copy.layer.shadowOpacity = !dark && shadows ? 0.85 : 0
        copy.layer.shadowRadius = dark ? 1.2 : 2
        copy.layer.shadowOffset = dark ? .zero : CGSize(width: 0, height: 1)
        copy.layer.zPosition = dark ? 2 : 1
        copy.isUserInteractionEnabled = false
    }

    private static func charcoalInk(lineHeight: CGFloat) -> UIColor {
        let height = ceil(lineHeight + 8)
        let key = NSNumber(value: Double(height))
        if let ink = inkCache.object(forKey: key) { return ink }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1, height: height), format: format).image { renderer in
            let colors = [
                UIColor(red: 0.14, green: 0.15, blue: 0.17, alpha: 1).cgColor,
                UIColor(red: 0.10, green: 0.11, blue: 0.13, alpha: 1).cgColor,
                UIColor(red: 0.12, green: 0.13, blue: 0.15, alpha: 1).cgColor
            ]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                         colors: colors as CFArray, locations: [0, 0.48, 1]) {
                renderer.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: height), options: [])
            }
        }
        let ink = UIColor(patternImage: image)
        inkCache.setObject(ink, forKey: key)
        return ink
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        white?.frame = bounds
        black?.frame = bounds
        trash?.frame = CGRect(x: bounds.maxX - 22, y: 0, width: 22, height: bounds.height)
    }

    @objc(whiteMask:blackMask:)
    public func setMasks(white whiteImage: UIImage?, black blackImage: UIImage?) {
        guard needsAdaptiveLayers, let whiteMaskLayer, let blackMaskLayer else {
            white?.layer.mask = nil
            black?.layer.mask = nil
            return
        }
        setImage(whiteImage?.cgImage, on: whiteMaskLayer)
        setImage(blackImage?.cgImage, on: blackMaskLayer)
        white?.layer.mask = whiteImage == nil ? nil : whiteMaskLayer
        black?.layer.mask = blackImage == nil ? nil : blackMaskLayer
        black?.isHidden = blackImage == nil
    }

    private func setImage(_ next: CGImage?, on mask: CALayer) {
        let previous = mask.contents
        mask.contents = next
        if let previous, let next, (previous as AnyObject) !== (next as AnyObject) {
            let fade = CABasicAnimation(keyPath: "contents")
            fade.fromValue = previous
            fade.toValue = next
            fade.duration = 0.16
            fade.timingFunction = CAMediaTimingFunction(name: .linear)
            mask.add(fade, forKey: "contrast-fade")
        } else {
            mask.removeAnimation(forKey: "contrast-fade")
        }
    }

    @objc(alignMask:overlaySize:)
    public func alignMask(_ frame: CGRect, overlaySize: CGSize) {
        guard adaptive, adaptiveEligible else { return }
        let region = CGRect(x: -frame.minX, y: -frame.minY, width: overlaySize.width, height: overlaySize.height)
        whiteMaskLayer?.frame = region
        blackMaskLayer?.frame = region
    }
}

@MainActor
private final class DGDanmakuClock: NSObject {
    weak var overlay: DGDanmakuOverlay?

    @objc func tick(_ link: CADisplayLink) {
        if let overlay { overlay.alignMasks() }
        else { link.invalidate() }
    }
}

@objc(DGDanmakuOverlay)
public final class DGDanmakuOverlay: UIView {
    @objc public var samplingChanged: ((Bool) -> Void)?
    private var adaptive = false
    private var playing = false
    private var sampling = false
    private var tearingDown = false
    private var clock: CADisplayLink?
    private var whiteMask: UIImage?
    private var blackMask: UIImage?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        observeRefreshRate()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        observeRefreshRate()
    }

    private func observeRefreshRate() {
        NotificationCenter.default.addObserver(self, selector: #selector(refreshRateChanged),
                                               name: Notification.Name("DGRefreshRateChanged"), object: nil)
    }

    deinit {
        tearingDown = true
        samplingChanged = nil
        clock?.invalidate()
        clock = nil
        NotificationCenter.default.removeObserver(self)
    }

    private var labels: [DGDanmakuLabel] { subviews.compactMap { $0 as? DGDanmakuLabel } }

    @objc private func refreshRateChanged() {
        DGSwiftApplyDisplayLinkRate(clock, self)
    }

    @objc(labelAtPoint:)
    public func label(at point: CGPoint) -> DGDanmakuLabel? {
        guard bounds.contains(point) else { return nil }
        for case let label as DGDanmakuLabel in subviews.reversed() {
            let visibleLayer = label.layer.presentation() ?? label.layer
            if visibleLayer.frame.insetBy(dx: -6, dy: -5).contains(point) { return label }
        }
        return nil
    }

    @objc(textAtPoint:)
    public func text(at point: CGPoint) -> String? {
        label(at: point)?.plain
    }

    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha >= 0.01, isUserInteractionEnabled,
              let text = text(at: point), !text.isEmpty else { return nil }
        return self
    }

    @objc(adaptive:playing:)
    public func setAdaptive(_ enabled: Bool, playing: Bool) {
        let changed = adaptive != enabled
        adaptive = enabled
        self.playing = playing
        if changed {
            for label in labels {
                label.setAdaptive(enabled)
                label.setMasks(white: whiteMask, black: blackMask)
            }
            if !enabled {
                whiteMask = nil
                blackMask = nil
            }
        }
        updateClock()
    }

    @objc(whiteMask:blackMask:)
    public func setMasks(white whiteImage: UIImage?, black blackImage: UIImage?) {
        guard adaptive else { return }
        whiteMask = whiteImage
        blackMask = blackImage
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for label in labels { label.setMasks(white: whiteImage, black: blackImage) }
        alignMasks()
        CATransaction.commit()
    }

    fileprivate func alignMasks() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for label in labels {
            let visibleLayer = label.layer.presentation() ?? label.layer
            label.alignMask(visibleLayer.frame, overlaySize: bounds.size)
        }
        CATransaction.commit()
    }

    private func updateClock() {
        guard !tearingDown else { return }
        let shouldRun = adaptive && playing && window != nil && !isHidden && alpha > 0.01 && !subviews.isEmpty
        if shouldRun, clock == nil {
            let target = DGDanmakuClock()
            target.overlay = self
            let link = CADisplayLink(target: target, selector: #selector(DGDanmakuClock.tick(_:)))
            DGSwiftApplyDisplayLinkRate(link, self)
            link.add(to: .main, forMode: .common)
            clock = link
        } else if !shouldRun, clock != nil {
            clock?.invalidate()
            clock = nil
            alignMasks()
        }
        if sampling != shouldRun {
            sampling = shouldRun
            samplingChanged?(shouldRun)
        }
    }

    public override func didAddSubview(_ subview: UIView) {
        super.didAddSubview(subview)
        if let label = subview as? DGDanmakuLabel {
            label.setAdaptive(adaptive)
            label.setMasks(white: whiteMask, black: blackMask)
        }
        updateClock()
    }

    public override func willRemoveSubview(_ subview: UIView) {
        super.willRemoveSubview(subview)
        guard !tearingDown, subviews.count <= 1 else { return }
        clock?.invalidate()
        clock = nil
        if sampling {
            sampling = false
            samplingChanged?(false)
        }
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        updateClock()
    }

    public override var isHidden: Bool {
        didSet { updateClock() }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        alignMasks()
    }
}
