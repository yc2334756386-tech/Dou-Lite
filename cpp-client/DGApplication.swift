import AVFoundation
import CoreText
import Security
import UIKit

@objc(DGScene)
final class DGScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        self.window = window
        window.overrideUserInterfaceStyle = DGSwiftPreferredStyle()
        DGSwiftStyleSurface(window, false)
        window.rootViewController = DGSwiftMakeFeedController()
        window.makeKeyAndVisible()
        DGSwiftApplyRefreshRate()
    }

    func sceneWillResignActive(_ scene: UIScene) {
        DGSwiftSaveNavigationResume(window)
        DGSwiftLogLifecycle("scene.inactive")
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        DGSwiftStopAppNews()
        DGSwiftLogLifecycle("scene.background")
    }

    func sceneWillEnterForeground(_ scene: UIScene) {
        DGSwiftLogLifecycle("scene.entering_foreground")
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        DGSwiftLogLifecycle("scene.active")
        DGSwiftStartAppNews(window)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        DGSwiftStopAppNews()
        DGSwiftLogLifecycle("scene.disconnected")
    }
}

@main
@objc(DGApplication)
final class DGApplication: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        removeRetiredInstallerData()
        UISegmentedControl.appearance().selectedSegmentTintColor = DGSwiftSelectedControlColor()

        let preferences = UserDefaults.standard
        preferences.removeObject(forKey: "douglass.account.preview")
        let migration = "douglass.migration.v07refit"
        let firstInstall = !preferences.bool(forKey: migration)
        DGSwiftPrepareProjectPrompt(firstInstall)
        if firstInstall {
            let pointsKey = "douglass.animation.points"
            let oldPoints = preferences.array(forKey: pointsKey)
            if oldPoints == nil || (oldPoints as? [Double]) == [0.25, 0.1, 0.25, 1] {
                preferences.set([0.16, 1, 0.3, 1], forKey: pointsKey)
            }
            let speedKey = "douglass.animation.speed"
            let speed = preferences.double(forKey: speedKey)
            if preferences.object(forKey: speedKey) == nil || abs(speed - 1) < 0.001 || abs(speed - 0.9) < 0.001 {
                preferences.set(0.8, forKey: speedKey)
            }
            preferences.removeObject(forKey: "douglass.comments.write")
            preferences.set(true, forKey: migration)
        }

        DGSwiftStartDiagnostics()
        DGSwiftSession.shared.restore(completion: nil)
        DGSwiftRestoreFeedScope()
        URLCache.shared = URLCache(memoryCapacity: 12 * 1024 * 1024, diskCapacity: 256 * 1024 * 1024,
                                   diskPath: "douglass-images")
        DGSwiftConfigureVideoAudio()
        try? AVAudioSession.sharedInstance().setActive(true)
        registerLocalFonts()
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options connectionOptions: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Default", sessionRole: session.role)
        configuration.delegateClass = DGScene.self
        return configuration
    }

    func applicationWillTerminate(_ application: UIApplication) {
        DGSwiftLogLifecycle("app.terminate_callback")
    }

    private func registerLocalFonts() {
        let files = FileManager.default
        guard let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let fonts = support.appendingPathComponent("Fonts")
        for file in (try? files.contentsOfDirectory(at: fonts, includingPropertiesForKeys: nil)) ?? [] {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        }
    }

    private func removeRetiredInstallerData() {
        let preferences = UserDefaults.standard
        let migration = "douglass.migration.retiredInstaller"
        guard !preferences.bool(forKey: migration) else { return }

        for account in ["identity", "install-code"] {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: "douglass.update.signing",
                kSecAttrAccount as String: account
            ]
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { return }
        }

        let files = FileManager.default
        guard let support = files.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        let folder = support.appendingPathComponent("DouLiteUpdates", isDirectory: true)
        do {
            try files.removeItem(at: folder)
        } catch {
            let failure = error as NSError
            guard failure.domain == NSCocoaErrorDomain && failure.code == CocoaError.fileNoSuchFile.rawValue else { return }
        }
        preferences.set(true, forKey: migration)
    }
}
