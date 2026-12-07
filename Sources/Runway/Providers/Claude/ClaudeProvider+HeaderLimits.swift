import Foundation

extension ClaudeProvider {
    /// Session and Weekly limits for a long-lived token, read from the rate-limit headers of a one-token
    /// probe (`ClaudeUsageClient.probeRateLimits`). Throttled to one probe per
    /// `ClaudeHeaderLimitsCache.probeInterval`; in between, and when the probe fails without a clean
    /// answer, the last result is served with its real fetch time. A 401/403 means the token is bad and
    /// reports the usual login-renewal notice.
    func fetchHeaderLimits(state: ClaudeCredentialState) async throws -> ClaudeMappedUsage {
        let credentials = state.displayOAuth
        let accessToken = state.oauth.accessToken ?? ""
        headerLimitsCache.activate(for: accessToken)

        let currentTime = now()
        if var served = headerLimitsCache.servedWithinWindow(at: currentTime) {
            AppLog.info(LogTag.plugin("claude"), "header limits throttled; serving last probe")
            served.plan = Self.plan(for: credentials)
            return served
        }

        let response: HTTPResponse
        do {
            response = try await usageClient.probeRateLimits(
                accessToken: accessToken,
                messagesURL: try authStore.messagesEndpoint()
            )
        } catch let error as ClaudeAuthError {
            throw error
        } catch {
            guard var lastGood = headerLimitsCache.lastGood else {
                throw ClaudeUsageError.connectionFailed
            }
            AppLog.warn(LogTag.plugin("claude"), "header limits probe failed; serving last-good limits")
            lastGood.plan = Self.plan(for: credentials)
            return lastGood
        }

        if ProviderAuthRetry.isAuthFailure(response) {
            AppLog.warn(LogTag.auth("claude"), "\(state.source.label) unauthorized (\(response.statusCode)); the token needs replacing")
            throw ClaudeAuthError.loginRenewalRequired
        }

        var mapped = ClaudeUsageMapper.mapRateLimitHeaders(response, credentials: credentials, now: currentTime)
        if !mapped.lines.isEmpty {
            mapped.limitsFetchedAt = currentTime
            headerLimitsCache.record(served: mapped, fresh: true, at: currentTime)
            return mapped
        }

        // No limits in the answer. A bare 429 is Anthropic limiting the probe itself: hold off for the
        // throttle window and show the last-good limits (or the plain badge) under the rate-limit notice.
        if response.statusCode == 429 {
            let retryAfterSeconds = ClaudeUsageMapper.parseRetryAfterSeconds(response, now: currentTime)
            var limited: ClaudeMappedUsage
            if var lastGood = headerLimitsCache.lastGood {
                lastGood.plan = Self.plan(for: credentials)
                lastGood.lines.append(ClaudeUsageMapper.rateLimitedNote(retryAfterSeconds: retryAfterSeconds))
                lastGood.warning = ClaudeUsageMapper.rateLimitedWarning(retryAfterSeconds: retryAfterSeconds)
                lastGood.warningAction = .wait
                limited = lastGood
            } else {
                limited = ClaudeUsageMapper.rateLimitedUsage(credentials: credentials, retryAfterSeconds: retryAfterSeconds)
            }
            AppLog.warn(LogTag.plugin("claude"), "header limits probe rate limited without limit headers")
            headerLimitsCache.record(served: limited, fresh: false, at: currentTime)
            return limited
        }

        // Any other failure is not cached, so the next cycle probes again; a 2xx that simply lacks the
        // headers is an honest "no limits" answer and is throttled like any other.
        guard (200..<300).contains(response.statusCode) else {
            guard var lastGood = headerLimitsCache.lastGood else {
                throw ClaudeUsageError.requestFailed(response.statusCode)
            }
            AppLog.warn(LogTag.plugin("claude"), "header limits probe failed (\(response.statusCode)); serving last-good limits")
            lastGood.plan = Self.plan(for: credentials)
            return lastGood
        }
        AppLog.warn(LogTag.plugin("claude"), "header limits probe returned no rate-limit headers")
        headerLimitsCache.record(served: mapped, fresh: false, at: currentTime)
        return mapped
    }

    private static func plan(for credentials: ClaudeOAuth) -> String? {
        ClaudeUsageMapper.formatPlan(
            subscriptionType: credentials.subscriptionType,
            rateLimitTier: credentials.rateLimitTier
        )
    }
}
