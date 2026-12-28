import Foundation
import Combine

// MARK: - Version parsing and comparison

/// Semantic version used for update checks. Accepts tags like `v0.5.1`,
/// `0.5.1-beta.1` and ignores build metadata (`+build`).
struct UpdateVersion: Equatable, Comparable {
    let components: [Int]
    let prerelease: [String]?

    static func parse(_ raw: String) -> UpdateVersion? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("v") || text.hasPrefix("V") {
            text.removeFirst()
        }
        guard !text.isEmpty else { return nil }

        let withoutBuild: String
        if let plusIndex = text.firstIndex(of: "+") {
            withoutBuild = String(text[..<plusIndex])
            let buildStart = text.index(after: plusIndex)
            let build = String(text[buildStart...])
            guard !build.isEmpty else { return nil }
            let buildIdentifiers = build.split(separator: ".", omittingEmptySubsequences: false)
            guard buildIdentifiers.allSatisfy({ isValidIdentifier(String($0)) }) else { return nil }
        } else {
            withoutBuild = text
        }

        let corePart: Substring
        let prereleasePart: Substring?
        if let dashIndex = withoutBuild.firstIndex(of: "-") {
            corePart = withoutBuild[..<dashIndex]
            let prereleaseStart = withoutBuild.index(after: dashIndex)
            prereleasePart = withoutBuild[prereleaseStart...]
        } else {
            corePart = withoutBuild[...]
            prereleasePart = nil
        }

        guard !corePart.isEmpty else { return nil }
        let rawComponents = corePart.split(separator: ".", omittingEmptySubsequences: false)
        guard !rawComponents.isEmpty else { return nil }
        var components: [Int] = []
        components.reserveCapacity(rawComponents.count)
        for part in rawComponents {
            let partString = String(part)
            guard isASCIIDigits(partString), let value = Int(partString) else { return nil }
            components.append(value)
        }

        var prerelease: [String]? = nil
        if let prereleasePart = prereleasePart {
            let rawIdentifiers = prereleasePart.split(separator: ".", omittingEmptySubsequences: false)
            guard !rawIdentifiers.isEmpty else { return nil }
            var identifiers: [String] = []
            identifiers.reserveCapacity(rawIdentifiers.count)
            for rawIdentifier in rawIdentifiers {
                let identifier = String(rawIdentifier)
                guard isValidIdentifier(identifier) else { return nil }
                if isASCIIDigits(identifier), identifier.count > 1, identifier.hasPrefix("0") {
                    return nil
                }
                identifiers.append(identifier)
            }
            prerelease = identifiers
        }

        return UpdateVersion(components: components, prerelease: prerelease)
    }

    var normalized: String {
        let core = components.map { String($0) }.joined(separator: ".")
        guard let prerelease = prerelease, !prerelease.isEmpty else { return core }
        return core + "-" + prerelease.joined(separator: ".")
    }

    static func == (lhs: UpdateVersion, rhs: UpdateVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return false }
        }
        return lhs.prerelease == rhs.prerelease
    }

    static func < (lhs: UpdateVersion, rhs: UpdateVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (nil, _):
            return false
        case (_, nil):
            return true
        case let (leftPrerelease?, rightPrerelease?):
            for (left, right) in zip(leftPrerelease, rightPrerelease) {
                if left == right { continue }
                let leftNumeric = isASCIIDigits(left)
                let rightNumeric = isASCIIDigits(right)
                if leftNumeric && rightNumeric {
                    return compareNumericIdentifiers(left, right)
                }
                if leftNumeric != rightNumeric {
                    return leftNumeric
                }
                return left < right
            }
            return leftPrerelease.count < rightPrerelease.count
        }
    }

    private static func compareNumericIdentifiers(_ left: String, _ right: String) -> Bool {
        let leftTrimmed = String(left.drop(while: { $0 == "0" }))
        let rightTrimmed = String(right.drop(while: { $0 == "0" }))
        if leftTrimmed.count != rightTrimmed.count {
            return leftTrimmed.count < rightTrimmed.count
        }
        return leftTrimmed < rightTrimmed
    }

    private static func isASCIIDigits(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            scalar.value >= 48 && scalar.value <= 57
        }
    }

    private static func isValidIdentifier(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            let char = scalar.value
            let isDigit = char >= 48 && char <= 57
            let isUpper = char >= 65 && char <= 90
            let isLower = char >= 97 && char <= 122
            return isDigit || isUpper || isLower || char == 45
        }
    }
}

// MARK: - GitHub release model and update rules

struct GitHubRelease: Decodable, Equatable {
    let tagName: String
    let htmlURL: String
    let draft: Bool
    let prerelease: Bool

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case draft
        case prerelease
    }

    init(tagName: String, htmlURL: String, draft: Bool = false, prerelease: Bool = false) {
        self.tagName = tagName
        self.htmlURL = htmlURL
        self.draft = draft
        self.prerelease = prerelease
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tagName = try container.decode(String.self, forKey: .tagName)
        htmlURL = try container.decode(String.self, forKey: .htmlURL)
        draft = try container.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        prerelease = try container.decodeIfPresent(Bool.self, forKey: .prerelease) ?? false
    }
}

enum UpdateCheckState: Equatable {
    case idle
    case checking
    case upToDate(current: String, latest: String?)
    case updateAvailable(version: String, releaseURL: URL)
    case error(message: String, releaseURL: URL?)
}

enum UpdateDecision: Equatable {
    case upToDate(current: String, latest: String?)
    case updateAvailable(version: String, releaseURL: URL)
    case invalidCurrentVersion(String)
    case invalidLatestVersion(String)
    case invalidReleaseURL
}

/// Pure update-check helpers, kept separate from UI/network state so they can
/// be covered by unit tests synchronously.
enum UpdateRules {
    static let latestReleaseEndpoint = URL(
        string: "https://api.github.com/repos/Vudek/radio-medved-widget/releases/latest"
    )!
    static let releasesPageURL = URL(
        string: "https://github.com/Vudek/radio-medved-widget/releases"
    )!

    static let invalidCurrentVersionMessage = "Не удалось определить текущую версию приложения."
    static let invalidLatestVersionMessage = "GitHub вернул релиз с некорректной версией."
    static let invalidReleaseURLMessage = "Ссылка на релиз GitHub не прошла проверку безопасности."
    static let invalidResponseMessage = "GitHub вернул неожиданный ответ."
    static let invalidPayloadMessage = "Не удалось разобрать ответ GitHub."
    static let unknownErrorMessage = "Не удалось проверить обновления. Попробуйте ещё раз."

    static func normalizeVersionTag(_ tag: String) -> String? {
        UpdateVersion.parse(tag)?.normalized
    }

    static func isNewerVersion(_ candidate: String, than current: String) -> Bool {
        guard let candidateVersion = UpdateVersion.parse(candidate),
              let currentVersion = UpdateVersion.parse(current) else {
            return false
        }
        return candidateVersion > currentVersion
    }

    static func isValidReleaseURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https" else { return false }
        guard let host = url.host?.lowercased() else { return false }
        guard host == "github.com" || host == "www.github.com" else { return false }
        guard url.user == nil, url.password == nil else { return false }
        guard url.port == nil || url.port == 443 else { return false }
        return true
    }

    static func validatedReleaseURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), isValidReleaseURL(url) else { return nil }
        return url
    }

    static func decideAvailability(currentVersion: String, release: GitHubRelease) -> UpdateDecision {
        guard let current = UpdateVersion.parse(currentVersion) else {
            return .invalidCurrentVersion(currentVersion)
        }
        guard !release.draft, !release.prerelease else {
            return .upToDate(current: current.normalized, latest: nil)
        }
        guard let latest = UpdateVersion.parse(release.tagName) else {
            return .invalidLatestVersion(release.tagName)
        }
        guard let releaseURL = validatedReleaseURL(from: release.htmlURL) else {
            return .invalidReleaseURL
        }
        if latest > current {
            return .updateAvailable(version: latest.normalized, releaseURL: releaseURL)
        }
        return .upToDate(current: current.normalized, latest: latest.normalized)
    }

    static func statusTitle(for state: UpdateCheckState) -> String? {
        switch state {
        case .idle:
            return nil
        case .checking:
            return UpdateText.checking
        case .upToDate:
            return UpdateText.upToDate
        case .updateAvailable(let version, _):
            return UpdateText.availableVersion(version)
        case .error(let message, _):
            return message
        }
    }

    static func httpErrorMessage(statusCode: Int, isRateLimited: Bool) -> String {
        if isRateLimited || statusCode == 429 {
            return "GitHub временно ограничил частоту запросов. Попробуйте позже."
        }
        switch statusCode {
        case 404:
            return "Последний релиз не найден на GitHub."
        case 500...599:
            return "Сервер GitHub временно недоступен. Попробуйте позже."
        default:
            return "Не удалось проверить обновления (код \(statusCode)). Попробуйте позже."
        }
    }

    static func networkErrorMessage(for error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return "Нет подключения к интернету. Проверьте сеть и попробуйте ещё раз."
        case .timedOut:
            return "GitHub не ответил вовремя. Попробуйте ещё раз."
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
            return "Не удалось подключиться к GitHub. Проверьте подключение к интернету и попробуйте ещё раз."
        default:
            return "Не удалось проверить обновления. Проверьте подключение к интернету и попробуйте ещё раз."
        }
    }
}

enum UpdateText {
    static let upToDate = "Установлена последняя версия"
    static let checking = "Проверяем обновления…"
    static let installNote = "iOS не позволяет приложению самостоятельно установить IPA: обновите приложение через App Store/TestFlight или переустановите подписанный IPA"
    static let checkButton = "Проверить обновления"
    static let checkingButton = "Проверяем…"
    static let retryButton = "Повторить"
    static let openReleaseButton = "Открыть релиз"
    static let openReleasesButton = "Открыть страницу релизов"

    static func currentVersion(_ version: String) -> String {
        "Текущая версия \(version)"
    }

    static func availableVersion(_ version: String) -> String {
        "Доступна версия v\(version)"
    }
}

// MARK: - Update checker

@MainActor
final class UpdateChecker: ObservableObject {
    @Published private(set) var state: UpdateCheckState = .idle

    private var checkTask: Task<Void, Never>?
    private var checkToken = 0

    var isChecking: Bool {
        if case .checking = state { return true }
        return false
    }

    /// Starts a check unless one is already in flight. Retry is simply another call.
    func check() {
        guard !isChecking else { return }
        checkToken += 1
        let token = checkToken
        state = .checking
        checkTask = Task { [weak self] in
            guard let self = self else { return }
            await self.performCheck(token: token)
        }
    }

    /// Cancels an in-flight check and returns to the neutral state.
    func cancel() {
        guard isChecking || checkTask != nil else { return }
        checkToken += 1
        checkTask?.cancel()
        checkTask = nil
        state = .idle
    }

    private func performCheck(token: Int) async {
        let currentVersion = AppInfo.version
        do {
            let release = try await fetchLatestRelease()
            if Task.isCancelled {
                finishCancelled(token: token)
                return
            }
            guard token == checkToken else { return }
            apply(UpdateRules.decideAvailability(currentVersion: currentVersion, release: release))
            checkTask = nil
        } catch is CancellationError {
            finishCancelled(token: token)
        } catch let urlError as URLError where urlError.code == .cancelled {
            finishCancelled(token: token)
        } catch let urlError as URLError {
            guard token == checkToken, !Task.isCancelled else { return }
            state = .error(
                message: UpdateRules.networkErrorMessage(for: urlError),
                releaseURL: UpdateRules.releasesPageURL
            )
            checkTask = nil
        } catch let fetchError as UpdateFetchError {
            guard token == checkToken, !Task.isCancelled else { return }
            switch fetchError {
            case .invalidResponse:
                state = .error(
                    message: UpdateRules.invalidResponseMessage,
                    releaseURL: UpdateRules.releasesPageURL
                )
            case .httpStatus(let statusCode, let isRateLimited):
                state = .error(
                    message: UpdateRules.httpErrorMessage(statusCode: statusCode, isRateLimited: isRateLimited),
                    releaseURL: UpdateRules.releasesPageURL
                )
            case .invalidPayload:
                state = .error(
                    message: UpdateRules.invalidPayloadMessage,
                    releaseURL: UpdateRules.releasesPageURL
                )
            }
            checkTask = nil
        } catch {
            guard token == checkToken, !Task.isCancelled else { return }
            state = .error(
                message: UpdateRules.unknownErrorMessage,
                releaseURL: UpdateRules.releasesPageURL
            )
            checkTask = nil
        }
    }

    private func fetchLatestRelease() async throws -> GitHubRelease {
        var request = URLRequest(
            url: UpdateRules.latestReleaseEndpoint,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 15
        )
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        // AppInfo.userAgent is "RadioMedvedIOS/<AppInfo.version>".
        request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateFetchError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let remaining = http.value(forHTTPHeaderField: "X-RateLimit-Remaining")
            let isRateLimited = http.statusCode == 429
                || (http.statusCode == 403 && remaining == "0")
            throw UpdateFetchError.httpStatus(http.statusCode, isRateLimited: isRateLimited)
        }
        do {
            return try JSONDecoder().decode(GitHubRelease.self, from: data)
        } catch {
            throw UpdateFetchError.invalidPayload
        }
    }

    private func apply(_ decision: UpdateDecision) {
        switch decision {
        case .upToDate(let current, let latest):
            state = .upToDate(current: current, latest: latest)
        case .updateAvailable(let version, let releaseURL):
            state = .updateAvailable(version: version, releaseURL: releaseURL)
        case .invalidCurrentVersion:
            state = .error(
                message: UpdateRules.invalidCurrentVersionMessage,
                releaseURL: UpdateRules.releasesPageURL
            )
        case .invalidLatestVersion:
            state = .error(
                message: UpdateRules.invalidLatestVersionMessage,
                releaseURL: UpdateRules.releasesPageURL
            )
        case .invalidReleaseURL:
            state = .error(
                message: UpdateRules.invalidReleaseURLMessage,
                releaseURL: UpdateRules.releasesPageURL
            )
        }
    }

    private func finishCancelled(token: Int) {
        guard token == checkToken else { return }
        checkTask = nil
        state = .idle
    }
}

private enum UpdateFetchError: Error {
    case invalidResponse
    case httpStatus(Int, isRateLimited: Bool)
    case invalidPayload
}
