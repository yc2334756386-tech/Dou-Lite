import Foundation
import Security
import WebKit

@MainActor
@objc(DGSwiftSession)
public final class DGSwiftSession: NSObject {
    @objc public static let shared = DGSwiftSession()
    private nonisolated static let backupQueue = DispatchQueue(label: "douglass.session.keychain", qos: .userInitiated)

    private final class Restore {
        var waiters: [() -> Void] = []
        var websiteCookies: [HTTPCookie]?
        var backup: Backup?
    }

    private struct Backup {
        let status: OSStatus
        let cookies: [HTTPCookie]
    }

    private var pending: Restore?
    private var restored = false
    private var captureVersion = 0
    @objc public private(set) var mayBeSignedIn = true

    @objc(restoreWithCompletion:)
    public func restore(completion: (() -> Void)?) {
        if restored {
            completion?()
            return
        }
        if let pending {
            if let completion { pending.waiters.append(completion) }
            return
        }
        let flight = Restore()
        if let completion { flight.waiters.append(completion) }
        pending = flight
        let store = WKWebsiteDataStore.default().httpCookieStore
        Self.backupQueue.async { [weak self, weak flight] in
            let backup = Self.readBackup()
            DispatchQueue.main.async { [weak self, weak flight] in
                guard let self, let flight, pending === flight else { return }
                flight.backup = backup
                installBackup(for: flight, in: store)
            }
        }
        store.getAllCookies { [weak self, weak flight] cookies in
            guard let self, let flight, pending === flight else { return }
            if Self.hasSession(cookies) {
                mayBeSignedIn = true
                finish(flight, complete: true)
                return
            }
            flight.websiteCookies = cookies
            installBackup(for: flight, in: store)
        }
    }

    @objc public func invalidate() {
        restored = false
    }

    @objc public func rejectBackup() {
        captureVersion += 1
        mayBeSignedIn = false
        Self.backupQueue.async { SecItemDelete(Self.key as CFDictionary) }
    }

    @objc public func forget() {
        rejectBackup()
        restored = true
        let callbacks = pending?.waiters ?? []
        pending = nil
        DispatchQueue.main.async { for callback in callbacks { callback() } }
    }

    @objc(captureWithCompletion:)
    public func capture(completion: (() -> Void)?) {
        let version = captureVersion
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self, captureVersion == version else { completion?(); return }
            if Self.hasSession(cookies) {
                mayBeSignedIn = true
                Self.backupQueue.async {
                    let status = Self.writeBackup(cookies)
                    DispatchQueue.main.async {
                        DGSwiftSessionDiagnostic("session.capture", "status=\(status)")
                        completion?()
                    }
                }
                return
            }
            restored = false
            completion?()
        }
    }

    private func installBackup(for flight: Restore, in store: WKHTTPCookieStore) {
        guard let backup = flight.backup, let current = flight.websiteCookies else { return }
        guard backup.status == errSecSuccess || backup.status == errSecItemNotFound else {
            mayBeSignedIn = true
            DGSwiftSessionDiagnostic("session.keychain_pending", "status=\(backup.status)")
            finish(flight, complete: false)
            return
        }
        mayBeSignedIn = Self.hasSession(backup.cookies)
        guard mayBeSignedIn else {
            finish(flight, complete: true)
            return
        }
        let existing = Set(current.filter(Self.unexpired).map(Self.cookieKey))
        let group = DispatchGroup()
        for cookie in backup.cookies where !existing.contains(Self.cookieKey(cookie)) {
            group.enter()
            store.setCookie(cookie) { group.leave() }
        }
        group.notify(queue: .main) { [weak self, weak flight] in
            guard let self, let flight, pending === flight else { return }
            store.getAllCookies { [weak self, weak flight] cookies in
                guard let self, let flight, pending === flight else { return }
                finish(flight, complete: Self.hasSession(cookies))
            }
        }
    }

    private func finish(_ flight: Restore, complete: Bool) {
        pending = nil
        restored = complete
        DGSwiftSessionDiagnostic("session.restore", "complete=\(complete) has_session_hint=\(mayBeSignedIn)")
        for callback in flight.waiters { callback() }
    }

    private nonisolated static var key: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "io.github.yc2334756386.douglass.session",
            kSecAttrAccount as String: "website"
        ]
    }

    private nonisolated static func belongsToWebsite(_ domain: String) -> Bool {
        domain == "douyin.com" || domain.hasSuffix(".douyin.com")
    }

    private nonisolated static func unexpired(_ cookie: HTTPCookie) -> Bool {
        cookie.expiresDate.map { $0 > Date() } ?? true
    }

    private nonisolated static func hasSession(_ cookies: [HTTPCookie]) -> Bool {
        cookies.contains {
            belongsToWebsite($0.domain) && $0.name == "sessionid" && !$0.value.isEmpty && unexpired($0)
        }
    }

    private nonisolated static func cookieKey(_ cookie: HTTPCookie) -> [String] {
        [cookie.domain, cookie.path, cookie.name]
    }

    private nonisolated static func readBackup() -> Backup {
        var query = key
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        guard status == errSecSuccess, let data = value as? Data,
              let records = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else {
            return Backup(status: status, cookies: [])
        }
        let cookies = records.compactMap { record -> HTTPCookie? in
            guard let domain = record["domain"] as? String, belongsToWebsite(domain),
                  let name = record["name"] as? String, let value = record["value"] as? String else { return nil }
            var properties: [HTTPCookiePropertyKey: Any] = [
                .name: name, .value: value, .domain: domain, .path: record["path"] as? String ?? "/"
            ]
            if let expires = record["expires"] as? Double {
                let date = Date(timeIntervalSince1970: expires)
                guard date > Date() else { return nil }
                properties[.expires] = date
            }
            if (record["secure"] as? Bool) == true { properties[.secure] = "TRUE" }
            if (record["httpOnly"] as? Bool) == true { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
            if let sameSite = record["sameSite"] { properties[HTTPCookiePropertyKey("SameSite")] = sameSite }
            return HTTPCookie(properties: properties)
        }
        return Backup(status: status, cookies: cookies)
    }

    private nonisolated static func writeBackup(_ cookies: [HTTPCookie]) -> OSStatus {
        let records = cookies.filter { belongsToWebsite($0.domain) && unexpired($0) }.map { cookie in
            var record: [String: Any] = [
                "name": cookie.name, "value": cookie.value, "domain": cookie.domain, "path": cookie.path,
                "secure": cookie.isSecure, "httpOnly": cookie.isHTTPOnly
            ]
            record["sameSite"] = cookie.properties?[HTTPCookiePropertyKey("SameSite")]
            record["expires"] = cookie.expiresDate?.timeIntervalSince1970
            return record
        }
        guard let data = try? JSONSerialization.data(withJSONObject: records) else { return errSecParam }
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
        guard status == errSecItemNotFound else { return status }
        return SecItemAdd(key.merging(attributes) { _, new in new } as CFDictionary, nil)
    }
}
