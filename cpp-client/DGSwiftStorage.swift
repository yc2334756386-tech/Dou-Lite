import Photos
import UIKit

@objc(DGSwiftStorage)
public final class DGSwiftStorage: NSObject {
    @objc(saveURL:from:video:)
    public static func saveURL(_ url: String?, from host: UIViewController?, video: Bool) {
        guard let url, !url.isEmpty else {
            DGSwiftToast.show("该内容没有可保存的地址", from: host)
            return
        }
        DGSwiftHaptic()
        DGSwiftToast.show(video ? "正在下载视频…" : "正在保存图片…", from: host)
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DGSwiftToast.show("请在系统设置允许添加照片", from: host)
                return
            }
            guard let address = URL(string: url) else {
                DGSwiftToast.show("下载地址无效", from: host)
                return
            }
            URLSession.shared.downloadTask(with: request(to: address, timeout: 120)) { download, response, error in
                guard error == nil, let download, ((response as? HTTPURLResponse)?.statusCode ?? 0) < 400 else {
                    DGSwiftToast.show("下载失败，请稍后重试", from: host)
                    return
                }
                let fileExtension = video ? "mp4" : imageExtension(for: response)
                let file = FileManager.default.temporaryDirectory
                    .appendingPathComponent("douglass-\(UUID().uuidString).\(fileExtension)")
                do {
                    try FileManager.default.copyItem(at: download, to: file)
                } catch {
                    DGSwiftToast.show("保存文件失败", from: host)
                    return
                }
                PHPhotoLibrary.shared().performChanges {
                    let asset = PHAssetCreationRequest.forAsset()
                    asset.addResource(with: video ? .video : .photo, fileURL: file, options: nil)
                } completionHandler: { success, _ in
                    try? FileManager.default.removeItem(at: file)
                    if success { DGSwiftHaptic() }
                    DGSwiftToast.show(success ? "已保存到相册" : "相册保存失败，请稍后重试", from: host)
                }
            }.resume()
        }
    }

    @objc(saveImage:from:)
    public static func saveImage(_ image: UIImage?, from host: UIViewController?) {
        guard let image else {
            DGSwiftToast.show("当前画面尚未加载", from: host)
            return
        }
        DGSwiftHaptic()
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak host] status in
            guard status == .authorized || status == .limited else {
                DGSwiftToast.show("请在系统设置允许添加照片", from: host)
                return
            }
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.creationRequestForAsset(from: image)
            } completionHandler: { [weak host] success, _ in
                if success { DGSwiftHaptic() }
                DGSwiftToast.show(success ? "此帧画面已保存到相册" : "画面保存失败，请稍后重试", from: host)
            }
        }
    }

    @MainActor
    @objc(saveAudioDirect:from:)
    public static func saveAudioDirect(_ url: String?, from host: UIViewController?) {
        guard let host, host.presentedViewController == nil else { return }
        guard let url, !url.isEmpty else {
            DGSwiftToast.show("平台未提供可保存的原声地址", from: host)
            return
        }
        DGSwiftHaptic()
        DGSwiftToast.show("正在下载原声…", from: host)
        guard let address = URL(string: url) else {
            DGSwiftToast.show("原声地址无效", from: host)
            return
        }
        downloadAudio(address, from: host)
    }

    @MainActor
    @objc(confirmAudio:from:name:)
    public static func confirmAudio(_ url: String?, from host: UIViewController?, name: String?) {
        guard let host, host.presentedViewController == nil else { return }
        let message = name.flatMap { $0.isEmpty ? nil : $0 } ?? "下载后可保存到文件或分享"
        confirm(from: host, title: "下载原声？", message: message, actionTitle: "确认下载") {
            saveAudioDirect(url, from: host)
        }
    }

    @MainActor
    @objc(confirmTextCopy:from:title:success:)
    public static func confirmTextCopy(_ text: String?, from host: UIViewController?, title: String?, success: String?) {
        guard let host, host.presentedViewController == nil, let text, !text.isEmpty else { return }
        let preview = text.utf16.count > 180 ? String(decoding: text.utf16.prefix(180), as: UTF16.self) + "…" : text
        confirm(from: host, title: title, message: preview, actionTitle: "确认复制") {
            UIPasteboard.general.string = text
            DGSwiftHaptic()
            DGSwiftToast.show(success, from: host)
        }
    }

    @MainActor
    @objc(confirmImageSave:from:avatar:)
    public static func confirmImageSave(_ url: String?, from host: UIViewController?, avatar: Bool) {
        guard let host, host.presentedViewController == nil else { return }
        if avatar, (url ?? "").isEmpty { return }
        let title = avatar ? "保存用户头像？" : "保存评论图片？"
        let message = avatar ? "将这张头像添加到系统相册" : "将这张图片或表情包添加到相册"
        confirm(from: host, title: title, message: message, actionTitle: "确认保存") {
            saveURL(url, from: host, video: false)
        }
    }

    @MainActor
    private static func confirm(from host: UIViewController, title: String?, message: String,
                                actionTitle: String, action: @escaping @MainActor () -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: actionTitle, style: .default) { _ in action() })
        host.present(alert, animated: true)
    }

    private static func downloadAudio(_ address: URL, from host: UIViewController) {
        URLSession.shared.downloadTask(with: request(to: address, timeout: 90)) { [weak host] download, response, error in
            guard error == nil, let download, ((response as? HTTPURLResponse)?.statusCode ?? 0) < 400 else {
                DGSwiftToast.show("原声下载失败", from: host)
                return
            }
            let fileExtension = response?.mimeType?.contains("mpeg") == true ? "mp3" : "m4a"
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("原声-\(UUID().uuidString).\(fileExtension)")
            do {
                try FileManager.default.moveItem(at: download, to: file)
            } catch {
                DGSwiftToast.show("保存原声文件失败", from: host)
                return
            }
            DispatchQueue.main.async { [weak host] in shareAudio(file, from: host) }
        }.resume()
    }

    @MainActor
    private static func shareAudio(_ file: URL, from host: UIViewController?) {
        guard let host, let surface = host.viewIfLoaded, surface.window != nil,
              host.presentedViewController == nil, UIApplication.shared.applicationState == .active else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        DGSwiftHaptic()
        let share = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        share.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: file)
        }
        share.popoverPresentationController?.sourceView = surface
        share.popoverPresentationController?.sourceRect = CGRect(
            x: surface.bounds.width / 2, y: surface.bounds.height / 2, width: 1, height: 1
        )
        host.present(share, animated: true)
    }

    private static func request(to url: URL, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.setValue(DGSwiftWebUserAgent(), forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.douyin.com/", forHTTPHeaderField: "Referer")
        return request
    }

    private static func imageExtension(for response: URLResponse?) -> String {
        let type = response?.mimeType?.lowercased() ?? ""
        if type.contains("gif") { return "gif" }
        if type.contains("webp") { return "webp" }
        if type.contains("png") { return "png" }
        return "jpg"
    }
}
