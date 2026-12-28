import Foundation
import XCTest
@testable import RadioMedved

final class UpdateCheckerTests: XCTestCase {
    private let releaseURLString = "https://github.com/Vudek/radio-medved-widget/releases/tag/v0.5.1"

    func testNormalizeVersionTag() {
        XCTAssertEqual(UpdateRules.normalizeVersionTag("v0.5.1"), "0.5.1")
        XCTAssertEqual(UpdateRules.normalizeVersionTag("0.5.1"), "0.5.1")
        XCTAssertEqual(UpdateRules.normalizeVersionTag("  V0.5.1\n"), "0.5.1")
        XCTAssertEqual(UpdateRules.normalizeVersionTag("v0.5.1+build.7"), "0.5.1")
        XCTAssertEqual(UpdateRules.normalizeVersionTag("v0.5.1-rc.1"), "0.5.1-rc.1")
        XCTAssertEqual(UpdateRules.normalizeVersionTag("v0.5.1-rc.1+build.2"), "0.5.1-rc.1")
        XCTAssertNil(UpdateRules.normalizeVersionTag(""))
        XCTAssertNil(UpdateRules.normalizeVersionTag("v"))
        XCTAssertNil(UpdateRules.normalizeVersionTag("v0..1"))
        XCTAssertNil(UpdateRules.normalizeVersionTag("v0.5.x"))
        XCTAssertNil(UpdateRules.normalizeVersionTag("v0.5.1-"))
        XCTAssertNil(UpdateRules.normalizeVersionTag("v0.5.1+"))
        XCTAssertNil(UpdateRules.normalizeVersionTag("v0.5.1-01"))
        XCTAssertNil(UpdateRules.normalizeVersionTag("release-0.5.1"))
        XCTAssertNil(UpdateRules.normalizeVersionTag("v0.5.1 beta"))
    }

    func testParseVersionComponentsAndEquality() throws {
        let parsed = try XCTUnwrap(UpdateVersion.parse("v0.5.1"))
        XCTAssertEqual(parsed.components, [0, 5, 1])
        XCTAssertNil(parsed.prerelease)
        XCTAssertEqual(parsed.normalized, "0.5.1")

        let short = try XCTUnwrap(UpdateVersion.parse("0.5"))
        let padded = try XCTUnwrap(UpdateVersion.parse("0.5.0"))
        XCTAssertEqual(short, padded)
        XCTAssertFalse(short < padded)
        XCTAssertFalse(padded < short)
    }

    func testSemanticComparison() {
        XCTAssertTrue(UpdateRules.isNewerVersion("0.5.1", than: "0.5.0"))
        XCTAssertTrue(UpdateRules.isNewerVersion("v0.5.1", than: "0.5.0"))
        XCTAssertTrue(UpdateRules.isNewerVersion("0.10.0", than: "0.9.9"))
        XCTAssertTrue(UpdateRules.isNewerVersion("1.0", than: "0.9.9"))
        XCTAssertTrue(UpdateRules.isNewerVersion("1.0.0.1", than: "1.0.0"))
        XCTAssertFalse(UpdateRules.isNewerVersion("0.5.0", than: "0.5.0"))
        XCTAssertFalse(UpdateRules.isNewerVersion("0.5", than: "0.5.0"))
        XCTAssertFalse(UpdateRules.isNewerVersion("0.5.0", than: "0.5.1"))
        XCTAssertFalse(UpdateRules.isNewerVersion("0.4.9", than: "0.5.0"))
        XCTAssertFalse(UpdateRules.isNewerVersion("not-a-version", than: "0.5.0"))
        XCTAssertFalse(UpdateRules.isNewerVersion("0.5.1", than: ""))
        XCTAssertFalse(UpdateRules.isNewerVersion("", than: "0.5.0"))
    }

    func testPrereleaseComparison() {
        XCTAssertTrue(UpdateRules.isNewerVersion("0.5.1", than: "0.5.1-beta.1"))
        XCTAssertTrue(UpdateRules.isNewerVersion("0.5.1-beta.2", than: "0.5.1-beta.1"))
        XCTAssertTrue(UpdateRules.isNewerVersion("0.5.1-rc.1", than: "0.5.1-beta.1"))
        XCTAssertTrue(UpdateRules.isNewerVersion("0.5.1-alpha.1", than: "0.5.1-alpha"))
        XCTAssertTrue(UpdateRules.isNewerVersion("0.5.1-alpha", than: "0.5.1-1"))
        XCTAssertTrue(UpdateRules.isNewerVersion("0.5.2-beta.1", than: "0.5.1"))
        XCTAssertFalse(UpdateRules.isNewerVersion("0.5.1-beta.1", than: "0.5.1"))
        XCTAssertFalse(UpdateRules.isNewerVersion("0.5.1-beta", than: "0.5.1-beta.1"))
        XCTAssertFalse(UpdateRules.isNewerVersion("0.5.1-1", than: "0.5.1-alpha"))
        XCTAssertFalse(UpdateRules.isNewerVersion("0.5.1", than: "0.5.1"))
        XCTAssertFalse(UpdateRules.isNewerVersion("0.5.1+build.9", than: "0.5.1"))
        XCTAssertFalse(UpdateRules.isNewerVersion("0.5.1", than: "0.5.1+build.9"))
    }

    func testDecideAvailabilityNoDowngrade() throws {
        let releaseURL = try XCTUnwrap(URL(string: releaseURLString))
        let release = GitHubRelease(tagName: "v0.5.1", htmlURL: releaseURLString)

        XCTAssertEqual(
            UpdateRules.decideAvailability(currentVersion: "0.5.0", release: release),
            .updateAvailable(version: "0.5.1", releaseURL: releaseURL)
        )
        XCTAssertEqual(
            UpdateRules.decideAvailability(currentVersion: "0.5.1", release: release),
            .upToDate(current: "0.5.1", latest: "0.5.1")
        )
        XCTAssertEqual(
            UpdateRules.decideAvailability(currentVersion: "0.5.2", release: release),
            .upToDate(current: "0.5.2", latest: "0.5.1")
        )
        XCTAssertEqual(
            UpdateRules.decideAvailability(currentVersion: "v0.5.0", release: release),
            .updateAvailable(version: "0.5.1", releaseURL: releaseURL)
        )
        let prerelease = GitHubRelease(tagName: "v0.6.0", htmlURL: releaseURLString, prerelease: true)
        XCTAssertEqual(
            UpdateRules.decideAvailability(currentVersion: "0.5.1", release: prerelease),
            .upToDate(current: "0.5.1", latest: nil)
        )
        let draft = GitHubRelease(tagName: "v0.6.0", htmlURL: releaseURLString, draft: true)
        XCTAssertEqual(
            UpdateRules.decideAvailability(currentVersion: "0.5.1", release: draft),
            .upToDate(current: "0.5.1", latest: nil)
        )
    }

    func testDecideAvailabilityRejectsInvalidData() {
        let release = GitHubRelease(tagName: "v0.5.1", htmlURL: releaseURLString)
        XCTAssertEqual(
            UpdateRules.decideAvailability(currentVersion: "dev", release: release),
            .invalidCurrentVersion("dev")
        )
        let badTag = GitHubRelease(tagName: "latest", htmlURL: releaseURLString)
        XCTAssertEqual(
            UpdateRules.decideAvailability(currentVersion: "0.5.0", release: badTag),
            .invalidLatestVersion("latest")
        )
        let badURL = GitHubRelease(
            tagName: "v0.5.1",
            htmlURL: "http://github.com/Vudek/radio-medved-widget/releases/tag/v0.5.1"
        )
        XCTAssertEqual(
            UpdateRules.decideAvailability(currentVersion: "0.5.0", release: badURL),
            .invalidReleaseURL
        )
    }

    func testReleaseURLValidation() throws {
        let valid = try XCTUnwrap(URL(string: releaseURLString))
        XCTAssertTrue(UpdateRules.isValidReleaseURL(valid))
        XCTAssertTrue(UpdateRules.isValidReleaseURL(UpdateRules.releasesPageURL))
        let www = try XCTUnwrap(URL(string: "https://www.github.com/Vudek/radio-medved-widget/releases"))
        XCTAssertTrue(UpdateRules.isValidReleaseURL(www))
        let explicitPort = try XCTUnwrap(URL(string: "https://github.com:443/Vudek/radio-medved-widget/releases"))
        XCTAssertTrue(UpdateRules.isValidReleaseURL(explicitPort))

        for raw in [
            "http://github.com/Vudek/radio-medved-widget/releases/tag/v0.5.1",
            "https://github.com.evil.example/release",
            "https://evilgithub.com/release",
            "https://github.com@evil.example/release",
            "https://raw.githubusercontent.com/Vudek/radio-medved-widget/main/README.md",
            "https://github.com:8443/Vudek/radio-medved-widget/releases",
            "ftp://github.com/Vudek/radio-medved-widget/releases",
        ] {
            if let url = URL(string: raw) {
                XCTAssertFalse(UpdateRules.isValidReleaseURL(url), raw)
            }
        }
        XCTAssertNil(UpdateRules.validatedReleaseURL(from: "http://github.com/Vudek/radio-medved-widget/releases"))
        XCTAssertNil(UpdateRules.validatedReleaseURL(from: "javascript:alert(1)"))
        XCTAssertNil(UpdateRules.validatedReleaseURL(from: "not a url"))
        XCTAssertEqual(
            UpdateRules.validatedReleaseURL(from: "  https://github.com/Vudek/radio-medved-widget/releases  "),
            URL(string: "https://github.com/Vudek/radio-medved-widget/releases")
        )
    }

    func testStatusTitlesAndText() throws {
        let url = try XCTUnwrap(URL(string: releaseURLString))
        XCTAssertNil(UpdateRules.statusTitle(for: .idle))
        XCTAssertEqual(UpdateRules.statusTitle(for: .checking), "Проверяем обновления…")
        XCTAssertEqual(
            UpdateRules.statusTitle(for: .upToDate(current: "0.5.0", latest: "0.5.0")),
            "Установлена последняя версия"
        )
        XCTAssertEqual(
            UpdateRules.statusTitle(for: .updateAvailable(version: "0.5.1", releaseURL: url)),
            "Доступна версия v0.5.1"
        )
        XCTAssertEqual(
            UpdateRules.statusTitle(for: .error(message: "Нет сети", releaseURL: nil)),
            "Нет сети"
        )
        XCTAssertEqual(UpdateText.currentVersion("0.5.0"), "Текущая версия 0.5.0")
        XCTAssertEqual(UpdateText.availableVersion("0.5.1"), "Доступна версия v0.5.1")
        XCTAssertEqual(UpdateText.upToDate, "Установлена последняя версия")
        XCTAssertEqual(
            UpdateText.installNote,
            "iOS не позволяет приложению самостоятельно установить IPA: обновите приложение через App Store/TestFlight или переустановите подписанный IPA"
        )
    }

    func testErrorMessages() {
        XCTAssertEqual(
            UpdateRules.httpErrorMessage(statusCode: 403, isRateLimited: true),
            "GitHub временно ограничил частоту запросов. Попробуйте позже."
        )
        XCTAssertEqual(
            UpdateRules.httpErrorMessage(statusCode: 429, isRateLimited: false),
            "GitHub временно ограничил частоту запросов. Попробуйте позже."
        )
        XCTAssertEqual(
            UpdateRules.httpErrorMessage(statusCode: 404, isRateLimited: false),
            "Последний релиз не найден на GitHub."
        )
        XCTAssertEqual(
            UpdateRules.httpErrorMessage(statusCode: 503, isRateLimited: false),
            "Сервер GitHub временно недоступен. Попробуйте позже."
        )
        XCTAssertEqual(
            UpdateRules.httpErrorMessage(statusCode: 418, isRateLimited: false),
            "Не удалось проверить обновления (код 418). Попробуйте позже."
        )
        XCTAssertEqual(
            UpdateRules.networkErrorMessage(for: URLError(.notConnectedToInternet)),
            "Нет подключения к интернету. Проверьте сеть и попробуйте ещё раз."
        )
        XCTAssertEqual(
            UpdateRules.networkErrorMessage(for: URLError(.timedOut)),
            "GitHub не ответил вовремя. Попробуйте ещё раз."
        )
        XCTAssertTrue(
            UpdateRules.networkErrorMessage(for: URLError(.badServerResponse))
                .contains("Не удалось проверить обновления")
        )
        XCTAssertFalse(UpdateRules.unknownErrorMessage.isEmpty)
    }

    func testGitHubReleaseDecoding() throws {
        let json = """
        {
            "tag_name": "v0.5.1",
            "html_url": "https://github.com/Vudek/radio-medved-widget/releases/tag/v0.5.1",
            "draft": false,
            "prerelease": false,
            "name": "v0.5.1",
            "assets": [
                {"name": "radio-medved-ios.ipa", "size": 123},
                {"name": "SHA256SUMS", "size": 45}
            ]
        }
        """
        let release = try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
        XCTAssertEqual(release.tagName, "v0.5.1")
        XCTAssertEqual(release.htmlURL, releaseURLString)
        XCTAssertFalse(release.draft)
        XCTAssertFalse(release.prerelease)

        let minimal = Data("""
        {"tag_name":"v0.5.1","html_url":"https://github.com/Vudek/radio-medved-widget/releases/tag/v0.5.1"}
        """.utf8)
        let decodedMinimal = try JSONDecoder().decode(GitHubRelease.self, from: minimal)
        XCTAssertFalse(decodedMinimal.draft)
        XCTAssertFalse(decodedMinimal.prerelease)

        let invalid = Data("""
        {"html_url":"https://github.com/Vudek/radio-medved-widget/releases/tag/v0.5.1"}
        """.utf8)
        XCTAssertThrowsError(try JSONDecoder().decode(GitHubRelease.self, from: invalid))
    }
}
