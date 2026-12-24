import UIKit

@MainActor
@objc(DGSwiftRichText)
public final class DGSwiftRichText: NSObject {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 8 * 1024 * 1024
        cache.countLimit = 300
        return cache
    }()
    private static var loading = Set<String>()

    @objc(render:emoticons:font:color:)
    public static func render(_ plain: String?, emoticons: [Any]?, font: UIFont, color: UIColor) -> NSAttributedString {
        let text = NSMutableAttributedString(string: plain ?? "", attributes: [.font: font, .foregroundColor: color])
        for case let emoji as [AnyHashable: Any] in emoticons ?? [] {
            let name = string(emoji["name"])
            let url = string(emoji["url"])
            guard !name.isEmpty, !url.isEmpty else { continue }
            if let image = cache.object(forKey: url as NSString) {
                replace(name, in: text, image: image, font: font)
            } else {
                loadImage(url)
            }
        }
        return text
    }

    private static func string(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "" }
        return (value as? String) ?? String(describing: value)
    }

    private static func replace(_ name: String, in text: NSMutableAttributedString, image: UIImage, font: UIFont) {
        var start = 0
        while start < text.length {
            let searchRange = NSRange(location: start, length: text.length - start)
            let range = (text.string as NSString).range(of: name, options: [], range: searchRange)
            guard range.location != NSNotFound else { break }
            let attachment = NSTextAttachment()
            attachment.image = image
            let side = font.pointSize + 4
            attachment.bounds = CGRect(x: 0, y: -3, width: side, height: side)
            text.replaceCharacters(in: range, with: NSAttributedString(attachment: attachment))
            start = range.location + 1
        }
    }

    private static func loadImage(_ url: String) {
        guard let address = URL(string: url), loading.insert(url).inserted else { return }
        var request = URLRequest(url: address)
        request.setValue(DGSwiftWebUserAgent(), forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.douyin.com/", forHTTPHeaderField: "Referer")
        URLSession.shared.dataTask(with: request) { data, _, _ in
            let image = data.flatMap { UIImage(data: $0) }
            DispatchQueue.main.async {
                loading.remove(url)
                guard let image else { return }
                cache.setObject(image, forKey: url as NSString, cost: Int(image.size.width * image.size.height * 4))
                NotificationCenter.default.post(name: Notification.Name("DGEmojiAssetsReady"), object: nil)
            }
        }.resume()
    }
}
