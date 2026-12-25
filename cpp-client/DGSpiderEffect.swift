import AVFoundation
import ImageIO
import UIKit
import os

@objc(DGSpiderEffectView)
public final class DGSpiderEffectView: UIView {
    private static let animationQueue = DispatchQueue(label: "douglass.spider.frames", attributes: .concurrent)
    private static let duration: TimeInterval = 3.3

    private let sprite = CALayer()
    private let cancelled = OSAllocatedUnfairLock(initialState: false)
    private var audio: AVAudioPlayer?
    private var hasDisplayedFrame = false

    @objc(playFrom:text:)
    public static func play(from source: UIView?, text: String?) {
        guard let window = source?.window, UIApplication.shared.applicationState == .active,
              let text else { return }
        let trigger = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trigger == "蜘蛛侠" || trigger == "小蜘蛛" ||
                (trigger.utf16.count == 2 && trigger.caseInsensitiveCompare("mj") == .orderedSame) else {
            return
        }

        for case let previous as DGSpiderEffectView in window.subviews { previous.stop() }
        let effect = DGSpiderEffectView(frame: window.bounds)
        effect.isUserInteractionEnabled = false
        effect.accessibilityElementsHidden = true
        effect.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(effect)
        effect.start(Bool.random() ? "SpiderHang" : "SpiderSwing")
    }

    private func start(_ resource: String) {
        guard let art = Bundle.main.url(forResource: resource, withExtension: "png") else {
            stop()
            return
        }
        NotificationCenter.default.addObserver(self, selector: #selector(stopWhenInactive(_:)),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        sprite.contentsGravity = .resizeAspect
        layer.addSublayer(sprite)
        setNeedsLayout()
        layoutIfNeeded()
        if let sound = Bundle.main.url(forResource: resource, withExtension: "m4a") {
            audio = try? AVAudioPlayer(contentsOf: sound)
            audio?.prepareToPlay()
        }
        let reducedMotion = UIAccessibility.isReduceMotionEnabled
        let cancelled = self.cancelled
        Self.animationQueue.async { [weak self] in
            guard !cancelled.withLock({ $0 }) else { return }
            let options = reducedMotion ? [kCGImageAnimationStartIndex as String: 33] as CFDictionary : nil
            let status = CGAnimateImageAtURLWithBlock(art as CFURL, options) { index, frame, stop in
                if cancelled.withLock({ $0 }) {
                    stop.pointee = true
                    return
                }
                DispatchQueue.main.async { [weak self] in self?.display(frame) }
                stop.pointee = reducedMotion || index >= 65
            }
            if status != 0 {
                DispatchQueue.main.async { [weak self] in self?.stop() }
            }
        }
    }

    private func display(_ frame: CGImage) {
        guard window != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.contents = frame
        CATransaction.commit()
        if !hasDisplayedFrame {
            hasDisplayedFrame = true
            audio?.play()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration) { [weak self] in self?.stop() }
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(360, bounds.width, bounds.height * 0.72)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.frame = CGRect(x: (bounds.width - side) * 0.5, y: 0, width: side, height: side)
        CATransaction.commit()
    }

    @objc private func stopWhenInactive(_ notification: Notification) {
        stop()
    }

    private func stop() {
        cancelled.withLock { $0 = true }
        NotificationCenter.default.removeObserver(self)
        audio?.stop()
        removeFromSuperview()
    }
}
