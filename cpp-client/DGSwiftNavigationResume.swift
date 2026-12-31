import UIKit

@MainActor
@objc(DGSwiftNavigationResume)
public final class DGSwiftNavigationResume: NSObject {
    private static let sizeLimit = 2 * 1024 * 1024
    private static let queue = DispatchQueue(label: "com.douglass.navigation-save", qos: .utility)
    private static var consumed = false
    private static var restoring = false
    private static var saveQueued = false
    private static var saveGeneration = 0

    private static var file: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("NavigationResume.json")
    }

    @objc public static func save(_ window: UIWindow?) {
        guard let window, !restoring, consumed else { return }
        if DGSwiftAnimationActive() {
            guard !saveQueued else { return }
            saveQueued = true
            DGSwiftAfterAnimations { [weak window] in
                saveQueued = false
                save(window)
            }
            return
        }

        var groups: [[[AnyHashable: Any]]] = []
        var presented = window.rootViewController?.presentedViewController
        while let page = presented, groups.count < 3 {
            let controllers = (page as? UINavigationController)?.viewControllers ?? [page]
            let states = Array(controllers.lazy.compactMap { ($0 as? DGPageResume)?.dgResumeState() }.prefix(6))
            if !states.isEmpty { groups.append(states) }
            presented = page.presentedViewController
        }
        guard !groups.isEmpty else { clear(); return }
        guard let file else { return }
        let record: [String: Any] = [
            "schema": 1, "scope": DGSwiftFeedScope(), "time": Date().timeIntervalSince1970, "groups": groups
        ]
        saveGeneration += 1
        let generation = saveGeneration
        let groupCount = groups.count
        let limit = sizeLimit
        queue.async {
            guard let data = try? JSONSerialization.data(withJSONObject: record), !data.isEmpty, data.count <= limit else {
                DGSwiftDiagnosticEvent("navigation.checkpoint.failed", "reason=size")
                return
            }
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                var excludedFile = file
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try? excludedFile.setResourceValues(values)
                DGSwiftDiagnosticEvent("navigation.checkpoint.saved", "groups=\(groupCount) bytes=\(data.count) generation=\(generation) async=1")
            } catch {
                DGSwiftDiagnosticEvent("navigation.checkpoint.failed", "reason=write")
            }
        }
    }

    @objc(restore:bridge:)
    public static func restore(_ root: UIViewController, bridge: DGBridge) -> Bool {
        guard !consumed, root.presentedViewController == nil else { return false }
        consumed = true
        guard let file, let bytes = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
              bytes <= sizeLimit else { return false }
        guard let data = try? Data(contentsOf: file),
              let record = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              (record["schema"] as? Int) == 1, (record["scope"] as? String) == DGSwiftFeedScope(),
              let time = record["time"] as? Double, let rawGroups = record["groups"] as? [Any],
              (1...3).contains(rawGroups.count) else { clear(); return false }
        let age = Date().timeIntervalSince1970 - time
        guard age.isFinite, (0...300).contains(age) else { clear(); return false }
        let groups = rawGroups.map { ($0 as? [Any] ?? []).compactMap { $0 as? [AnyHashable: Any] } }
        restoring = true
        DGSwiftDiagnosticEvent("navigation.checkpoint.restore", String(format: "groups=%d age_seconds=%.1f", groups.count, age))
        present(from: root, groups: groups[...], bridge: bridge)
        return true
    }

    @objc public static func clear() {
        guard let file else { return }
        saveGeneration += 1
        queue.async { try? FileManager.default.removeItem(at: file) }
    }

    private static func present(from host: UIViewController, groups: ArraySlice<[[AnyHashable: Any]]>, bridge: DGBridge) {
        guard let group = groups.first else { restoring = false; return }
        var pages: [UIViewController] = []
        for state in group {
            switch state["kind"] as? String {
            case "explore":
                if let page = DGSwiftMakeResumedExplore(bridge, state) { pages.append(page) }
            case "player":
                if let page = DGSwiftMakeResumedWorkPlayer(bridge, state) { pages.append(page) }
            default:
                continue
            }
            if pages.count == 6 { break }
        }
        guard let firstPage = pages.first else {
            present(from: host, groups: groups.dropFirst(), bridge: bridge)
            return
        }
        let navigation = DGSwiftMakeNavigationController(firstPage)
        navigation.setViewControllers(pages, animated: false)
        DGSwiftConfigurePageTransition(navigation)
        host.present(navigation, animated: false) {
            present(from: navigation, groups: groups.dropFirst(), bridge: bridge)
        }
    }
}
