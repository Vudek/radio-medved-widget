import Foundation
import Combine
import CryptoKit
import AppKit
import Dispatch

// Проверка обновлений и самообновление macOS-виджета.
// Сеть используется только для GitHub API и скачивания ассетов релиза:
// никакой телеметрии и сторонних запросов. Куки и учётные данные отключены.

enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate
    case available(version: String, releaseURL: URL)
    case downloading(progress: Double?)
    case verifying
    case installing
    case error(message: String, releaseURL: URL?)
}

private struct AvailableUpdate {
    let version: SemanticVersion
    let releaseURL: URL
    let zipURL: URL
    let checksumsURL: URL
    let expectedSHA256: String
}

@MainActor
final class AppUpdater: ObservableObject {
    @Published private(set) var state: UpdateState = .idle

    private let session: URLSession
    private var pendingUpdate: AvailableUpdate?
    private var isWorking = false
    private var activeDownload: UpdateFileDownloader?
    private var downloadToken = UUID()

    init() {
        session = URLSession(configuration: Self.makeConfiguration(resourceTimeout: 180))
    }

    func checkForUpdates() {
        guard !isWorking else { return }
        isWorking = true
        pendingUpdate = nil
        state = .checking
        Task { await self.performCheck() }
    }

    func downloadAndInstall() {
        guard !isWorking, let update = pendingUpdate else { return }
        isWorking = true
        state = .downloading(progress: nil)
        Task { await self.performInstall(update) }
    }

    func retry() {
        if pendingUpdate != nil {
            downloadAndInstall()
        } else {
            checkForUpdates()
        }
    }

    // MARK: - Check

    private func performCheck() async {
        defer { isWorking = false }
        var fallbackURL: URL? = UpdateSupport.releasesPageURL
        do {
            let releaseData = try await fetchData(
                from: UpdateSupport.latestReleaseAPIURL,
                accept: "application/vnd.github+json"
            )
            let release = try UpdateSupport.decodeRelease(from: releaseData)
            fallbackURL = UpdateSupport.validatedReleaseURL(release.htmlURL) ?? fallbackURL
            guard let candidate = try UpdateSupport.candidate(
                from: release,
                currentVersion: AppInfo.version
            ) else {
                pendingUpdate = nil
                state = .upToDate
                return
            }
            let checksumsData = try await fetchData(
                from: candidate.checksumsURL,
                accept: "application/octet-stream"
            )
            guard let checksumsText = String(data: checksumsData, encoding: .utf8),
                  let checksum = UpdateSupport.parseChecksums(
                    checksumsText,
                    assetName: UpdateSupport.expectedAssetName
                  ) else {
                throw UpdateError.missingChecksum
            }
            let update = AvailableUpdate(
                version: candidate.version,
                releaseURL: candidate.releaseURL,
                zipURL: candidate.zipURL,
                checksumsURL: candidate.checksumsURL,
                expectedSHA256: checksum
            )
            pendingUpdate = update
            state = .available(version: candidate.version.description, releaseURL: candidate.releaseURL)
        } catch {
            pendingUpdate = nil
            state = .error(message: UpdateSupport.message(for: error), releaseURL: fallbackURL)
        }
    }

    private func fetchData(from url: URL, accept: String) async throws -> Data {
        guard url == UpdateSupport.latestReleaseAPIURL || UpdateSupport.isAllowedReleaseURL(url) else {
            throw UpdateError.invalidReleaseURL
        }
        let request = makeRequest(url: url, accept: accept, timeout: 20)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw UpdateError.httpStatus(http.statusCode)
        }
        return data
    }

    private func makeRequest(url: URL, accept: String, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: timeout
        )
        request.httpMethod = "GET"
        request.setValue("RadioMedvedMac/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        return request
    }

    // MARK: - Install

    private func performInstall(_ update: AvailableUpdate) async {
        defer { isWorking = false }
        var temporaryDirectory: URL?
        do {
            let targetApp = try validateInstallTarget()
            let directory = try makeTemporaryDirectory()
            temporaryDirectory = directory
            let zipURL = directory.appendingPathComponent(UpdateSupport.expectedAssetName)
            let checksumsURL = directory.appendingPathComponent(UpdateSupport.expectedChecksumsName)

            try await downloadAsset(from: update.zipURL, to: zipURL)
            state = .downloading(progress: 1)

            let checksumsData = try await fetchData(
                from: update.checksumsURL,
                accept: "application/octet-stream"
            )
            try checksumsData.write(to: checksumsURL, options: .atomic)
            guard let checksumsText = String(data: checksumsData, encoding: .utf8),
                  let downloadedChecksum = UpdateSupport.parseChecksums(
                    checksumsText,
                    assetName: UpdateSupport.expectedAssetName
                  ) else {
                throw UpdateError.missingChecksum
            }
            guard downloadedChecksum == update.expectedSHA256 else {
                throw UpdateError.checksumMismatch
            }

            state = .verifying
            let actualChecksum = try await fileSHA256Hex(zipURL)
            guard actualChecksum == update.expectedSHA256 else {
                throw UpdateError.checksumMismatch
            }

            let extractDirectory = directory.appendingPathComponent("extract", isDirectory: true)
            try FileManager.default.createDirectory(at: extractDirectory, withIntermediateDirectories: true)
            try await extractArchive(zipURL: zipURL, to: extractDirectory)

            let extractedApp = extractDirectory.appendingPathComponent(
                UpdateSupport.appBundleName,
                isDirectory: true
            )
            let fm = FileManager.default
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: extractedApp.path, isDirectory: &isDirectory),
                  isDirectory.boolValue,
                  UpdateSupport.isContained(extractedApp, in: extractDirectory) else {
                throw UpdateError.appNotExtracted
            }
            guard let extractedVersion = UpdateSupport.bundleShortVersion(atAppURL: extractedApp) else {
                throw UpdateError.versionMismatch(expected: update.version.description, actual: "не указана")
            }
            guard let parsedExtracted = SemanticVersion(parsing: extractedVersion),
                  parsedExtracted == update.version else {
                throw UpdateError.versionMismatch(
                    expected: update.version.description,
                    actual: extractedVersion
                )
            }

            let finalTarget = try validateInstallTarget()
            guard finalTarget == targetApp else {
                throw UpdateError.installFailed("Папка приложения изменилась во время загрузки.")
            }

            let scriptURL = directory.appendingPathComponent("update-helper.sh")
            try updateHelperScript.write(to: scriptURL, atomically: true, encoding: .utf8)

            state = .installing
            try launchUpdateHelper(
                scriptURL: scriptURL,
                targetApp: targetApp,
                newApp: extractedApp,
                directory: directory
            )
            // Временную папку удалит помощник после замены приложения.
            temporaryDirectory = nil
            NSApplication.shared.terminate(nil)
        } catch {
            if let directory = temporaryDirectory {
                try? FileManager.default.removeItem(at: directory)
            }
            state = .error(message: UpdateSupport.message(for: error), releaseURL: update.releaseURL)
        }
    }

    private func downloadAsset(from url: URL, to destination: URL) async throws {
        guard UpdateSupport.isAllowedReleaseURL(url) else {
            throw UpdateError.invalidReleaseURL
        }
        let token = UUID()
        downloadToken = token
        defer {
            if downloadToken == token {
                downloadToken = UUID()
            }
            activeDownload = nil
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let downloader = UpdateFileDownloader(
                destinationURL: destination,
                progress: { [weak self] fraction in
                    Task { @MainActor [weak self] in
                        guard let self = self, self.downloadToken == token else { return }
                        guard case .downloading(_) = self.state else { return }
                        self.state = .downloading(progress: fraction)
                    }
                },
                completion: { result in
                    switch result {
                    case .success:
                        continuation.resume()
                    case .failure(let error):
                        continuation.resume(throwing: error)
                    }
                }
            )
            self.activeDownload = downloader
            let request = self.makeRequest(url: url, accept: "application/octet-stream", timeout: 30)
            downloader.start(
                request: request,
                configuration: Self.makeConfiguration(resourceTimeout: 600)
            )
        }
    }

    private func fileSHA256Hex(_ url: URL) async throws -> String {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    continuation.resume(returning: try rmSHA256HexFile(at: url))
                } catch {
                    continuation.resume(throwing: UpdateError.installFailed(
                        "Не удалось прочитать скачанный архив: \(error.localizedDescription)"
                    ))
                }
            }
        }
    }

    private func extractArchive(zipURL: URL, to directory: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try rmExtractZipArchive(zipURL: zipURL, to: directory)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func validateInstallTarget() throws -> URL {
        let targetApp = Bundle.main.bundleURL.standardizedFileURL.resolvingSymlinksInPath()
        guard UpdateSupport.isAppBundleURL(targetApp) else {
            throw UpdateError.invalidTargetBundle(targetApp.path)
        }
        if UpdateSupport.isRestrictedInstallPath(targetApp.path) {
            throw UpdateError.restrictedLocation(targetApp.path)
        }
        let parent = targetApp.deletingLastPathComponent()
        guard UpdateSupport.isWritableDirectory(parent) else {
            throw UpdateError.notWritable(parent.path)
        }
        return targetApp
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RadioMedvedUpdate-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func launchUpdateHelper(
        scriptURL: URL,
        targetApp: URL,
        newApp: URL,
        directory: URL
    ) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            scriptURL.path,
            String(ProcessInfo.processInfo.processIdentifier),
            targetApp.path,
            newApp.path,
            directory.path,
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw UpdateError.helperFailed(error.localizedDescription)
        }
    }

    private static func makeConfiguration(resourceTimeout: TimeInterval) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = resourceTimeout
        return configuration
    }
}

// MARK: - Streaming ZIP download

private final class UpdateFileDownloader: NSObject, URLSessionDownloadDelegate {
    private let destinationURL: URL
    private let progressHandler: (Double?) -> Void
    private let completionHandler: (Result<Void, Error>) -> Void
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var finished = false

    init(
        destinationURL: URL,
        progress: @escaping (Double?) -> Void,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        self.destinationURL = destinationURL
        self.progressHandler = progress
        self.completionHandler = completion
        super.init()
    }

    func start(request: URLRequest, configuration: URLSessionConfiguration) {
        let queue = OperationQueue()
        queue.name = "ru.radiomedved.mac.update-download"
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        self.session = session
        let task = session.downloadTask(with: request)
        self.task = task
        task.resume()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard !finished else { return }
        if totalBytesExpectedToWrite > 0 {
            let fraction = min(
                max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0),
                1
            )
            progressHandler(fraction)
        } else {
            progressHandler(nil)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard !finished else { return }
        guard let http = downloadTask.response as? HTTPURLResponse else {
            finish(.failure(UpdateError.invalidResponse))
            return
        }
        guard (200...299).contains(http.statusCode) else {
            finish(.failure(UpdateError.httpStatus(http.statusCode)))
            return
        }
        do {
            let fm = FileManager.default
            let parent = destinationURL.deletingLastPathComponent()
            if !fm.fileExists(atPath: parent.path) {
                try fm.createDirectory(at: parent, withIntermediateDirectories: true)
            }
            if fm.fileExists(atPath: destinationURL.path) {
                try fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: location, to: destinationURL)
            finish(.success(()))
        } catch {
            finish(.failure(UpdateError.downloadFailed(error.localizedDescription)))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard !finished else { return }
        if let error = error {
            finish(.failure(error))
            return
        }
        if let http = task.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            finish(.failure(UpdateError.httpStatus(http.statusCode)))
            return
        }
        finish(.failure(UpdateError.downloadFailed("Не удалось сохранить скачанный файл.")))
    }

    private func finish(_ result: Result<Void, Error>) {
        guard !finished else { return }
        finished = true
        session?.finishTasksAndInvalidate()
        session = nil
        task = nil
        completionHandler(result)
    }
}

// MARK: - File helpers

private func rmSHA256HexFile(at url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while true {
        let chunk = try handle.read(upToCount: 1_048_576) ?? Data()
        if chunk.isEmpty { break }
        hasher.update(data: chunk)
    }
    let digest = hasher.finalize()
    return digest.map { byte -> String in
        let hex = String(byte, radix: 16)
        return hex.count == 1 ? "0" + hex : hex
    }.joined()
}

private func rmExtractZipArchive(zipURL: URL, to directory: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    process.arguments = ["-x", "-k", zipURL.path, directory.path]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    do {
        try process.run()
    } catch {
        throw UpdateError.extractionFailed(error.localizedDescription)
    }
    process.waitUntilExit()
    guard process.terminationReason == .exit, process.terminationStatus == 0 else {
        throw UpdateError.extractionFailed("ditto завершился с кодом \(process.terminationStatus)")
    }
}

/// Ждёт завершения приложения по PID и заменяет `.app` после выхода.
/// Пути передаются аргументами и всегда заключены в кавычки; пользовательские
/// данные в текст скрипта не интерполируются.
private let updateHelperScript = """
#!/bin/sh
set -u

PID="$1"
APP="$2"
NEW="$3"
TMP="$4"
OLD="${APP}.old"

while kill -0 "$PID" 2>/dev/null; do
    /bin/sleep 1
done

/bin/rm -rf "$OLD" 2>/dev/null || true

if ! /bin/mv "$APP" "$OLD"; then
    /bin/rm -rf "$TMP" 2>/dev/null || true
    exit 1
fi

if ! /bin/mv "$NEW" "$APP"; then
    /bin/rm -rf "$APP" 2>/dev/null || true
    /bin/mv "$OLD" "$APP" 2>/dev/null || true
    /bin/rm -rf "$TMP" 2>/dev/null || true
    exit 1
fi

/bin/rm -rf "$OLD" 2>/dev/null || true
/usr/bin/xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
/usr/bin/open "$APP" >/dev/null 2>&1 || true
/bin/rm -rf "$TMP" 2>/dev/null || true
exit 0
"""
