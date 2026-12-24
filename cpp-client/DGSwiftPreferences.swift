import UIKit

@MainActor
@objc(DGSwiftPreferences)
public final class DGSwiftPreferences: NSObject {
    @objc(colorFromRGB:)
    public static func color(fromRGB values: [Any]?) -> UIColor? {
        guard let values, values.count == 3 else { return nil }
        var channels: [CGFloat] = []
        for component in values {
            guard let number = component as? NSNumber else { return nil }
            let value = number.doubleValue
            guard value.isFinite, (0...255).contains(value) else { return nil }
            channels.append(CGFloat(value / 255))
        }
        return UIColor(red: channels[0], green: channels[1], blue: channels[2], alpha: 1)
    }

    @objc(commentRGB)
    public static func commentRGB() -> [Any]? {
        let preferences = UserDefaults.standard
        if let saved = preferences.array(forKey: "douglass.comments.rgb"), saved.count == 3 {
            return saved
        }
        guard let legacy = preferences.array(forKey: "douglass.comments.color"), legacy.count == 3 else { return nil }
        var rgb: [NSNumber] = []
        for component in legacy {
            guard let number = component as? NSNumber else { return nil }
            let value = number.doubleValue
            guard value.isFinite, (0...1).contains(value) else { return nil }
            rgb.append(NSNumber(value: Int((value * 255).rounded())))
        }
        return rgb
    }

    @objc(holdSpeed)
    public static func holdSpeed() -> Double {
        let speed = UserDefaults.standard.double(forKey: "douglass.holdMaximum")
        return (2...4).contains(speed) ? speed : 3
    }

    @objc(renderDanmaku:plain:emoticons:)
    public static func renderDanmaku(_ label: UILabel, plain: String?, emoticons: [Any]?) {
        let preferences = UserDefaults.standard
        let savedSize = preferences.double(forKey: "douglass.danmaku.size")
        let size = CGFloat((12...28).contains(savedSize) ? savedSize : 14)
        let font = preferences.string(forKey: "douglass.danmaku.fontName").flatMap { UIFont(name: $0, size: size) }
            ?? defaultDanmakuFont(size: size, style: preferences.integer(forKey: "douglass.danmaku.font"))

        let colors: [UIColor] = [.white, .systemYellow, .systemPink, .systemCyan, .systemGreen]
        let colorIndex = min(colors.count - 1, max(0, preferences.integer(forKey: "douglass.danmaku.color")))
        let color = self.color(fromRGB: preferences.array(forKey: "douglass.danmaku.rgb")) ?? colors[colorIndex]
        label.font = font
        label.textColor = color
        label.attributedText = DGSwiftRichText.render(plain, emoticons: emoticons, font: font, color: color)
        let shadows = preferences.object(forKey: "douglass.danmaku.shadow") == nil
            || preferences.bool(forKey: "douglass.danmaku.shadow")
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = shadows ? 0.85 : 0
        label.layer.shadowRadius = 2
        label.layer.shadowOffset = CGSize(width: 0, height: 1)
    }

    private static func defaultDanmakuFont(size: CGFloat, style: Int) -> UIFont {
        if style == 2 { return .monospacedSystemFont(ofSize: size, weight: .semibold) }
        let system = UIFont.systemFont(ofSize: size, weight: .semibold)
        let design: UIFontDescriptor.SystemDesign = style == 1 ? .rounded : style == 3 ? .serif : .default
        guard let descriptor = system.fontDescriptor.withDesign(design) else { return system }
        return UIFont(descriptor: descriptor, size: size)
    }
}
