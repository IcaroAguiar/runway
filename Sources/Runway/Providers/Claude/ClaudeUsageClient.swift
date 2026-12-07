import Foundation

enum ClaudeUsageError: Error, LocalizedError, Equatable {
    case connectionFailed
    case invalidResponse
    case requestFailed(Int)

    var errorDescription: String? {
        switch self {
        case .connectionFailed:
            return ProviderUsageErrorText.connectionFailed
        case .invalidResponse:
            return ProviderUsageErrorText.invalidResponse
        case .requestFailed(let statusCode):
            return ProviderUsageErrorText.requestFailed(statusCode: statusCode)
        }
    }
}

/// Read-only client for Claude's usage endpoint. Token rotation lives elsewhere and under strict
/// guards (`ClaudeTokenRenewal`): a second process refreshing a still-valid token can trip the
/// server's reuse detection, so only an already-expired token is ever renewed, and the rotated
/// credential is always written back to Claude Code's own store.
struct ClaudeUsageClient: Sendable {
    /// The Claude Code version the usage and probe requests present themselves as.
    static let cliVersion = "2.1.294"
    static let cliUserAgent = "claude-cli/\(cliVersion) (external, cli)"
    /// The cheapest model for the one-token rate-limit probe.
    static let probeModel = "claude-haiku-5-5"
    static let probeTimeout: TimeInterval = 15
    private static let claudeCodeSystemPrompt = "You are Claude Code, Anthropic's official CLI for Claude."

    var httpClient: HTTPClient

    init(httpClient: HTTPClient = URLSessionHTTPClient()) {
        self.httpClient = httpClient
    }

    /// `GET /api/oauth/usage`, the plain usage read Claude Code makes for its own usage display.
    func fetchUsage(accessToken: String, usageURL: URL) async throws -> HTTPResponse {
        try await sendUsageRequest(url: usageURL, accessToken: accessToken)
    }

    /// `GET /api/oauth/usage?cedar_ember=1&skip_spend=1`, the exact request Claude Code makes when
    /// checking for usage-limit reset grants (`cedar_ember`). Anthropic rate-limits this variant
    /// aggressively when polled on every refresh, so `ClaudeProvider` asks at most once an hour.
    /// The User-Agent follows Claude Code's own `claude-cli/<version> (external, cli)` format
    /// because Anthropic gates grant eligibility by client surface.
    func fetchResetGrants(accessToken: String, usageURL: URL) async throws -> HTTPResponse {
        try await sendUsageRequest(url: Self.resetGrantsURL(usageURL), accessToken: accessToken)
    }

    /// `POST /v1/messages?beta=true` with a one-token Haiku call, made only for its rate-limit response
    /// headers (`anthropic-ratelimit-unified-*`), which a long-lived `user:inference` token can read even
    /// though it 403s on the usage endpoint. Anthropic answers a bare 429 without the Claude Code system
    /// prompt, beta flags and User-Agent, so the request carries all three. Callers parse the headers
    /// on any status: a genuine limit still reports them. Each call counts as activity in the 5-hour
    /// window, so `ClaudeProvider` probes at most once per `ClaudeHeaderLimitsCache.probeInterval`.
    func probeRateLimits(accessToken: String, messagesURL: URL) async throws -> HTTPResponse {
        let body: [String: Any] = [
            "model": Self.probeModel,
            "max_tokens": 1,
            "system": [["type": "text", "text": Self.claudeCodeSystemPrompt]],
            "messages": [["role": "user", "content": "quota"]]
        ]
        return try await httpClient.send(
            HTTPRequest(
                method: "POST",
                url: messagesURL,
                headers: [
                    "Authorization": "Bearer \(accessToken.trimmingCharacters(in: .whitespacesAndNewlines))",
                    "anthropic-version": "2023-06-01",
                    "anthropic-beta": "oauth-2025-04-20,claude-code-20250219",
                    "Content-Type": "application/json",
                    "User-Agent": Self.cliUserAgent,
                    "x-app": "cli"
                ],
                body: try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys]),
                timeout: Self.probeTimeout
            )
        )
    }

    static func resetGrantsURL(_ usageURL: URL) -> URL {
        guard var components = URLComponents(url: usageURL, resolvingAgainstBaseURL: false) else { return usageURL }
        components.queryItems = (components.queryItems ?? []) + [
            URLQueryItem(name: "cedar_ember", value: "1"),
            URLQueryItem(name: "skip_spend", value: "1")
        ]
        return components.url ?? usageURL
    }

    private func sendUsageRequest(url: URL, accessToken: String) async throws -> HTTPResponse {
        try await httpClient.send(
            HTTPRequest(
                method: "GET",
                url: url,
                headers: [
                    "Authorization": "Bearer \(accessToken.trimmingCharacters(in: .whitespacesAndNewlines))",
                    "Accept": "application/json",
                    "Content-Type": "application/json",
                    "anthropic-beta": "oauth-2025-04-20",
                    "User-Agent": Self.cliUserAgent
                ],
                timeout: 10
            )
        )
    }
}
