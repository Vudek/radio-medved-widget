import Foundation

// Чистые помощники проверки и установки обновлений macOS-виджета.
// Файл компилируется и в тестовый бандл без приложения, поэтому здесь только
// Foundation: без SwiftUI/AppKit/CryptoKit и без обращения к Model/AppInfo.

// MARK: - Semantic version

/// Версия вида `major.minor.patch` с необязательным prerelease-суффиксом
/// (`-beta.1`) и игнорируемыми build-метаданными (`+build`). Ведущая `v`/`V`
/// допускается, потому что теги GitHub обычно выглядят как `v0.5.1`.
struct SemanticVersion: Equatable, Comparable, CustomStringConvertible {
    let major: Int
    let minor: Int
    let patch: Int
    let prerelease: [String]

    init?(parsing raw: String) {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") {
            text.removeFirst()
        }
        guard !text.isEmpty else { return nil }

        if let buildSeparator = text.firstIndex(of: "+") {
            let build = text[text.index(after: buildSeparator)...]
            guard SemanticVersion.isValidMetadata(build) else { return nil }
            text = String(text[..<buildSeparator])
        }

        var parsedPrerelease: [String] = []
        if let prereleaseSeparator = text.firstIndex(of: "-") {
            let prerelease = text[text.index(after: prereleaseSeparator)...]
            guard !prerelease.isEmpty else { return nil }
            let identifiers = prerelease
                .split(separator: ".", omittingEmptySubsequences: false)
                .map { String($0) }
            for identifier in identifiers {
                guard SemanticVersion.isValidIdentifier(identifier) else { return nil }
                if SemanticVersion.isNumericIdentifier(identifier),
                   identifier.count > 1,
                   identifier.hasPrefix("0") {
                    return nil
                }
            }
            parsedPrerelease = identifiers
            text = String(text[..<prereleaseSeparator])
        }

        let components = text.split(separator: ".", omittingEmptySubsequences: false)
        guard components.count == 3 else { return nil }
        var numbers: [Int] = []
        for component in components {
            guard !component.isEmpty,
                  component.unicodeScalars.allSatisfy({ $0.value >= 48 && $0.value <= 57 }),
                  let value = Int(component) else { return nil }
            numbers.append(value)
        }
        major = numbers[0]
        minor = numbers[1]
        patch = numbers[2]
        prerelease = parsedPrerelease
    }

    var description: String {
        let core = "\(major).\(minor).\(patch)"
        guard !prerelease.isEmpty else { return core }
        return core + "-" + prerelease.joined(separator: ".")
    }

    static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        return comparePrerelease(lhs.prerelease, rhs.prerelease)
    }

    private static func isValidMetadata(_ raw: Substring) -> Bool {
        guard !raw.isEmpty else { return false }
        let identifiers = raw.split(separator: ".", omittingEmptySubsequences: false)
        return !identifiers.isEmpty && identifiers.allSatisfy { isValidIdentifier(String($0)) }
    }

    private static func isValidIdentifier(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            let code = scalar.value
            let isDigit = code >= 48 && code <= 57
            let isUpper = code >= 65 && code <= 90
            let isLower = code >= 97 && code <= 122
            return isDigit || isUpper || isLower || code == 45
        }
    }

    private static func comparePrerelease(_ lhs: [String], _ rhs: [String]) -> Bool {
        // Пустой prerelease означает стабильный релиз и старше любого prerelease.
        if lhs.isEmpty { return false }
        if rhs.isEmpty { return true }
        let sharedCount = min(lhs.count, rhs.count)
        for index in 0..<sharedCount {
            let left = lhs[index]
            let right = rhs[index]
            if left == right { continue }
            let leftNumeric = isNumericIdentifier(left)
            let rightNumeric = isNumericIdentifier(right)
            if leftNumeric && rightNumeric {
                let leftTrimmed = String(left.drop(while: { $0 == "0" }))
                let rightTrimmed = String(right.drop(while: { $0 == "0" }))
                if leftTrimmed.count != rightTrimmed.count {
                    return leftTrimmed.count < rightTrimmed.count
                }
                if leftTrimmed != rightTrimmed { return leftTrimmed < rightTrimmed }
                continue
            }
            if leftNumeric != rightNumeric { return leftNumeric }
            if left != right { return left < right }
        }
        return lhs.count < rhs.count
    }

    private static func isNumericIdentifier(_ value: String) -> Bool {
        !value.isEmpty && value.unicodeScalars.allSatisfy { $0.value >= 48 && $0.value <= 57 }
    }
}

// MARK: - Errors and Russian messages

enum UpdateError: LocalizedError, Equatable {
    case invalidResponse
    case httpStatus(Int)
    case invalidReleaseData
    case invalidVersion(String)
    case invalidReleaseURL
    case missingAsset(String)
    case missingChecksum
    case checksumMismatch
    case downloadFailed(String)
    case extractionFailed(String)
    case appNotExtracted
    case versionMismatch(expected: String, actual: String)
    case invalidTargetBundle(String)
    case restrictedLocation(String)
    case notWritable(String)
    case helperFailed(String)
    case installFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "GitHub вернул неожиданный ответ. Попробуйте ещё раз позже."
        case .httpStatus(let code):
            if code == 404 { return "Релиз не найден на GitHub (HTTP 404)." }
            return "GitHub вернул ошибку HTTP \(code). Попробуйте ещё раз позже."
        case .invalidReleaseData:
            return "Не удалось разобрать данные о релизе GitHub."
        case .invalidVersion(let raw):
            return "Некорректная версия: \(raw)."
        case .invalidReleaseURL:
            return "Ссылка на релиз не прошла проверку безопасности (ожидается https://github.com/Vudek/radio-medved-widget)."
        case .missingAsset(let name):
            if name == UpdateSupport.expectedChecksumsName {
                return "В релизе отсутствует файл SHA256SUMS — установка без проверки контрольной суммы невозможна."
            }
            return "В релизе отсутствует файл \(name)."
        case .missingChecksum:
            return "В файле SHA256SUMS не найдена контрольная сумма для \(UpdateSupport.expectedAssetName)."
        case .checksumMismatch:
            return "Контрольная сумма ZIP не совпадает с SHA256SUMS. Установка отменена."
        case .downloadFailed(let detail):
            return "Не удалось скачать файл обновления: \(detail)"
        case .extractionFailed(let detail):
            return "Не удалось распаковать архив обновления: \(detail)"
        case .appNotExtracted:
            return "В архиве обновления не найден RadioMedved.app."
        case .versionMismatch(let expected, let actual):
            return "Версия в архиве (\(actual)) не совпадает с версией релиза (\(expected)). Установка отменена."
        case .invalidTargetBundle(let path):
            return "Не удалось определить папку приложения для замены: \(path). Скачайте обновление со страницы релиза вручную."
        case .restrictedLocation(let path):
            return "Приложение запущено из защищённой или временной папки (App Translocation / том только для чтения): \(path). Автообновление недоступно — откройте страницу релиза, скачайте ZIP и перетащите RadioMedved.app в папку «Программы»."
        case .notWritable(let path):
            return "Нет прав на запись в папку \(path). Автообновление невозможно — откройте страницу релиза, скачайте ZIP и замените RadioMedved.app вручную."
        case .helperFailed(let detail):
            return "Не удалось запустить помощник обновления: \(detail). Временные файлы удалены."
        case .installFailed(let detail):
            return "Не удалось установить обновление: \(detail)"
        }
    }
}

// MARK: - GitHub release models

struct GitHubReleaseAsset: Decodable, Equatable {
    let name: String
    let browserDownloadURL: String

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}

struct GitHubRelease: Decodable, Equatable {
    let tagName: String
    let htmlURL: String
    let draft: Bool
    let prerelease: Bool
    let assets: [GitHubReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case draft
        case prerelease
        case assets
    }

    init(
        tagName: String,
        htmlURL: String,
        draft: Bool = false,
        prerelease: Bool = false,
        assets: [GitHubReleaseAsset]
    ) {
        self.tagName = tagName
        self.htmlURL = htmlURL
        self.draft = draft
        self.prerelease = prerelease
        self.assets = assets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let tagName = try container.decode(String.self, forKey: .tagName)
        let htmlURL = try container.decode(String.self, forKey: .htmlURL)
        let draft = try container.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        let prerelease = try container.decodeIfPresent(Bool.self, forKey: .prerelease) ?? false
        let assets = try container.decodeIfPresent([GitHubReleaseAsset].self, forKey: .assets) ?? []
        self.init(
            tagName: tagName,
            htmlURL: htmlURL,
            draft: draft,
            prerelease: prerelease,
            assets: assets
        )
    }
}

struct UpdateCandidate: Equatable {
    let version: SemanticVersion
    let tagName: String
    let releaseURL: URL
    let zipURL: URL
    let checksumsURL: URL
}

// MARK: - Pure update helpers

enum UpdateSupport {
    static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/Vudek/radio-medved-widget/releases/latest")!
    static let releasesPageURL = URL(string: "https://github.com/Vudek/radio-medved-widget/releases")!
    static let expectedAssetName = "radio-medved-macos.zip"
    static let expectedChecksumsName = "SHA256SUMS"
    static let appBundleName = "RadioMedved.app"
    private static let repositoryPathPrefix = "/vudek/radio-medved-widget/"

    static func decodeRelease(from data: Data) throws -> GitHubRelease {
        do {
            return try JSONDecoder().decode(GitHubRelease.self, from: data)
        } catch {
            throw UpdateError.invalidReleaseData
        }
    }

    /// Проверяет, что ссылка ведёт на HTTPS-ресурс github.com в нужном репозитории.
    static func isAllowedReleaseURL(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }
        guard components.scheme?.lowercased() == "https",
              components.user == nil,
              components.password == nil,
              components.host?.lowercased() == "github.com" else {
            return false
        }
        if let port = components.port, port != 443 { return false }
        let path = components.path.lowercased()
        guard path.hasPrefix(repositoryPathPrefix) else { return false }
        let segments = components.path.split(separator: "/")
        guard !segments.contains(where: { String($0) == ".." }) else { return false }
        return true
    }

    static func validatedReleaseURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              isAllowedReleaseURL(url) else {
            return nil
        }
        return url
    }

    /// Возвращает кандидата на обновление или nil, если релиз черновой,
    /// prerelease либо не новее установленной версии (откат запрещён).
    static func candidate(from release: GitHubRelease, currentVersion: String) throws -> UpdateCandidate? {
        guard !release.draft, !release.prerelease else { return nil }
        guard let releaseURL = validatedReleaseURL(release.htmlURL) else {
            throw UpdateError.invalidReleaseURL
        }
        guard let current = SemanticVersion(parsing: currentVersion) else {
            throw UpdateError.invalidVersion(currentVersion)
        }
        guard let version = SemanticVersion(parsing: release.tagName) else {
            throw UpdateError.invalidVersion(release.tagName)
        }
        guard version > current else { return nil }
        guard let zipAsset = release.assets.first(where: { $0.name == expectedAssetName }) else {
            throw UpdateError.missingAsset(expectedAssetName)
        }
        guard let checksumsAsset = release.assets.first(where: { $0.name == expectedChecksumsName }) else {
            throw UpdateError.missingAsset(expectedChecksumsName)
        }
        guard let zipURL = validatedReleaseURL(zipAsset.browserDownloadURL),
              let checksumsURL = validatedReleaseURL(checksumsAsset.browserDownloadURL) else {
            throw UpdateError.invalidReleaseURL
        }
        return UpdateCandidate(
            version: version,
            tagName: release.tagName,
            releaseURL: releaseURL,
            zipURL: zipURL,
            checksumsURL: checksumsURL
        )
    }

    /// Ищет строку `<sha256>  <assetName>` (поддерживает `*filename` и CRLF).
    static func parseChecksums(_ text: String, assetName: String = expectedAssetName) -> String? {
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let separator = line.rangeOfCharacter(from: .whitespaces) else { continue }
            let checksum = String(line[..<separator.lowerBound]).lowercased()
            var filename = String(line[separator.upperBound...]).trimmingCharacters(in: .whitespaces)
            if filename.hasPrefix("*") { filename.removeFirst() }
            guard filename == assetName, isValidSHA256Hex(checksum) else { continue }
            return checksum
        }
        return nil
    }

    static func isValidSHA256Hex(_ value: String) -> Bool {
        guard value.count == 64 else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 48 && scalar.value <= 57) ||
                (scalar.value >= 97 && scalar.value <= 102) ||
                (scalar.value >= 65 && scalar.value <= 70)
        }
    }

    static func isNewer(_ candidate: SemanticVersion, than current: SemanticVersion) -> Bool {
        candidate > current
    }

    static func isAppBundleURL(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        var path = url.path
        while path.count > 1 && path.hasSuffix("/") {
            path.removeLast()
        }
        return !path.isEmpty && path.lowercased().hasSuffix(".app")
    }

    /// App Translocation и тома только для чтения (`/Volumes/…`, включая DMG и
    /// системный `/System/Volumes/…`) нельзя безопасно заменить из приложения.
    static func isRestrictedInstallPath(_ path: String) -> Bool {
        let components = path.split(separator: "/").map { String($0) }
        if components.contains("AppTranslocation") { return true }
        return path.contains("/Volumes/")
    }

    static func isContained(_ child: URL, in directory: URL) -> Bool {
        let parent = directory.standardizedFileURL.resolvingSymlinksInPath().path
        let candidate = child.standardizedFileURL.resolvingSymlinksInPath().path
        let prefix = parent.hasSuffix("/") ? parent : parent + "/"
        return candidate.hasPrefix(prefix) && candidate != parent
    }

    static func isWritableDirectory(_ directory: URL) -> Bool {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return false
        }
        let probe = directory.appendingPathComponent(".radiomedved-update-probe-\(UUID().uuidString)")
        guard fm.createFile(atPath: probe.path, contents: Data()) else { return false }
        try? fm.removeItem(at: probe)
        return true
    }

    static func bundleShortVersion(atAppURL appURL: URL) -> String? {
        let plistURL = appURL
            .appendingPathComponent("Contents", isDirectory: true)
            .appendingPathComponent("Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dictionary = object as? [String: Any],
              let raw = dictionary["CFBundleShortVersionString"] as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    static func downloadStatus(_ progress: Double?) -> String {
        guard let progress = progress, progress.isFinite else {
            return "Скачиваем обновление…"
        }
        let clamped = min(max(progress, 0), 1)
        let percent = Int((clamped * 100).rounded())
        return "Скачиваем обновление… \(percent) %"
    }

    static func message(for error: Error) -> String {
        if let updateError = error as? UpdateError {
            return updateError.errorDescription ?? "Не удалось выполнить обновление."
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return "Нет подключения к интернету. Проверьте сеть и попробуйте ещё раз."
            case .timedOut:
                return "GitHub не ответил вовремя. Попробуйте ещё раз."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "Не удалось связаться с GitHub. Проверьте подключение к интернету."
            case .cancelled:
                return "Операция обновления отменена."
            default:
                return "Сетевая ошибка при обращении к GitHub: \(urlError.localizedDescription)"
            }
        }
        return "Не удалось выполнить обновление: \(error.localizedDescription)"
    }
}
