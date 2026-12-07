import XCTest
@testable import Runway

/// Accounts that cannot keep a `user:profile` login run Claude Code with a `claude setup-token` token
/// (`user:inference` only). Runway reads such a token from its own Keychain item and gets the Session /
/// Weekly windows from the rate-limit headers of a one-token probe. It is the LAST candidate: a
/// working profile login still wins, and every Keychain read follows the non-interactive rules.
final class ClaudeLongLivedTokenTests: XCTestCase {
    private static let probeHeaders: [String: String] = [
        "anthropic-ratelimit-unified-status": "allowed",
        "anthropic-ratelimit-unified-5h-status": "allowed",
        "anthropic-ratelimit-unified-5h-utilization": "0.06",
        "anthropic-ratelimit-unified-5h-reset": "1796660400",
        "anthropic-ratelimit-unified-7d-status": "allowed",
        "anthropic-ratelimit-unified-7d-utilization": "0.74",
        "anthropic-ratelimit-unified-7d-reset": "1796698800",
        "anthropic-ratelimit-unified-representative-claim": "five_hour",
        "anthropic-ratelimit-unified-overage-status": "rejected",
        "anthropic-ratelimit-unified-fallback-percentage": "0.5"
    ]
    private static let token = "sk-ant-oat01-setup-token"
    private static let configDir = "/Users/icaroaguiar/.claude-work"
    private static let t0 = Date(timeIntervalSince1970: 1_796_600_000)
    private static let ok = HTTPResponse(statusCode: 200, headers: probeHeaders, body: Data("{}".utf8))

    // MARK: Mapping and request

    func testMapsUnifiedHeadersIntoTheSameSessionAndWeeklyLines() throws {
        let mapped = ClaudeUsageMapper.mapRateLimitHeaders(
            Self.ok,
            credentials: ClaudeOAuth(subscriptionType: "max", rateLimitTier: "default_claude_max_5x"),
            now: Self.t0
        )

        XCTAssertEqual(mapped.lines.map(\.label), ["Session", "Weekly"])
        let session = try XCTUnwrap(Self.progress(mapped.lines, "Session"))
        XCTAssertEqual(session.used, 6, accuracy: 0.0001)
        XCTAssertEqual(session.limit, 100)
        XCTAssertEqual(try XCTUnwrap(session.resetsAt).timeIntervalSince1970, 1_796_660_400, accuracy: 1)
        XCTAssertEqual(session.periodDurationMs, ClaudeUsageMapper.sessionPeriodMs)
        let weekly = try XCTUnwrap(Self.progress(mapped.lines, "Weekly"))
        XCTAssertEqual(weekly.used, 74, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(weekly.resetsAt).timeIntervalSince1970, 1_796_698_800, accuracy: 1)
        XCTAssertEqual(weekly.periodDurationMs, ClaudeUsageMapper.weeklyPeriodMs)
        XCTAssertEqual(mapped.plan, "Max")
    }

    func testMissingOrMalformedHeadersYieldNoLinesAndNoCrash() {
        let none = ClaudeUsageMapper.mapRateLimitHeaders(
            HTTPResponse(statusCode: 200, headers: [:], body: Data()),
            credentials: ClaudeOAuth()
        )
        XCTAssertTrue(none.lines.isEmpty)

        let partial = ClaudeUsageMapper.mapRateLimitHeaders(
            HTTPResponse(statusCode: 200, headers: [
                "anthropic-ratelimit-unified-5h-utilization": "not-a-number",
                "anthropic-ratelimit-unified-7d-utilization": "0.5"
            ], body: Data()),
            credentials: ClaudeOAuth()
        )
        XCTAssertEqual(partial.lines.map(\.label), ["Weekly"], "a window with no usable utilization has no line")
        XCTAssertNil(Self.progress(partial.lines, "Weekly")?.resetsAt)
    }

    func testHeadersAreReadOnAGenuineRateLimitResponseToo() {
        var headers = Self.probeHeaders
        headers["anthropic-ratelimit-unified-5h-utilization"] = "1.0"
        let mapped = ClaudeUsageMapper.mapRateLimitHeaders(
            HTTPResponse(statusCode: 429, headers: headers, body: Data()),
            credentials: ClaudeOAuth()
        )
        XCTAssertEqual(Self.progress(mapped.lines, "Session")?.used, 100)
    }

    func testProbeRequestCarriesTheClaudeCodeIdentityAndAOneTokenBody() async throws {
        let http = FakeHTTPClient(response: Self.ok)

        _ = try await ClaudeUsageClient(httpClient: http).probeRateLimits(
            accessToken: " \(Self.token)\n",
            messagesURL: URL(string: "https://api.anthropic.com/v1/messages?beta=true")!
        )

        let request = try XCTUnwrap(http.requests.first)
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.url.absoluteString, "https://api.anthropic.com/v1/messages?beta=true")
        XCTAssertEqual(request.timeout, 15)
        XCTAssertEqual(request.headers["Authorization"], "Bearer \(Self.token)")
        XCTAssertEqual(request.headers["anthropic-version"], "2023-06-01")
        XCTAssertEqual(request.headers["anthropic-beta"], "oauth-2025-04-20,claude-code-20250219")
        XCTAssertEqual(request.headers["Content-Type"], "application/json")
        XCTAssertEqual(request.headers["User-Agent"], ClaudeUsageClient.cliUserAgent)
        XCTAssertTrue(ClaudeUsageClient.cliUserAgent.hasPrefix("claude-cli/"))
        XCTAssertTrue(ClaudeUsageClient.cliUserAgent.hasSuffix(" (external, cli)"))
        XCTAssertEqual(request.headers["x-app"], "cli")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.body)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, ClaudeUsageClient.probeModel)
        XCTAssertEqual(body["max_tokens"] as? Int, 1)
        let system = try XCTUnwrap(body["system"] as? [[String: String]])
        XCTAssertEqual(system.first?["text"], "You are Claude Code, Anthropic's official CLI for Claude.")
    }

    // MARK: Keychain item and candidate order

    func testTokenServiceNamesUseClaudeCodesHashSuffix() {
        func service(_ literal: String?) -> String {
            ClaudeAuthStore(
                environment: FakeEnvironment(),
                files: FakeFiles(),
                keychain: FakeKeychain(),
                scope: literal.map { .configDir(path: $0, keychainLiteral: $0) } ?? .standard
            ).longLivedTokenService()
        }
        XCTAssertEqual(service(nil), "Runway Claude OAuth token")
        XCTAssertEqual(service("/Users/icaroaguiar/.claude-work"), "Runway Claude OAuth token-b93c51a7")
        XCTAssertEqual(service("/Users/icaroaguiar/.claude-star"), "Runway Claude OAuth token-be359676")
        XCTAssertEqual(
            service("/Users/icaroaguiar/.claude-work"),
            "Runway Claude OAuth token-" + ClaudeAuthStore.scopedKeychainServiceName(
                forConfigDirLiteral: "/Users/icaroaguiar/.claude-work", environment: FakeEnvironment()
            ).suffix(8)
        )
    }

    func testTokenCandidateComesLastAndDoesNotChangeFootprint() {
        let keychain = TokenItemKeychain(items: ["Runway Claude OAuth token": " \(Self.token)\n"])
        let store = ClaudeAuthStore(
            environment: FakeEnvironment(),
            files: FakeFiles(["~/.claude/.credentials.json": Self.profileLogin(access: "login-at")]),
            keychain: keychain
        )

        let candidates = store.loadCredentialSet().candidates
        XCTAssertEqual(candidates.map(\.oauth.accessToken), ["login-at", Self.token])
        XCTAssertEqual(candidates.last?.source, .longLivedToken)
        XCTAssertEqual(store.liveUsageAvailability(candidates[0]), .available)
        XCTAssertEqual(store.liveUsageAvailability(candidates[1]), .rateLimitHeaders)
        XCTAssertEqual(candidates.last?.source.label, "longLivedToken", "the log label never names the service or token")

        // The token item alone never seeds a card.
        let tokenOnly = ClaudeAuthStore(
            environment: FakeEnvironment(),
            files: FakeFiles(),
            keychain: keychain
        )
        XCTAssertEqual(tokenOnly.loadCredentialSet().candidates.map(\.source), [.longLivedToken])
        XCTAssertFalse(tokenOnly.hasCredentialFootprint())
    }

    func testEnvironmentTokenBehaviorIsUnchangedWithoutATokenItem() {
        let store = ClaudeAuthStore(
            environment: FakeEnvironment(["CLAUDE_CODE_OAUTH_TOKEN": "env-token"]),
            files: FakeFiles(),
            keychain: TokenItemKeychain()
        )
        let candidates = store.loadCredentialSet().candidates
        XCTAssertEqual(candidates.map(\.source), [.environment])
        XCTAssertEqual(store.liveUsageAvailability(candidates[0]), .inferenceOnlyToken)
    }

    // MARK: Provider fall-through

    @MainActor
    func testEmptyStoredLoginFallsThroughToTheTokenAndMapsHeaderLimits() async throws {
        let fixture = makeFixture(
            files: FakeFiles([
                Self.configDir + "/.credentials.json":
                    #"{"claudeAiOauth":{"accessToken":"","refreshToken":"","subscriptionType":"max"}}"#,
                Self.configDir + "/.claude.json":
                    #"{"oauthAccount":{"accountUuid":"a","organizationType":"claude_max","userRateLimitTier":"default_claude_max_20x"}}"#
            ]),
            keychain: TokenItemKeychain(items: [Self.tokenService: Self.token])
        )

        let snapshot = await fixture.provider.refresh()

        XCTAssertEqual(Self.session(snapshot)?.used ?? 0, 6, accuracy: 0.0001)
        XCTAssertEqual(Self.progress(snapshot.lines, "Weekly")?.used ?? 0, 74, accuracy: 0.0001)
        XCTAssertEqual(snapshot.plan, "Ultra")
        XCTAssertNil(snapshot.warning)
        XCTAssertEqual(fixture.http.requests.map(\.url.path), ["/v1/messages"])
        XCTAssertEqual(fixture.http.requests.first?.headers["Authorization"], "Bearer \(Self.token)")
        XCTAssertEqual(snapshot.refreshedAt, Self.t0)
    }

    @MainActor
    func testWorkingProfileLoginWinsAndTheTokenIsNeverProbed() async {
        let fixture = makeFixture(
            files: FakeFiles([Self.configDir + "/.credentials.json": Self.profileLogin(access: "login-at")]),
            keychain: TokenItemKeychain(items: [Self.tokenService: Self.token])
        )

        let snapshot = await fixture.provider.refresh()

        XCTAssertEqual(Self.session(snapshot)?.used, 25)
        XCTAssertTrue(fixture.http.requests.allSatisfy { $0.url.path != "/v1/messages" })
    }

    @MainActor
    func testExpiredLoginWithRenewalDisabledFallsThroughToTheToken() async {
        let fixture = makeFixture(
            files: FakeFiles([Self.configDir + "/.credentials.json": Self.profileLogin(access: "stale-at", expiresAt: 1)]),
            keychain: TokenItemKeychain(items: [Self.tokenService: Self.token])
        )

        let snapshot = await fixture.provider.refresh()

        XCTAssertEqual(Self.session(snapshot)?.used ?? 0, 6, accuracy: 0.0001)
        XCTAssertNil(snapshot.warning)
        XCTAssertTrue(fixture.http.requests.allSatisfy { $0.url.path != "/api/oauth/usage" })
        XCTAssertTrue(fixture.tokenEndpoint.requests.isEmpty, "renewal is disabled; the token endpoint is never contacted")
    }

    @MainActor
    func testLoginWithoutProfileScopeFallsThroughToTheToken() async {
        let fixture = makeFixture(
            files: FakeFiles([
                Self.configDir + "/.credentials.json":
                    #"{"claudeAiOauth":{"accessToken":"inference-at","scopes":["user:inference"]}}"#
            ]),
            keychain: TokenItemKeychain(items: [Self.tokenService: Self.token])
        )

        let snapshot = await fixture.provider.refresh()

        XCTAssertEqual(Self.session(snapshot)?.used ?? 0, 6, accuracy: 0.0001)
        XCTAssertNotEqual(snapshot.warning, ClaudeUsageMapper.missingProfileScopeWarning)
    }

    @MainActor
    func testAmbientEnvironmentTokenYieldsToTheTokenItemOnAStandardCard() async {
        let fixture = makeFixture(
            scope: .standard,
            environment: ["CLAUDE_CODE_OAUTH_TOKEN": "env-token"],
            files: FakeFiles(),
            keychain: TokenItemKeychain(items: ["Runway Claude OAuth token": Self.token])
        )

        let snapshot = await fixture.provider.refresh()

        XCTAssertEqual(Self.session(snapshot)?.used ?? 0, 6, accuracy: 0.0001)
        XCTAssertEqual(fixture.http.requests.first?.headers["Authorization"], "Bearer \(Self.token)")
    }

    @MainActor
    func testRejectedTokenSurfacesTheLoginRenewalNotice() async {
        let fixture = makeFixture(
            files: FakeFiles(),
            keychain: TokenItemKeychain(items: [Self.tokenService: Self.token]),
            probe: { _ in HTTPResponse(statusCode: 401, headers: [:], body: Data()) }
        )

        let snapshot = await fixture.provider.refresh()

        XCTAssertNil(snapshot.line(label: "Session"))
        XCTAssertEqual(snapshot.warning, ClaudeAuthError.loginRenewalRequired.localizedDescription)
        XCTAssertEqual(snapshot.loginRequired, true)
    }

    // MARK: Throttle and failure serving

    @MainActor
    func testProbeIsThrottledToOnePerFifteenMinutesAndServesTheRealFetchTime() async {
        let clock = HeaderTestClock(Self.t0)
        let fixture = makeFixture(
            files: FakeFiles(),
            keychain: TokenItemKeychain(items: [Self.tokenService: Self.token]),
            clock: clock
        )

        let first = await fixture.provider.refresh()
        clock.set(Self.t0.addingTimeInterval(14 * 60))
        let throttled = await fixture.provider.refresh()

        XCTAssertEqual(fixture.http.requests.count, 1, "no second probe inside the window")
        XCTAssertEqual(Self.session(throttled)?.used, Self.session(first)?.used)
        XCTAssertEqual(throttled.refreshedAt, Self.t0, "served limits keep their real fetch time")

        clock.set(Self.t0.addingTimeInterval(15 * 60 + 1))
        let renewed = await fixture.provider.refresh()
        XCTAssertEqual(fixture.http.requests.count, 2)
        XCTAssertEqual(renewed.refreshedAt, Self.t0.addingTimeInterval(15 * 60 + 1))
    }

    @MainActor
    func testNetworkFailureServesLastGoodLimitsAndFailsLoudlyWithoutAny() async {
        let clock = HeaderTestClock(Self.t0)
        let failing = HeaderFlag()
        let fixture = makeFixture(
            files: FakeFiles(),
            keychain: TokenItemKeychain(items: [Self.tokenService: Self.token]),
            clock: clock,
            probe: { _ in
                if failing.isSet { throw URLError(.notConnectedToInternet) }
                return Self.ok
            }
        )

        failing.set()
        let cold = await fixture.provider.refresh()
        XCTAssertEqual(cold.errorText, ProviderUsageErrorText.connectionFailed)

        failing.clear()
        _ = await fixture.provider.refresh()
        failing.set()
        clock.set(Self.t0.addingTimeInterval(20 * 60))
        let served = await fixture.provider.refresh()

        XCTAssertEqual(Self.session(served)?.used ?? 0, 6, accuracy: 0.0001)
        XCTAssertEqual(served.refreshedAt, Self.t0, "Outdated stays honest about the last real fetch")
        XCTAssertNil(served.errorText)
    }

    @MainActor
    func testBareRateLimitedProbeBacksOffForTheWindowInsteadOfRetryingEveryCycle() async {
        let fixture = makeFixture(
            files: FakeFiles(),
            keychain: TokenItemKeychain(items: [Self.tokenService: Self.token]),
            probe: { _ in HTTPResponse(statusCode: 429, headers: [:], body: Data()) }
        )

        let first = await fixture.provider.refresh()
        _ = await fixture.provider.refresh()

        XCTAssertEqual(fixture.http.requests.count, 1)
        XCTAssertNil(first.line(label: "Session"))
        XCTAssertEqual(first.warning, ClaudeUsageMapper.rateLimitedWarning(retryAfterSeconds: nil))
        XCTAssertEqual(first.warningAction, .wait)
    }

    // MARK: Keychain discipline

    @MainActor
    func testAutomaticRefreshNeverRequestsInteractionForTheTokenItemAndManualRefreshConnects() async {
        let keychain = TokenItemKeychain(
            items: [Self.tokenService: Self.token],
            deferredServices: [Self.tokenService]
        )
        let fixture = makeFixture(files: FakeFiles(), keychain: keychain)

        let automatic = await fixture.provider.refresh()

        XCTAssertEqual(
            automatic.lines.compactMap { line -> String? in
                guard case .badge(let label, let text, _, _) = line, label == "Connect" else { return nil }
                return text
            },
            [ClaudeAuthError.longLivedTokenConnectRequired.localizedDescription]
        )
        XCTAssertTrue(fixture.http.requests.isEmpty)
        XCTAssertEqual(keychain.interactiveReads, [], "automatic refresh must not touch the interactive API")
        XCTAssertFalse(keychain.nonInteractiveReads.isEmpty)

        let manual = await ProviderRefreshContext.$isManual.withValue(true) {
            await fixture.provider.refresh()
        }

        XCTAssertTrue(keychain.interactiveReads.contains(Self.tokenService), "only a manual refresh reads it")
        XCTAssertEqual(Self.session(manual)?.used ?? 0, 6, accuracy: 0.0001)
    }

    func testTokenItemIsNotReadWhileClaudeCodesOwnItemIsStillPending() {
        let claudeService = ClaudeAuthStore.scopedKeychainServiceName(
            forConfigDirLiteral: Self.configDir, environment: FakeEnvironment()
        )
        let keychain = TokenItemKeychain(
            items: [Self.tokenService: Self.token, claudeService: "{}"],
            deferredServices: [claudeService]
        )
        let store = ClaudeAuthStore(
            environment: FakeEnvironment(),
            files: FakeFiles(),
            keychain: keychain,
            scope: .configDir(path: Self.configDir, keychainLiteral: Self.configDir)
        )

        let load = store.loadCredentialSet()

        XCTAssertEqual(load.keychainAccessStatus, .connectRequired)
        XCTAssertFalse(keychain.nonInteractiveReads.contains(Self.tokenService), "no chained second dialog")
        XCTAssertTrue(load.candidates.isEmpty)
    }

    // MARK: Fixtures

    private static var tokenService: String { "Runway Claude OAuth token-b93c51a7" }

    private static func profileLogin(access: String, expiresAt: Double = 4_102_444_800_000) -> String {
        #"{"claudeAiOauth":{"accessToken":"\#(access)","refreshToken":"refresh-1","expiresAt":\#(expiresAt),"subscriptionType":"pro","scopes":["user:profile"]}}"#
    }

    private struct Fixture {
        var provider: ClaudeProvider
        var http: RoutingHTTPClient
        var tokenEndpoint: FakeHTTPClient
    }

    @MainActor
    private func makeFixture(
        scope: ClaudeCredentialScope = .configDir(path: ClaudeLongLivedTokenTests.configDir, keychainLiteral: ClaudeLongLivedTokenTests.configDir),
        environment: [String: String] = [:],
        files: FakeFiles,
        keychain: any KeychainReading,
        clock: HeaderTestClock = HeaderTestClock(ClaudeLongLivedTokenTests.t0),
        probe: @escaping @Sendable (HTTPRequest) async throws -> HTTPResponse = { _ in ClaudeLongLivedTokenTests.ok }
    ) -> Fixture {
        let http = RoutingHTTPClient { request in
            if request.url.path == "/v1/messages" { return try await probe(request) }
            if request.url.query?.contains("cedar_ember=1") == true {
                return HTTPResponse(statusCode: 200, headers: [:], body: Data("{}".utf8))
            }
            return HTTPResponse(
                statusCode: 200,
                headers: [:],
                body: Data(#"{"five_hour":{"utilization":25,"resets_at":"2099-01-01T00:00:00.000Z"}}"#.utf8)
            )
        }
        let tokenEndpoint = ClaudeTokenRenewal.rotatingTokenEndpoint()
        var renewal = ClaudeTokenRenewal.observed(tokenEndpoint: tokenEndpoint, files: files, keychain: keychain)
        renewal.isDisabled = { true }
        let now: @Sendable () -> Date = { clock.now }
        return Fixture(
            provider: ClaudeProvider(
                authStore: ClaudeAuthStore(
                    environment: FakeEnvironment(environment),
                    files: files,
                    keychain: keychain,
                    scope: scope,
                    now: now
                ),
                usageClient: ClaudeUsageClient(httpClient: http),
                logUsageScanner: ClaudeLogFixture.scanner(home: nil),
                tokenRenewal: renewal,
                now: now,
                pricing: { TestPricing.bundled }
            ),
            http: http,
            tokenEndpoint: tokenEndpoint
        )
    }

    private static func progress(_ lines: [MetricLine], _ label: String) -> (used: Double, limit: Double, resetsAt: Date?, periodDurationMs: Int?)? {
        guard case .progress(_, let used, let limit, _, let resetsAt, let periodDurationMs, _) = lines.first(where: { $0.label == label }) else {
            return nil
        }
        return (used, limit, resetsAt, periodDurationMs)
    }

    private static func session(_ snapshot: ProviderSnapshot) -> (used: Double, limit: Double, resetsAt: Date?, periodDurationMs: Int?)? {
        progress(snapshot.lines, "Session")
    }
}

private final class HeaderTestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date
    init(_ value: Date) { self.value = value }
    var now: Date { lock.withLock { value } }
    func set(_ value: Date) { lock.withLock { self.value = value } }
}

private final class HeaderFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
    func clear() { lock.withLock { value = false } }
}

/// Current-user keychain items by service. A deferred service reads as unavailable without
/// interaction (the production shape of an item Runway hasn't been approved for yet) and only
/// yields its value to the explicit interactive read, which is recorded.
private final class TokenItemKeychain: KeychainReading, @unchecked Sendable {
    private let lock = NSLock()
    private let items: [String: String]
    private let deferredServices: Set<String>
    private var interactive: [String] = []
    private var nonInteractive: [String] = []

    init(items: [String: String] = [:], deferredServices: Set<String> = []) {
        self.items = items
        self.deferredServices = deferredServices
    }

    var interactiveReads: [String] { lock.withLock { interactive } }
    var nonInteractiveReads: [String] { lock.withLock { nonInteractive } }

    func readGenericPassword(service: String) throws -> String? { nil }

    func readGenericPasswordForCurrentUserAllowingUserInteraction(service: String) throws -> String? {
        lock.withLock { interactive.append(service) }
        return items[service]
    }

    func readGenericPasswordForCurrentUserWithoutUserInteraction(service: String) -> NonInteractiveKeychainRead {
        lock.withLock { nonInteractive.append(service) }
        guard let value = items[service] else { return .missing }
        return deferredServices.contains(service) ? .unavailable : .value(value)
    }

    func genericPasswordExists(service: String) -> Bool? { items[service] != nil }
    func genericPasswordForCurrentUserExists(service: String) -> Bool? { items[service] != nil }
}
