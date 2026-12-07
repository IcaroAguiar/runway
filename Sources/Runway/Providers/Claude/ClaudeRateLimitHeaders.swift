import CryptoKit
import Foundation

extension ClaudeUsageMapper {
    /// Maps the unified rate-limit headers of a probe response into the same Session and Weekly lines the
    /// usage endpoint produces. The headers carry `utilization` as a 0-1 fraction and `reset` as epoch
    /// seconds; they are re-expressed as the usage payload's `five_hour` / `seven_day` windows and run
    /// through `mapUsageResponse`, so labels, percent formatting and reset handling cannot drift.
    /// Headers are read on any status (a genuine 429 still carries them); a window whose utilization
    /// header is missing or malformed yields no line.
    static func mapRateLimitHeaders(
        _ response: HTTPResponse,
        credentials: ClaudeOAuth,
        now: Date = Date()
    ) -> ClaudeMappedUsage {
        var body: [String: Any] = [:]
        for (key, window) in [("five_hour", "5h"), ("seven_day", "7d")] {
            guard let raw = response.header("anthropic-ratelimit-unified-\(window)-utilization"),
                  let fraction = Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)),
                  fraction.isFinite
            else { continue }
            var entry: [String: Any] = ["utilization": (fraction * 10_000).rounded() / 100]
            if let reset = response.header("anthropic-ratelimit-unified-\(window)-reset")
                .flatMap({ Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }),
               reset.isFinite
            {
                entry["resets_at"] = reset
            }
            body[key] = entry
        }
        let synthesized = HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: (try? JSONSerialization.data(withJSONObject: body)) ?? Data("{}".utf8)
        )
        // The synthesized 200 with an object body cannot fail; keep the plan-only result as the
        // defensive answer rather than crash.
        return (try? mapUsageResponse(synthesized, credentials: credentials, now: now))
            ?? ClaudeMappedUsage(
                plan: formatPlan(subscriptionType: credentials.subscriptionType, rateLimitTier: credentials.rateLimitTier),
                lines: []
            )
    }
}

/// The last result of the long-lived token's rate-limit header probe. Each probe is a real (tiny)
/// model call that also counts as activity in the 5-hour window, so a card probes at most once per
/// `probeInterval` and serves the last answer in between, with the limits' real fetch time on it.
/// Kept apart from `ClaudeLiveUsageCache`: that one resets on every login change, and the
/// refresh loop visits an expired stored login before this candidate on each cycle.
struct ClaudeHeaderLimitsCache {
    static let probeInterval: TimeInterval = 15 * 60

    private var tokenFingerprint: Data?
    /// The last clean header result, kept for a failed probe to fall back on.
    private(set) var lastGood: ClaudeMappedUsage?
    private var served: ClaudeMappedUsage?
    private var nextProbeAt: Date?

    /// A different token is a different account: nothing carries over.
    mutating func activate(for accessToken: String) {
        let fingerprint = Data(SHA256.hash(data: Data(accessToken.utf8)))
        guard tokenFingerprint != fingerprint else { return }
        tokenFingerprint = fingerprint
        lastGood = nil
        served = nil
        nextProbeAt = nil
    }

    /// The answer to serve instead of probing, while the throttle window is open.
    func servedWithinWindow(at now: Date) -> ClaudeMappedUsage? {
        guard let nextProbeAt, now < nextProbeAt else { return nil }
        return served
    }

    /// Records an answered probe. `fresh` is a clean header result and becomes the fallback.
    mutating func record(served: ClaudeMappedUsage, fresh: Bool, at now: Date) {
        if fresh { lastGood = served }
        self.served = served
        nextProbeAt = now.addingTimeInterval(Self.probeInterval)
    }
}
