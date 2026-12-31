import CoreMotion
import UIKit

@objc(DGSeasonalSnowView)
public final class DGSeasonalSnowView: UIView {
    private static let motion = CMMotionManager()
    private static let visible = NSHashTable<DGSeasonalSnowView>.weakObjects()
    private static var timer: Timer?

    private var emitter: CAEmitterLayer?
    private var verticalField: CALayer?
    private var images: [UIImage] = []
    private var intensity = 0
    private var slope: CGFloat = 0

    @objc(setSnowIntensity:fullScreen:)
    public func setSnowIntensity(_ intensity: Int, fullScreen: Bool) {
        guard intensity > 0 else {
            emitter?.removeFromSuperlayer()
            emitter = nil
            verticalField?.removeFromSuperlayer()
            verticalField = nil
            images = []
            self.intensity = 0
            updateMotion()
            return
        }

        let artwork = DGSwiftSeasonalParticles()
        let changed = images != artwork
        if fullScreen {
            emitter?.removeFromSuperlayer()
            emitter = nil
            if verticalField == nil || changed || self.intensity != intensity {
                verticalField?.removeFromSuperlayer()
                let field = CALayer()
                field.masksToBounds = true
                layer.addSublayer(field)
                verticalField = field
                setSlope(slope)
                images = artwork
                self.intensity = intensity
                setNeedsLayout()
                layoutIfNeeded()
            }
            updateMotion()
            return
        }

        verticalField?.removeFromSuperlayer()
        verticalField = nil
        updateMotion()
        if changed {
            emitter?.removeFromSuperlayer()
            emitter = nil
        }
        self.intensity = intensity
        if emitter == nil {
            images = artwork
            let newEmitter = CAEmitterLayer()
            newEmitter.emitterShape = .line
            newEmitter.emitterCells = artwork.map { image in
                let cell = CAEmitterCell()
                cell.contents = image.cgImage
                cell.contentsScale = image.scale
                cell.birthRate = 2.4 / Float(artwork.count)
                cell.lifetime = 12
                cell.lifetimeRange = 1.5
                cell.velocity = 72
                cell.velocityRange = 14
                cell.yAcceleration = 3
                cell.emissionLongitude = .pi / 2
                cell.emissionRange = 0.30
                cell.scale = 0.49
                cell.scaleRange = 0.24
                cell.spinRange = 0.65
                cell.alphaRange = 0.24
                cell.alphaSpeed = -0.047
                return cell
            }
            layer.addSublayer(newEmitter)
            emitter = newEmitter
            setNeedsLayout()
        }
        let rate = Float(intensity) * 0.63
        if emitter?.birthRate != rate { emitter?.birthRate = rate }
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        updateMotion()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        emitter?.frame = bounds
        emitter?.emitterSize = CGSize(width: bounds.width + 32, height: 1)
        emitter?.emitterPosition = CGPoint(x: bounds.midX, y: -8)
        layoutVerticalField()
        CATransaction.commit()
    }

    private func layoutVerticalField() {
        guard let field = verticalField, bounds.width > 0, bounds.height > 0, !images.isEmpty else { return }
        guard field.bounds.size != bounds.size || field.sublayers?.isEmpty != false else { return }
        field.frame = bounds
        field.sublayers = nil
        let padding = (bounds.height * 0.5 + 18) * DGSwiftMaximumSnowSlope() + 18
        let width = bounds.width + 2 * padding
        let count = Int(ceil(CGFloat(intensity) * 12 * min(width / bounds.width, 1.5)))
        let now = CACurrentMediaTime()
        for index in 0..<count {
            let image = images[index % images.count]
            let flake = CALayer()
            flake.contents = image.cgImage
            flake.contentsGravity = .resizeAspect
            flake.contentsScale = image.scale
            let diameter = CGFloat(Int.random(in: 7...17))
            flake.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
            let spread = CGFloat(Int.random(in: 10...90)) / 100
            flake.position = CGPoint(x: (CGFloat(index) + spread) * width / CGFloat(count) - padding, y: -diameter)
            flake.opacity = 0.65 + Float(Int.random(in: 0...33)) / 100
            field.addSublayer(flake)

            let fall = CABasicAnimation(keyPath: "position.y")
            fall.fromValue = -diameter
            fall.toValue = bounds.height + diameter
            fall.duration = Double(bounds.height + 2 * diameter) / Double(Int.random(in: 48...75))
            fall.repeatCount = .infinity
            fall.timingFunction = CAMediaTimingFunction(name: .linear)
            fall.beginTime = flake.convertTime(now, from: nil) - fall.duration * Double(Int.random(in: 0...99)) / 100
            flake.add(fall, forKey: "verticalSnow")
        }
    }

    private func setSlope(_ slope: CGFloat) {
        self.slope = slope
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        verticalField?.sublayerTransform = CATransform3DMakeAffineTransform(
            CGAffineTransform(a: 1, b: 0, c: slope, d: 1, tx: 0, ty: 0)
        )
        CATransaction.commit()
    }

    private func updateTilt(_ gravity: CMAcceleration) {
        guard let scene = window?.windowScene else { return }
        let orientation: UIInterfaceOrientation
        if #available(iOS 26, *) {
            orientation = scene.effectiveGeometry.interfaceOrientation
        } else {
            orientation = scene.interfaceOrientation
        }
        let horizontal: Double
        switch orientation {
        case .landscapeLeft: horizontal = gravity.y
        case .landscapeRight: horizontal = -gravity.y
        case .portraitUpsideDown: horizontal = -gravity.x
        default: horizontal = gravity.x
        }
        guard horizontal.isFinite else { return }
        let target = DGSwiftSnowSlope(horizontal)
        let difference = target - slope
        if abs(difference) >= 0.001 {
            setSlope(abs(difference) < 0.005 ? target : slope + difference * 0.16)
        }
    }

    private func updateMotion() {
        if verticalField == nil || window == nil {
            guard Self.visible.contains(self) else { return }
            Self.visible.remove(self)
            if Self.visible.count == 0 { Self.stopMotion() }
            setSlope(0)
            return
        }
        guard Self.motion.isDeviceMotionAvailable else { return }
        Self.visible.add(self)
        guard Self.timer == nil else { return }
        let interval = 1.0 / 30
        Self.motion.deviceMotionUpdateInterval = interval
        Self.motion.startDeviceMotionUpdates()
        let timer = Timer(timeInterval: interval, repeats: true) { _ in
            MainActor.assumeIsolated {
                let views = DGSeasonalSnowView.visible.allObjects
                guard !views.isEmpty else { DGSeasonalSnowView.stopMotion(); return }
                guard let gravity = DGSeasonalSnowView.motion.deviceMotion?.gravity else { return }
                for view in views { view.updateTilt(gravity) }
            }
        }
        Self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private static func stopMotion() {
        timer?.invalidate()
        timer = nil
        motion.stopDeviceMotionUpdates()
    }
}
