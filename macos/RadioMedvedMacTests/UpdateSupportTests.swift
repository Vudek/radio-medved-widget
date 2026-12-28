import Foundation
import XCTest

/// Юнит-тесты чистых помощников обновления (без сети, UI и hosted-приложения).
/// Цель RadioMedvedMacTests компилирует UpdateSupport.swift напрямую.
final class UpdateSupportTests: XCTestCase {
    private let releaseURL = "https://github.com/Vudek/radio-medved-widget/releases/tag/v0.5.1"
    private let zipURL = "https://github.com/Vudek/radio-medved-widget/releases/download/v0.5.1/radio-medved-macos.zip"
    private let checksumsURL = "https://github.com/Vudek/radio-medved-widget/releases/download/v0.5.1/SHA256SUMS"
    private let sampleHash = String(repeating: "a", count: 64)

    private func makeRelease(
        tag: String = "v0.5.1",
        html: String? = nil,
        draft: Bool = false,
        prerelease: Bool = false,
        assets: [GitHubReleaseAsset]? = nil
    ) -> GitHubRelease {
        let defaultAssets = [
            GitHubReleaseAsset(name: UpdateSupport.expectedAssetName, browserDownloadURL: zipURL),
            GitHubReleaseAsset(name: UpdateSupport.expectedChecksumsName, browserDownloadURL: checksumsURL),
        ]
        return GitHubRelease(
            tagName: tag,
            htmlURL: html ?? releaseURL,
            draft: draft,
            prerelease: prerelease,
            assets: assets ?? defaultAssets
        )
    }

    // MARK: 1. Version parsing/comparison

    func testVersionComparison() throws {
        let old = try XCTUnwrap(SemanticVersion(parsing: "0.5.0"))
        let new = try XCTUnwrap(SemanticVersion(parsing: "v0.5.1"))
        XCTAssertGreaterThan(new, old)
        XCTAssertTrue(UpdateSupport.isNewer(new, than: old))
        XCTAssertFalse(UpdateSupport.isNewer(old, than: new))
        XCTAssertFalse(UpdateSupport.isNewer(old, than: old))
        XCTAssertEqual(new.description, "0.5.1")
        let padded = try XCTUnwrap(SemanticVersion(parsing: "  V1.2.3 "))
        XCTAssertEqual(padded.description, "1.2.3")
    }

    func testVersionPrereleaseAndBuildSuffix() throws {
        let stable = try XCTUnwrap(SemanticVersion(parsing: "0.5.1"))
        let withBuild = try XCTUnwrap(SemanticVersion(parsing: "v0.5.1+build.7"))
        let beta = try XCTUnwrap(SemanticVersion(parsing: "v0.5.1-beta"))
        let beta2 = try XCTUnwrap(SemanticVersion(parsing: "v0.5.1-beta.2"))
        let beta10 = try XCTUnwrap(SemanticVersion(parsing: "v0.5.1-beta.10"))
        let rc = try XCTUnwrap(SemanticVersion(parsing: "v0.5.1-rc.1"))

        XCTAssertEqual(stable, withBuild)
        XCTAssertGreaterThan(stable, beta2)
        XCTAssertGreaterThan(beta10, beta2)
        XCTAssertGreaterThan(beta2, beta)
        XCTAssertGreaterThan(rc, beta10)
        XCTAssertEqual(beta2.description, "0.5.1-beta.2")
    }

    func testInvalidVersionsReturnNil() {
        let invalid = [
            "",
            "   ",
            "v",
            "0.5",
            "0.5.x",
            "0.5.1.2",
            "0.5.1-",
            "0.5.1+",
            "0.5.1+build..1",
            "0.5.1-beta..1",
            "0.5.1-beta.01",
            "0.5.1-???",
            ".0.5",
        ]
        for raw in invalid {
            XCTAssertNil(SemanticVersion(parsing: raw), "Ожидалась невалидная версия: \(raw)")
        }
        XCTAssertNotNil(SemanticVersion(parsing: "v0.5.1-rc.1+sha.abc"))
        XCTAssertNotNil(SemanticVersion(parsing: "v0.5.1+001"))
    }

    // MARK: 2. Release candidate selection

    func testNoDowngradeAndSkipDraftOrPrerelease() throws {
        let same = try UpdateSupport.candidate(
            from: makeRelease(tag: "v0.5.0"),
            currentVersion: "0.5.0"
        )
        XCTAssertNil(same)

        let older = try UpdateSupport.candidate(
            from: makeRelease(tag: "v0.4.9"),
            currentVersion: "0.5.0"
        )
        XCTAssertNil(older)

        let draft = try UpdateSupport.candidate(
            from: makeRelease(tag: "v0.6.0", draft: true),
            currentVersion: "0.5.0"
        )
        XCTAssertNil(draft)

        let prerelease = try UpdateSupport.candidate(
            from: makeRelease(tag: "v0.6.0", prerelease: true),
            currentVersion: "0.5.0"
        )
        XCTAssertNil(prerelease)
    }

    func testCandidateSelectsExpectedAssets() throws {
        let candidate = try XCTUnwrap(try UpdateSupport.candidate(
            from: makeRelease(),
            currentVersion: "0.5.0"
        ))
        XCTAssertEqual(candidate.version.description, "0.5.1")
        XCTAssertEqual(candidate.tagName, "v0.5.1")
        XCTAssertEqual(candidate.releaseURL.absoluteString, releaseURL)
        XCTAssertEqual(candidate.zipURL.absoluteString, zipURL)
        XCTAssertEqual(candidate.checksumsURL.absoluteString, checksumsURL)
    }

    func testCandidateRequiresChecksumsAsset() {
        let withoutChecksums = makeRelease(assets: [
            GitHubReleaseAsset(name: UpdateSupport.expectedAssetName, browserDownloadURL: zipURL),
        ])
        XCTAssertThrowsError(try UpdateSupport.candidate(
            from: withoutChecksums,
            currentVersion: "0.5.0"
        )) { error in
            XCTAssertEqual(
                error as? UpdateError,
                UpdateError.missingAsset(UpdateSupport.expectedChecksumsName)
            )
        }

        let withoutZip = makeRelease(assets: [
            GitHubReleaseAsset(name: UpdateSupport.expectedChecksumsName, browserDownloadURL: checksumsURL),
        ])
        XCTAssertThrowsError(try UpdateSupport.candidate(
            from: withoutZip,
            currentVersion: "0.5.0"
        )) { error in
            XCTAssertEqual(
                error as? UpdateError,
                UpdateError.missingAsset(UpdateSupport.expectedAssetName)
            )
        }
    }

    func testCandidateRejectsInvalidURLsAndVersions() {
        let httpRelease = makeRelease(html: "http://github.com/Vudek/radio-medved-widget/releases/tag/v0.5.1")
        XCTAssertThrowsError(try UpdateSupport.candidate(from: httpRelease, currentVersion: "0.5.0")) { error in
            XCTAssertEqual(error as? UpdateError, UpdateError.invalidReleaseURL)
        }

        let badAsset = makeRelease(assets: [
            GitHubReleaseAsset(
                name: UpdateSupport.expectedAssetName,
                browserDownloadURL: "https://evil.example/radio-medved-macos.zip"
            ),
            GitHubReleaseAsset(name: UpdateSupport.expectedChecksumsName, browserDownloadURL: checksumsURL),
        ])
        XCTAssertThrowsError(try UpdateSupport.candidate(from: badAsset, currentVersion: "0.5.0")) { error in
            XCTAssertEqual(error as? UpdateError, UpdateError.invalidReleaseURL)
        }

        let badTag = makeRelease(tag: "release-latest")
        XCTAssertThrowsError(try UpdateSupport.candidate(from: badTag, currentVersion: "0.5.0")) { error in
            XCTAssertEqual(error as? UpdateError, UpdateError.invalidVersion("release-latest"))
        }
    }

    // MARK: 3. URL validation

    func testGitHubReleaseURLValidation() {
        XCTAssertTrue(UpdateSupport.isAllowedReleaseURL(URL(string: releaseURL)!))
        XCTAssertTrue(UpdateSupport.isAllowedReleaseURL(UpdateSupport.releasesPageURL))
        XCTAssertTrue(UpdateSupport.isAllowedReleaseURL(URL(string: zipURL)!))
        XCTAssertTrue(UpdateSupport.isAllowedReleaseURL(URL(string: checksumsURL)!))
        XCTAssertTrue(UpdateSupport.isAllowedReleaseURL(
            URL(string: "https://github.com/Vudek/radio-medved-widget/releases/download/v0.5.1/file.zip?x=1")!
        ))
        XCTAssertEqual(UpdateSupport.validatedReleaseURL(" \(zipURL) ")?.absoluteString, zipURL)

        let invalid = [
            "http://github.com/Vudek/radio-medved-widget/releases/tag/v0.5.1",
            "https://evil.example/Vudek/radio-medved-widget/releases/tag/v0.5.1",
            "https://github.com.evil.example/Vudek/radio-medved-widget/releases/tag/v0.5.1",
            "https://api.github.com/repos/Vudek/radio-medved-widget/releases/latest",
            "https://github.com/Other/radio-medved-widget/releases/tag/v0.5.1",
            "https://github.com/Vudek/radio-medved-widget-evil/releases/tag/v0.5.1",
            "https://user@github.com/Vudek/radio-medved-widget/releases/tag/v0.5.1",
            "https://github.com:8443/Vudek/radio-medved-widget/releases/tag/v0.5.1",
            "https://github.com/Vudek/radio-medved-widget/../../evil",
            "javascript:alert(1)",
            "",
        ]
        for raw in invalid {
            XCTAssertNil(UpdateSupport.validatedReleaseURL(raw), "Ожидалась невалидная ссылка: \(raw)")
        }
    }

    // MARK: 4. Checksums

    func testChecksumsParsingExactAsset() {
        let otherHash = String(repeating: "b", count: 64)
        let text = """
        # generated by CI
        \(otherHash)  other-file.zip
        \(sampleHash.uppercased())  radio-medved-macos.zip
        """
        XCTAssertEqual(UpdateSupport.parseChecksums(text), sampleHash)
        XCTAssertNil(UpdateSupport.parseChecksums(text, assetName: "missing.zip"))
        XCTAssertNil(UpdateSupport.parseChecksums(
            "\(otherHash)  radio-medved-macos.zip.sig\n",
            assetName: UpdateSupport.expectedAssetName
        ))
        XCTAssertNil(UpdateSupport.parseChecksums(
            "\(String(repeating: "a", count: 63))  radio-medved-macos.zip\n",
            assetName: UpdateSupport.expectedAssetName
        ))
        XCTAssertNil(UpdateSupport.parseChecksums(
            "\(String(repeating: "z", count: 64))  radio-medved-macos.zip\n",
            assetName: UpdateSupport.expectedAssetName
        ))
    }

    func testChecksumsParsingBinaryMarkerAndCRLF() {
        let text = "\(sampleHash) *radio-medved-macos.zip\r\n"
        XCTAssertEqual(UpdateSupport.parseChecksums(text), sampleHash)
        XCTAssertEqual(
            UpdateSupport.parseChecksums("\(sampleHash)\tradio-medved-macos.zip", assetName: "radio-medved-macos.zip"),
            sampleHash
        )
    }

    func testSHA256HexValidation() {
        XCTAssertTrue(UpdateSupport.isValidSHA256Hex(sampleHash))
        XCTAssertTrue(UpdateSupport.isValidSHA256Hex(String(repeating: "F", count: 64)))
        XCTAssertFalse(UpdateSupport.isValidSHA256Hex(String(repeating: "a", count: 63)))
        XCTAssertFalse(UpdateSupport.isValidSHA256Hex(String(repeating: "g", count: 64)))
    }

    // MARK: 5. Release JSON

    func testReleaseJSONDecoding() throws {
        let json = """
        {
          "tag_name": "v0.5.1",
          "html_url": "\(releaseURL)",
          "draft": false,
          "prerelease": false,
          "assets": [
            {
              "name": "radio-medved-macos.zip",
              "browser_download_url": "\(zipURL)"
            },
            {
              "name": "SHA256SUMS",
              "browser_download_url": "\(checksumsURL)"
            }
          ]
        }
        """
        let release = try UpdateSupport.decodeRelease(from: Data(json.utf8))
        XCTAssertEqual(release.tagName, "v0.5.1")
        XCTAssertEqual(release.htmlURL, releaseURL)
        XCTAssertFalse(release.draft)
        XCTAssertFalse(release.prerelease)
        XCTAssertEqual(release.assets.count, 2)
        XCTAssertEqual(release.assets[0].name, UpdateSupport.expectedAssetName)
        XCTAssertEqual(release.assets[0].browserDownloadURL, zipURL)

        let candidate = try XCTUnwrap(try UpdateSupport.candidate(
            from: release,
            currentVersion: "0.5.0"
        ))
        XCTAssertEqual(candidate.version.description, "0.5.1")
        XCTAssertEqual(candidate.checksumsURL.absoluteString, checksumsURL)
    }

    func testReleaseJSONDecodingInvalid() {
        XCTAssertThrowsError(try UpdateSupport.decodeRelease(from: Data("not json".utf8))) { error in
            XCTAssertEqual(error as? UpdateError, UpdateError.invalidReleaseData)
        }
        XCTAssertThrowsError(try UpdateSupport.decodeRelease(from: Data("{}".utf8))) { error in
            XCTAssertEqual(error as? UpdateError, UpdateError.invalidReleaseData)
        }
    }

    // MARK: 6. Local paths, plist and status strings

    func testRestrictedInstallPathsAndBundleURL() {
        XCTAssertTrue(UpdateSupport.isRestrictedInstallPath(
            "/private/var/folders/ab/T/AppTranslocation/1234/d/RadioMedved.app"
        ))
        XCTAssertTrue(UpdateSupport.isRestrictedInstallPath("/Volumes/RadioMedved/RadioMedved.app"))
        XCTAssertFalse(UpdateSupport.isRestrictedInstallPath("/Applications/RadioMedved.app"))
        XCTAssertFalse(UpdateSupport.isRestrictedInstallPath("/Users/tester/Downloads/RadioMedved.app"))

        XCTAssertTrue(UpdateSupport.isAppBundleURL(URL(fileURLWithPath: "/Applications/RadioMedved.app")))
        XCTAssertTrue(UpdateSupport.isAppBundleURL(URL(fileURLWithPath: "/Applications/RadioMedved.app/", isDirectory: true)))
        XCTAssertFalse(UpdateSupport.isAppBundleURL(URL(fileURLWithPath: "/Applications/RadioMedved")))
        XCTAssertFalse(UpdateSupport.isAppBundleURL(URL(string: "https://github.com/RadioMedved.app")!))
    }

    func testBundleVersionContainmentAndWritableDirectory() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("UpdateSupportTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        XCTAssertTrue(UpdateSupport.isWritableDirectory(root))
        XCTAssertFalse(UpdateSupport.isWritableDirectory(root.appendingPathComponent("missing", isDirectory: true)))

        let app = root.appendingPathComponent("RadioMedved.app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleShortVersionString": "0.5.1"]
        let data = try PropertyListSerialization.data(
            fromPropertyList: plist,
            format: .xml,
            options: []
        )
        try data.write(to: contents.appendingPathComponent("Info.plist"))

        XCTAssertEqual(UpdateSupport.bundleShortVersion(atAppURL: app), "0.5.1")
        XCTAssertNil(UpdateSupport.bundleShortVersion(atAppURL: root.appendingPathComponent("Missing.app")))
        XCTAssertTrue(UpdateSupport.isContained(app, in: root))
        XCTAssertFalse(UpdateSupport.isContained(root, in: app))
    }

    func testStatusAndErrorFormatting() {
        XCTAssertEqual(UpdateSupport.downloadStatus(nil), "Скачиваем обновление…")
        XCTAssertEqual(UpdateSupport.downloadStatus(0.456), "Скачиваем обновление… 46 %")
        XCTAssertEqual(UpdateSupport.downloadStatus(-1), "Скачиваем обновление… 0 %")
        XCTAssertEqual(UpdateSupport.downloadStatus(2), "Скачиваем обновление… 100 %")

        let restricted = UpdateSupport.message(for: UpdateError.restrictedLocation("/Volumes/X/RadioMedved.app"))
        XCTAssertTrue(restricted.contains("App Translocation"))
        XCTAssertTrue(restricted.contains("страницу релиза"))

        let checksum = UpdateSupport.message(for: UpdateError.checksumMismatch)
        XCTAssertTrue(checksum.contains("SHA256SUMS"))

        let network = UpdateSupport.message(for: URLError(.notConnectedToInternet))
        XCTAssertTrue(network.contains("интернет"))
    }
}
