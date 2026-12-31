import UIKit

@objc(DGPhotoNavigator)
public final class DGPhotoNavigator: UIControl {
    private final class PanDelegate: NSObject, UIGestureRecognizerDelegate {
        weak var owner: DGPhotoNavigator?

        @MainActor func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let owner, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: owner)
            return owner.urls.count > 1 && abs(speed.x) > abs(speed.y)
        }
    }

    private final class EdgeClock: NSObject {
        weak var owner: DGPhotoNavigator?

        @MainActor @objc func tick(_ link: CADisplayLink) {
            guard let owner else { link.invalidate(); return }
            owner.edgeTick(link)
        }
    }

    @objc public var onSelect: ((Int) -> Void)?
    @objc public var onBrowsingChanged: ((Bool) -> Void)?
    @objc public var onThumbnailReady: ((UIImage) -> Void)?
    @objc public private(set) var browsing = false

    private var urls: [String] = []
    private var thumbnails: [UIImageView] = []
    private var selectedIndex = 0
    private var imageGeneration = 0
    private let scrubber = DGSwiftGalleryScrubber()
    private let rail = UIView()
    private let count = UILabel()
    private let selection = CALayer()
    private let panDelegate = PanDelegate()
    private var pan: UIPanGestureRecognizer!
    private var edgeLink: CADisplayLink?
    private var edgeTimestamp: CFTimeInterval = 0

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        backgroundColor = .clear
        clipsToBounds = false
        rail.clipsToBounds = true
        rail.isUserInteractionEnabled = false
        rail.isHidden = true
        addSubview(rail)
        selection.borderColor = UIColor.white.cgColor
        selection.borderWidth = 1.5
        selection.cornerRadius = 5
        selection.isHidden = true
        layer.addSublayer(selection)

        pan = UIPanGestureRecognizer(target: self, action: #selector(scrub(_:)))
        pan.maximumNumberOfTouches = 1
        panDelegate.owner = self
        pan.delegate = panDelegate
        addGestureRecognizer(pan)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap(_:))))

        count.font = .systemFont(ofSize: 15, weight: .medium)
        count.textAlignment = .center
        count.isHidden = true
        count.layer.shadowColor = UIColor.black.cgColor
        count.layer.shadowOpacity = 0.55
        count.layer.shadowRadius = 2
        count.layer.shadowOffset = CGSize(width: 0, height: 1)
        addSubview(count)

        NotificationCenter.default.addObserver(self, selector: #selector(cancelBrowsing),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshRateChanged),
                                               name: NSNotification.Name("DGRefreshRateChanged"), object: nil)
    }

    deinit {
        edgeLink?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    @objc public func images(_ urls: [String]) {
        cancelBrowsing()
        imageGeneration += 1
        let generation = imageGeneration
        self.urls = urls
        selectedIndex = 0
        count.attributedText = nil
        for thumbnail in thumbnails { thumbnail.removeFromSuperview() }
        thumbnails = urls.indices.map { index in
            let image = DGSwiftMakeGalleryThumbnail { [weak self] thumbnail in
                guard let self, generation == imageGeneration, browsing, selectedIndex == index else { return }
                onThumbnailReady?(thumbnail)
            }
            rail.addSubview(image)
            return image
        }
        page(0)
        setNeedsLayout()
    }

    @objc public func page(_ index: Int) {
        let next = bounded(index)
        let changed = next != selectedIndex
        selectedIndex = next
        guard changed || (count.attributedText?.length ?? 0) == 0 else { return }
        let current = String(urls.isEmpty ? 0 : next + 1)
        let text = NSMutableAttributedString(string: "\(current)  /  \(urls.count)", attributes: [
            .font: count.font as Any, .foregroundColor: UIColor(white: 1, alpha: 0.48)
        ])
        text.addAttributes([.font: UIFont.systemFont(ofSize: 16, weight: .semibold), .foregroundColor: UIColor.white],
                           range: NSRange(location: 0, length: current.utf16.count))
        count.attributedText = text
        if browsing { loadVisibleThumbnails() }
        setNeedsDisplay()
        setNeedsLayout()
    }

    @objc public func selectedThumbnail() -> UIImage? {
        thumbnails.indices.contains(selectedIndex) ? thumbnails[selectedIndex].image : nil
    }

    @objc public func cancelBrowsing() {
        stopEdgeClock()
        guard browsing else { return }
        finishBrowsing()
        pan.isEnabled = false
        pan.isEnabled = true
    }

    private func setBrowsing(_ enabled: Bool) {
        if !enabled { stopEdgeClock() }
        guard browsing != enabled else { return }
        browsing = enabled
        rail.isHidden = !enabled
        selection.isHidden = !enabled
        count.isHidden = !enabled
        if enabled {
            rail.alpha = 0
            count.alpha = 0
            loadVisibleThumbnails()
        } else {
            for thumbnail in thumbnails { DGSwiftSetPreviewImage(thumbnail, "") }
        }
        setNeedsDisplay()
        setNeedsLayout()
        onBrowsingChanged?(enabled)
        if enabled {
            _ = DGSwiftAnimate(0.12) { [weak self] in
                self?.rail.alpha = 1
                self?.count.alpha = 1
            }
        }
    }

    private func loadVisibleThumbnails() {
        for (index, thumbnail) in thumbnails.enumerated() {
            let center = scrubber.thumbnailX(index)
            DGSwiftSetPreviewImage(thumbnail, (-52...(bounds.width + 52)).contains(center) ? urls[index] : "")
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let height = DGSwiftGalleryRailHeight()
        rail.frame = CGRect(x: 0, y: -30, width: bounds.width, height: height)
        count.frame = CGRect(x: 0, y: 48, width: bounds.width, height: 22)
        guard browsing else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let selectedSize = DGSwiftGalleryThumbnailSize(0, 0)
        selection.frame = CGRect(x: (bounds.width - selectedSize.width - 2) / 2,
                                 y: -30 + (height - selectedSize.height - 2) / 2,
                                 width: selectedSize.width + 2, height: selectedSize.height + 2)
        for (index, thumbnail) in thumbnails.enumerated() {
            let size = DGSwiftGalleryThumbnailSize(index, scrubber.position)
            thumbnail.frame = CGRect(x: scrubber.thumbnailX(index) - size.width / 2, y: (height - size.height) / 2,
                                     width: size.width, height: size.height)
        }
        CATransaction.commit()
    }

    public override func draw(_ rect: CGRect) {
        UIGraphicsGetCurrentContext()?.clear(bounds)
        guard !browsing else { return }
        let (count, first, start) = dots
        for dot in 0..<count {
            let selected = first + dot == selectedIndex
            let size: CGFloat = selected ? 6 : 4
            (selected ? UIColor.white : UIColor(white: 1, alpha: 0.35)).setFill()
            UIBezierPath(ovalIn: CGRect(x: start + CGFloat(dot) * 12 - size / 2, y: (bounds.height - size) / 2,
                                        width: size, height: size)).fill()
        }
    }

    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if browsing { return CGRect(x: 0, y: -32, width: bounds.width, height: 104).contains(point) }
        let band = min(bounds.width, max(44, CGFloat(dots.count - 1) * 12 + 28))
        return CGRect(x: (bounds.width - band) / 2, y: -6, width: band, height: bounds.height + 12).contains(point)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { cancelBrowsing(); return }
        var ancestor = superview
        while let view = ancestor {
            (view as? UIScrollView)?.panGestureRecognizer.require(toFail: pan)
            ancestor = view.superview
        }
    }

    private var dots: (count: Int, first: Int, start: CGFloat) {
        let count = min(15, urls.count)
        let first = min(max(0, selectedIndex - count / 2), max(0, urls.count - count))
        return (count, first, (bounds.width - CGFloat(max(0, count - 1)) * 12) / 2)
    }

    private func bounded(_ index: Int) -> Int { min(max(0, index), max(0, urls.count - 1)) }

    private func applyScrub() {
        let index = Int(scrubber.position.rounded())
        if index != selectedIndex {
            DGSwiftHaptic()
            page(index)
            onSelect?(index)
        }
        setNeedsLayout()
        loadVisibleThumbnails()
    }

    @objc private func refreshRateChanged() { DGSwiftApplyDisplayLinkRate(edgeLink, self) }

    private func stopEdgeClock() {
        edgeLink?.invalidate()
        edgeLink = nil
        edgeTimestamp = 0
    }

    private func updateEdgeClock() {
        guard browsing, window != nil, UIApplication.shared.applicationState == .active, scrubber.canAdvanceAtEdge else {
            stopEdgeClock()
            return
        }
        guard edgeLink == nil else { return }
        let clock = EdgeClock()
        clock.owner = self
        let link = CADisplayLink(target: clock, selector: #selector(EdgeClock.tick(_:)))
        DGSwiftApplyDisplayLinkRate(link, self)
        link.add(to: .main, forMode: .common)
        edgeLink = link
    }

    private func edgeTick(_ link: CADisplayLink) {
        guard link === edgeLink else { return }
        guard browsing, window != nil, UIApplication.shared.applicationState == .active,
              pan.state == .began || pan.state == .changed else { cancelBrowsing(); return }
        let elapsed = edgeTimestamp == 0 ? 0 : link.timestamp - edgeTimestamp
        edgeTimestamp = link.timestamp
        if scrubber.advanceEdge(elapsed) { applyScrub() }
        if !scrubber.canAdvanceAtEdge { stopEdgeClock() }
    }

    private func finishBrowsing() {
        stopEdgeClock()
        guard browsing else { return }
        let index = scrubber.finish()
        page(index)
        onSelect?(index)
        setBrowsing(false)
    }

    @objc private func scrub(_ gesture: UIPanGestureRecognizer) {
        let x = gesture.location(in: self).x
        switch gesture.state {
        case .began:
            scrubber.begin(at: selectedIndex, fingerX: x - gesture.translation(in: self).x, width: bounds.width, count: urls.count)
            setBrowsing(true)
            fallthrough
        case .changed:
            scrubber.move(x)
            applyScrub()
            updateEdgeClock()
        case .ended, .cancelled, .failed:
            finishBrowsing()
        default:
            break
        }
    }

    @objc private func tap(_ gesture: UITapGestureRecognizer) {
        guard !urls.isEmpty else { return }
        let x = gesture.location(in: self).x
        let (count, first, start) = dots
        let index = bounded(browsing ? scrubber.index(at: x) : first + min(max(0, Int(((x - start) / 12).rounded())), count - 1))
        if index != selectedIndex { DGSwiftHaptic() }
        page(index)
        onSelect?(index)
        if browsing { setBrowsing(false) }
    }
}
