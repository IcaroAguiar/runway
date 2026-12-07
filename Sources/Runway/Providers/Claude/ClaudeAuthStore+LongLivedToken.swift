import Foundation

/// Runway's own Keychain item for accounts that cannot keep a `user:profile` login: a long-lived
/// `claude setup-token` token (`user:inference` only). The usage endpoint rejects it, but a tiny
/// Messages call with it returns the session and weekly windows in rate-limit headers
/// (`ClaudeUsageClient.probeRateLimits`). Runway only ever reads the item; the user creates it
/// (see `docs/providers/claude.md`).
struct LongLivedTokenLoad: Sendable {
    var candidate: ClaudeCredentialState?
    var accessStatus: ClaudeKeychainAccessStatus
}

extension ClaudeAuthStore {
    static let longLivedTokenServiceBase = "Runway Claude OAuth token"

    /// `Runway Claude OAuth token` for the standard card, `…-<hash8>` for a `CLAUDE_CONFIG_DIR` card,
    /// where `<hash8>` is the suffix Claude Code uses for that card's own keychain item.
    func longLivedTokenService() -> String {
        switch scope {
        case .standard:
            Self.longLivedTokenServiceBase
        case .configDir(_, let keychainLiteral):
            "\(Self.longLivedTokenServiceBase)-\(Self.hashSuffix(keychainLiteral))"
        }
    }

    /// Reads the token item with the same discipline as Claude Code's own items: an automatic refresh
    /// never asks for Keychain interaction, a pending read is the neutral connect state, and only a
    /// manual refresh performs the explicit in-process read. A missing item is no footprint at all.
    /// `base` lends the display plan from the preferred stored login; with none, the state file's
    /// current plan stands in. The token itself is never logged.
    func loadLongLivedToken(
        allowInteraction: Bool,
        base: ClaudeCredentialState?,
        includeProfileTier: Bool
    ) -> LongLivedTokenLoad {
        let service = longLivedTokenService()
        var accessStatus: ClaudeKeychainAccessStatus = .resolved
        let value: String?
        var readUnavailable = false
        if allowInteraction {
            do {
                value = try keychain.readGenericPasswordForCurrentUserAllowingUserInteraction(service: service)
            } catch {
                value = nil
                readUnavailable = true
            }
        } else {
            switch keychain.readGenericPasswordForCurrentUserWithoutUserInteraction(service: service) {
            case .value(let text):
                value = text
            case .missing:
                value = nil
            case .unavailable:
                value = nil
                readUnavailable = true
            }
        }
        if readUnavailable {
            // The read's recorded category wins; the attributes-only probe is the fallback, and a
            // provably absent item leaves no footprint.
            let failure: KeychainReadFailure?
            switch keychain.lastReadFailureForCurrentUser(service: service) {
            case .some(let recorded):
                failure = recorded
            case nil:
                switch keychain.genericPasswordForCurrentUserExists(service: service) {
                case true?: failure = .manualReadDeferred
                case nil: failure = .unreadable
                case false?: failure = nil
                }
            }
            if let failure {
                accessStatus.record(failure)
                AppLog.info(LogTag.auth("claude"), "long-lived token unavailable (\(accessStatus))")
            }
            return LongLivedTokenLoad(candidate: nil, accessStatus: accessStatus)
        }
        guard let token = value?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
            return LongLivedTokenLoad(candidate: nil, accessStatus: accessStatus)
        }
        AppLog.debug(.keychain, "read hit service=\(service)")

        var candidate = ClaudeCredentialState(
            oauth: ClaudeOAuth(
                accessToken: token,
                subscriptionType: base?.oauth.subscriptionType,
                rateLimitTier: base?.oauth.rateLimitTier
            ),
            source: .longLivedToken,
            inferenceOnly: false,
            profileSubscriptionType: base?.profileSubscriptionType,
            profileRateLimitTier: base?.profileRateLimitTier
        )
        if base == nil, includeProfileTier,
           let plan = ClaudeProfilePlanReader(environment: environment, files: files, scope: scope).read()?.plan
        {
            candidate.profileSubscriptionType = plan.subscriptionType
            candidate.profileRateLimitTier = plan.rateLimitTier
        }
        return LongLivedTokenLoad(candidate: candidate, accessStatus: accessStatus)
    }
}
