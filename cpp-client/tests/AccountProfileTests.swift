import Foundation

@main
struct AccountProfileTests {
    @MainActor
    static func main() {
        var now = Date(timeIntervalSince1970: 100)
        var scheduled: [(TimeInterval, () -> Void)] = []
        let account = DGAccountProfile(now: { now }, schedule: { seconds, action in
            scheduled.append((seconds, action))
        })
        var requests: [(Int, Bool, DGAccountProfile.Reply)] = []
        let lookup: DGAccountProfile.Lookup = { attempt, quiet, reply in
            requests.append((attempt, quiet, reply))
        }
        let signedIn: NSDictionary = ["loggedIn": true, "uid": "123", "sec": "test"]
        let expired: NSDictionary = ["loggedIn": false, "authConfirmed": true, "authenticationExpired": true]

        var home: NSDictionary?
        var comments: NSDictionary?
        account.read(using: lookup, quiet: true) { home = $0; precondition($1 == nil) }
        account.read(using: lookup, quiet: true) { comments = $0; precondition($1 == nil) }
        precondition(requests.count == 1 && account.isChecking && account.verifiedProfile == nil)
        requests[0].2(signedIn, nil)
        precondition(home === signedIn && comments === signedIn && !account.isChecking)
        account.read(using: lookup, quiet: true) { profile, error in
            precondition(profile === signedIn && error == nil)
        }
        precondition(requests.count == 1)

        now.addTimeInterval(3600)
        precondition(account.needsRefresh)
        home = nil
        comments = nil
        account.read(using: lookup, quiet: true) { home = $0; precondition($1 == nil) }
        account.read(using: lookup, quiet: true) { comments = $0; precondition($1 == nil) }
        precondition(account.verifiedProfile == nil && requests.count == 2)
        requests[1].2(nil, "暂时无法确认")
        precondition(account.isChecking && account.verifiedProfile == nil)
        scheduled.first { $0.0 == 1 }?.1()
        precondition(requests.count == 3 && requests[2].0 == 1)
        requests[2].2(expired, nil)
        precondition(home === expired && comments === expired && account.verifiedProfile === expired)

        account.markForRefresh()
        account.read(using: lookup, quiet: true) { profile, error in
            precondition(profile == nil && error != nil)
        }
        precondition(requests.count == 4)
        account.reset(signedOut: true)
        requests[3].2(signedIn, nil)
        precondition((account.verifiedProfile?["loggedIn"] as? Bool) == false)
        print("Shared account confirmation, foreground refresh, and stale callback checks passed")
    }
}
