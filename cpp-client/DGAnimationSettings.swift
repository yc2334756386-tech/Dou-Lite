import UIKit

private final class DGCurveView: UIControl {
    var points = [0.16, 1, 0.3, 1] {
        didSet { setNeedsDisplay() }
    }

    private var handle = 0
    private var graph: CGRect { bounds.insetBy(dx: 36, dy: 36) }

    override func draw(_ rect: CGRect) {
        UIGraphicsGetCurrentContext()?.clear(bounds)
        let area = graph
        guard !area.isEmpty else { return }
        let grid = UIBezierPath()
        for index in 0...4 {
            let fraction = CGFloat(index) / 4
            let x = area.minX + area.width * fraction
            let y = area.minY + area.height * fraction
            grid.move(to: CGPoint(x: x, y: area.minY))
            grid.addLine(to: CGPoint(x: x, y: area.maxY))
            grid.move(to: CGPoint(x: area.minX, y: y))
            grid.addLine(to: CGPoint(x: area.maxX, y: y))
        }
        UIColor(white: 1, alpha: 0.08).setStroke()
        grid.stroke()

        let start = CGPoint(x: area.minX, y: area.maxY)
        let end = CGPoint(x: area.maxX, y: area.minY)
        let first = point(0)
        let second = point(1)
        let handles = UIBezierPath()
        handles.move(to: start)
        handles.addLine(to: first)
        handles.move(to: end)
        handles.addLine(to: second)
        UIColor.systemYellow.setStroke()
        handles.stroke()

        let curve = UIBezierPath()
        curve.move(to: start)
        curve.addCurve(to: end, controlPoint1: first, controlPoint2: second)
        curve.lineWidth = 3
        UIColor.white.setStroke()
        curve.stroke()

        UIColor.systemYellow.setFill()
        for point in [first, second] {
            UIBezierPath(ovalIn: CGRect(x: point.x - 8, y: point.y - 8, width: 16, height: 16)).fill()
        }
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard !graph.isEmpty else { return false }
        let position = touch.location(in: self)
        let first = point(0)
        let second = point(1)
        let firstDistance = hypot(position.x - first.x, position.y - first.y)
        let secondDistance = hypot(position.x - second.x, position.y - second.y)
        handle = firstDistance < secondDistance ? 0 : 1
        update(position)
        return true
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        update(touch.location(in: self))
        return true
    }

    private func point(_ index: Int) -> CGPoint {
        let area = graph
        return CGPoint(x: area.minX + CGFloat(points[index * 2]) * area.width,
                       y: area.maxY - CGFloat(points[index * 2 + 1]) * area.height)
    }

    private func update(_ position: CGPoint) {
        let area = graph
        guard !area.isEmpty else { return }
        var updated = points
        updated[handle * 2] = Double(min(1, max(0, (position.x - area.minX) / area.width)))
        updated[handle * 2 + 1] = Double(min(2, max(-1, (area.maxY - position.y) / area.height)))
        points = updated
        sendActions(for: .valueChanged)
    }
}

@objc(DGAnimationSettings)
public final class DGAnimationSettings: UIViewController {
    private let curve = DGCurveView()
    private let values = UILabel()
    private let speedLabel = UILabel()
    private let speed = UISlider()
    private let buttons = UIStackView()
    private let demo = UIView(frame: CGRect(x: 0, y: 0, width: 32, height: 32))
    private var demoAnimator: UIViewPropertyAnimator?

    @objc public static func make() -> UIViewController { DGAnimationSettings() }

    public override func viewDidLoad() {
        super.viewDidLoad()
        title = "全局动画曲线与速率"
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(close))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "预览", style: .plain, target: self, action: #selector(preview))
        DGSwiftStyleSurface(view, false)

        curve.points = DGSwiftAnimationPoints().map(\.doubleValue)
        curve.addTarget(self, action: #selector(curveChanged), for: .valueChanged)
        values.font = .systemFont(ofSize: 12)
        values.textColor = .label
        values.textAlignment = .center
        speedLabel.font = .systemFont(ofSize: 15, weight: .medium)
        speedLabel.textColor = .label
        speed.minimumValue = 0.2
        speed.maximumValue = 4
        let savedSpeed = UserDefaults.standard.double(forKey: "douglass.animation.speed")
        speed.value = Float(savedSpeed >= 0.2 ? savedSpeed : 0.8)
        speed.addTarget(self, action: #selector(speedChanged), for: .valueChanged)
        buttons.axis = .horizontal
        buttons.distribution = .fillEqually
        for (index, title) in ["标准", "线性", "缓出", "回弹", "数值"].enumerated() {
            let button = UIButton(type: .system)
            button.tag = index
            button.setTitle(title, for: .normal)
            button.addTarget(self, action: #selector(preset(_:)), for: .touchUpInside)
            buttons.addArrangedSubview(button)
        }
        demo.backgroundColor = .systemTeal
        demo.layer.cornerRadius = 16
        for item in [curve, values, buttons, speedLabel, speed, demo] as [UIView] { view.addSubview(item) }
        curveChanged()
        speedChanged()
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = view.bounds.width
        curve.frame = CGRect(x: 16, y: view.safeAreaInsets.top + 12, width: width - 32, height: min(width - 32, 320))
        values.frame = CGRect(x: 16, y: curve.frame.maxY, width: width - 32, height: 30)
        buttons.frame = CGRect(x: 12, y: values.frame.maxY + 8, width: width - 24, height: 44)
        speedLabel.frame = CGRect(x: 24, y: buttons.frame.maxY + 18, width: width - 48, height: 26)
        speed.frame = CGRect(x: 24, y: speedLabel.frame.maxY + 8, width: width - 48, height: 34)
        demo.center = CGPoint(x: 40, y: speed.frame.maxY + 60)
    }

    @objc private func close() {
        dismiss(animated: true) {
            NotificationCenter.default.post(name: NSNotification.Name("DGResumePlayback"), object: nil)
        }
    }

    @objc private func curveChanged() {
        let points = curve.points
        UserDefaults.standard.set(points, forKey: "douglass.animation.points")
        values.text = String(format: "(%.2f, %.2f)   (%.2f, %.2f)", points[0], points[1], points[2], points[3])
    }

    @objc private func speedChanged() {
        UserDefaults.standard.set(Double(speed.value), forKey: "douglass.animation.speed")
        speedLabel.text = String(format: "全局动画速率 · %.2f×", speed.value)
    }

    @objc private func preset(_ button: UIButton) {
        let presets = [[0.25, 0.1, 0.25, 1], [0, 0, 1, 1], [0.16, 1, 0.3, 1], [0.34, 1.56, 0.64, 1]]
        if presets.indices.contains(button.tag) {
            apply(presets[button.tag])
            return
        }
        let alert = UIAlertController(title: "自定义贝塞尔曲线", message: "X 为 0～1，Y 为 -1～2", preferredStyle: .alert)
        for value in curve.points {
            alert.addTextField { field in
                field.text = NSNumber(value: value).stringValue
                field.keyboardType = .numbersAndPunctuation
            }
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "应用", style: .default) { [weak self, weak alert] _ in
            guard let self, let fields = alert?.textFields else { return }
            var points: [Double] = []
            for (index, field) in fields.enumerated() {
                let horizontal = index.isMultiple(of: 2)
                let range: ClosedRange<Double> = horizontal ? 0...1 : -1...2
                guard let text = field.text, let value = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)),
                      range.contains(value) else {
                    DGSwiftToast.show("曲线数值超出范围", from: self)
                    return
                }
                points.append(value)
            }
            self.apply(points)
        })
        present(alert, animated: true)
    }

    private func apply(_ points: [Double]) {
        curve.points = points
        curveChanged()
        preview()
    }

    @objc private func preview() {
        demoAnimator?.stopAnimation(true)
        demo.transform = .identity
        let distance = view.bounds.width - 80
        demoAnimator = DGSwiftAnimate(1) { [weak demo] in
            demo?.transform = CGAffineTransform(translationX: distance, y: 0)
        }
    }
}
