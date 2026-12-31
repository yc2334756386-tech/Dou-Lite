import Foundation

@MainActor
@objc(DGAccountProfile)
public final class DGAccountProfile: NSObject {
    public typealias Reply = (NSDictionary?, String?) -> Void
    public typealias Lookup = (Int, Bool, @escaping Reply) -> Void

    private static let freshness: TimeInterval = 60
    private let now: () -> Date
    private let schedule: (TimeInterval, @escaping () -> Void) -> Void
    private var checkedAt: Date?
    private var lookupID = 0
    private var waiters: [Reply] = []
    private var allowsVerification = false

    @objc public private(set) var verifiedProfile: NSDictionary?
    @objc public var didChange: (() -> Void)?
    @objc public var isChecking: Bool { !waiters.isEmpty }

    public override convenience init() {
        self.init(now: Date.init, schedule: { seconds, action in
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { action() }
        })
    }

    init(now: @escaping () -> Date,
         schedule: @escaping (TimeInterval, @escaping () -> Void) -> Void) {
        self.now = now
        self.schedule = schedule
        super.init()
    }

    @objc public var needsRefresh: Bool {
        guard verifiedProfile != nil, let checkedAt else { return true }
        let age = now().timeIntervalSince(checkedAt)
        return age < 0 || age >= Self.freshness
    }

    @objc(readUsing:quiet:completion:)
    public func read(using lookup: @escaping Lookup, quiet: Bool, completion: @escaping Reply) {
        if !needsRefresh, let verifiedProfile {
            completion(verifiedProfile, nil)
            return
        }
        waiters.append(completion)
        allowsVerification = allowsVerification || !quiet
        guard waiters.count == 1 else { return }

        lookupID += 1
        let id = lookupID
        verifiedProfile = nil
        checkedAt = nil
        didChange?()
        schedule(30) { [weak self] in
            guard let self, lookupID == id else { return }
            finish(nil, error: "账号状态暂未确认，请稍后重试")
        }
        attempt(lookup, id: id, number: 0)
    }

    @objc public func markForRefresh() { checkedAt = nil }

    @objc(cancelWithError:)
    public func cancel(error: String) {
        finish(nil, error: error)
    }

    @objc(resetSignedOut:)
    public func reset(signedOut: Bool) {
        let wasChecking = isChecking
        verifiedProfile = signedOut ? ["loggedIn": false, "authConfirmed": true] : nil
        checkedAt = signedOut ? now() : nil
        finish(nil, error: "账号状态已变化，请刷新")
        if !wasChecking { didChange?() }
    }

    private func attempt(_ lookup: @escaping Lookup, id: Int, number: Int) {
        lookup(number, !allowsVerification) { [weak self] profile, error in
            guard let self, lookupID == id else { return }
            if let profile, error == nil {
                finish(profile, error: nil)
                return
            }
            guard number < 2 else {
                finish(nil, error: "账号状态暂未确认，请稍后重试")
                return
            }
            schedule(TimeInterval(number + 1)) { [weak self] in
                guard let self, lookupID == id else { return }
                attempt(lookup, id: id, number: number + 1)
            }
        }
    }

    private func finish(_ profile: NSDictionary?, error: String?) {
        lookupID += 1
        let callbacks = waiters
        waiters.removeAll()
        allowsVerification = false
        if let profile {
            verifiedProfile = profile
            checkedAt = now()
        }
        if !callbacks.isEmpty { didChange?() }
        for callback in callbacks { callback(profile, error) }
    }
}
