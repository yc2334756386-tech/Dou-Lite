import UIKit

@MainActor
private final class DGTimelineClock: NSObject {
    weak var timeline: DGTimeline?

    @objc func step(_ link: CADisplayLink) {
        guard let timeline else {
            link.invalidate()
            return
        }
        timeline.updateFromPlayer()
    }
}

@objc(DGTimeline)
public final class DGTimeline: UIControl, UIGestureRecognizerDelegate {
    @objc public var minimumValue: Float = 0
    @objc public var maximumValue: Float = 1
    @objc public var maximumTrackTintColor: UIColor? {
        didSet { updateColors() }
    }
    @objc public private(set) var scrubbing = false
    @objc public var trackingBegan: (() -> Void)?
    @objc public var trackingChanged: (() -> Void)?
    @objc public var trackingEnded: ((Bool) -> Void)?
    @objc public var displayPosition: ((Double) -> Double)?
    @objc public var value: Float {
        get { storedValue }
        set {
            guard newValue.isFinite else { return }
            let next = min(maximumValue, max(minimumValue, newValue))
            guard storedValue != next else { return }
            storedValue = next
            layoutProgress()
        }
    }

    private let pan = UIPanGestureRecognizer()
    private let track = CALayer()
    private let progress = CALayer()
    private let thumb: UIView
    private var displayLink: CADisplayLink?
    private weak var player: DGVideoPlayer?
    private var duration: Double = 0
    private var storedValue: Float = 0
    private var originalValue: Float = 0

    public override init(frame: CGRect) {
        thumb = DGSwiftMakeTimelineThumb()
        super.init(frame: frame)
        backgroundColor = .clear
        isAccessibilityElement = true
        accessibilityLabel = "视频播放进度"
        accessibilityTraits = .adjustable

        track.cornerRadius = 1.5
        progress.cornerRadius = 1.5
        progress.anchorPoint = CGPoint(x: 0, y: 0.5)
        layer.addSublayer(track)
        layer.addSublayer(progress)
        thumb.layer.cornerRadius = 3
        thumb.clipsToBounds = true
        thumb.isUserInteractionEnabled = false
        addSubview(thumb)
        updateColors()

        pan.addTarget(self, action: #selector(panChanged(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        addGestureRecognizer(pan)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshRateChanged),
                                               name: Notification.Name("DGRefreshRateChanged"), object: nil)
    }

    public required init?(coder: NSCoder) { return nil }

    deinit {
        displayLink?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    private var fraction: CGFloat {
        CGFloat((value - minimumValue) / max(0.001, maximumValue - minimumValue))
    }

    public override var accessibilityValue: String? {
        get { String(format: "%.0f%%", Double(100 * fraction)) }
        set { super.accessibilityValue = newValue }
    }

    public override func tintColorDidChange() {
        super.tintColorDidChange()
        updateColors()
    }

    private func updateColors() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.backgroundColor = (maximumTrackTintColor ?? UIColor(white: 1, alpha: 0.2)).cgColor
        progress.backgroundColor = (tintColor ?? .white).cgColor
        CATransaction.commit()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        layoutProgress()
    }

    private func layoutProgress() {
        let width = bounds.width
        let y = bounds.midY
        let played = width * fraction
        let thumbWidth = min(25, width)
        let halfThumb = thumbWidth / 2
        let thumbCenter = min(width - halfThumb, max(halfThumb, played))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.frame = CGRect(x: 0, y: y - 1.5, width: width, height: 3)
        progress.position = CGPoint(x: 0, y: y)
        progress.bounds = CGRect(x: 0, y: 0, width: played, height: 3)
        thumb.frame = CGRect(x: thumbCenter - halfThumb, y: y - 3, width: thumbWidth, height: 6)
        CATransaction.commit()
    }

    @objc(followPlayer:duration:)
    public func follow(_ player: DGVideoPlayer?, duration: Double) {
        guard let player, duration.isFinite, duration > 0, !isHidden, window != nil, !scrubbing else {
            stopFollowing()
            return
        }
        self.player = player
        self.duration = duration
        updateFromPlayer()
        guard displayLink == nil, player.timeControlStatus == .playing else { return }
        let clock = DGTimelineClock()
        clock.timeline = self
        let link = CADisplayLink(target: clock, selector: #selector(DGTimelineClock.step(_:)))
        DGSwiftApplyDisplayLinkRate(link, self)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    fileprivate func updateFromPlayer() {
        guard let player, !isHidden, window != nil, !scrubbing else {
            stopFollowing()
            return
        }
        let elapsed = CMTimeGetSeconds(player.currentTime)
        let position = displayPosition?(elapsed) ?? elapsed
        if position.isFinite && duration > 0 {
            value = Float(position / duration)
        }
        if player.timeControlStatus != .playing { stopFollowing() }
    }

    @objc private func refreshRateChanged() {
        DGSwiftApplyDisplayLinkRate(displayLink, self)
    }

    @objc public func stopFollowing() {
        displayLink?.invalidate()
        displayLink = nil
        player = nil
    }

    public override var isHidden: Bool {
        didSet { if isHidden { stopFollowing() } }
    }

    public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: -8, dy: -14).contains(point)
    }

    public override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let speed = pan.velocity(in: self)
        return abs(speed.x) > abs(speed.y)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else {
            stopFollowing()
            return
        }
        var ancestor = superview
        while let view = ancestor {
            if let scrollView = view as? UIScrollView {
                scrollView.panGestureRecognizer.require(toFail: pan)
            }
            ancestor = view.superview
        }
    }

    private func updateProgress(_ displacement: CGFloat) {
        value = DGSwiftRelativeProgress(originalValue, displacement, bounds.width, minimumValue, maximumValue)
        trackingChanged?()
    }

    @objc private func panChanged(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began:
            scrubbing = true
            originalValue = value
            stopFollowing()
            trackingBegan?()
            updateProgress(gesture.translation(in: self).x)
        case .changed:
            updateProgress(gesture.translation(in: self).x)
        case .ended:
            updateProgress(gesture.translation(in: self).x)
            trackingEnded?(false)
            scrubbing = false
        case .cancelled, .failed:
            guard scrubbing else { return }
            value = originalValue
            trackingEnded?(true)
            scrubbing = false
        default:
            break
        }
    }

    private func adjustAccessibility(_ direction: Float) {
        stopFollowing()
        scrubbing = true
        trackingBegan?()
        value += direction * (maximumValue - minimumValue) * 0.05
        trackingChanged?()
        trackingEnded?(false)
        scrubbing = false
    }

    public override func accessibilityIncrement() { adjustAccessibility(1) }
    public override func accessibilityDecrement() { adjustAccessibility(-1) }
}
