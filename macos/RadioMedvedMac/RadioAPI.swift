import Foundation

// URLSession-клиент сайта radiomedved.ru. На macOS используется тот же набор
// эндпоинтов, что и в iOS-версии; сессия хранится в HTTPCookieStorage и
// дублируется в UserDefaults, чтобы вход переживал перезапуск приложения.

final class RadioAPI {
    private let session: URLSession
    private let cookieStoreKey = "rm_cookie_store_v1"

    init() {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.timeoutIntervalForRequest = 25
        config.timeoutIntervalForResource = 40
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
        restoreCookies()
    }

    private func persistCookies() {
        let cookies = HTTPCookieStorage.shared.cookies ?? []
        let items: [[String: String]] = cookies.map { cookie in
            [
                "name": cookie.name,
                "value": cookie.value,
                "domain": cookie.domain,
                "path": cookie.path,
                "expires": cookie.expiresDate.map { String($0.timeIntervalSince1970) } ?? "",
                "secure": cookie.isSecure ? "1" : "0",
            ]
        }
        UserDefaults.standard.set(items, forKey: cookieStoreKey)
    }

    private func restoreCookies() {
        guard let items = UserDefaults.standard.array(forKey: cookieStoreKey) as? [[String: String]] else { return }
        for item in items {
            guard let name = item["name"], let value = item["value"],
                  let domain = item["domain"], let path = item["path"] else { continue }
            var properties: [HTTPCookiePropertyKey: Any] = [
                .domain: domain,
                .path: path,
                .name: name,
                .value: value,
            ]
            if let rawExpires = item["expires"], let seconds = TimeInterval(rawExpires), seconds > 0 {
                properties[.expires] = Date(timeIntervalSince1970: seconds)
            }
            if item["secure"] == "1" {
                properties[.secure] = "TRUE"
            }
            if let cookie = HTTPCookie(properties: properties) {
                HTTPCookieStorage.shared.setCookie(cookie)
            }
        }
    }

    var vkLoginURL: String { baseURL + "/api/auth/vk" }

    private func buildURL(_ path: String, query: [(String, String?)] = []) -> URL {
        var components = URLComponents(string: baseURL + "/" + path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
        if !query.isEmpty {
            components?.queryItems = query.compactMap { pair in
                let (key, value) = pair
                guard let value = value, !value.isEmpty else { return nil }
                return URLQueryItem(name: key, value: value)
            }
        }
        return components?.url ?? URL(string: baseURL)!
    }

    private func request(
        method: String = "GET",
        path: String,
        query: [(String, String?)] = [],
        jsonBody: JSONDict? = nil,
        rawBody: Data? = nil,
        contentType: String? = nil
    ) async throws -> Any? {
        var request = URLRequest(url: buildURL(path, query: query))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
        if let jsonBody = jsonBody {
            request.httpBody = try? JSONSerialization.data(withJSONObject: jsonBody, options: [])
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        } else if let rawBody = rawBody {
            request.httpBody = rawBody
            if let contentType = contentType {
                request.setValue(contentType, forHTTPHeaderField: "Content-Type")
            }
        } else if method == "POST" || method == "PUT" || method == "PATCH" {
            request.httpBody = Data()
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        do {
            defer { persistCookies() }
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw APIError(status: 0, message: "Сервер вернул неожиданный ответ. Повторите попытку позже.")
            }
            if !(200...299).contains(http.statusCode) {
                var parsed: JSONDict?
                if let object = try? JSONSerialization.jsonObject(with: data) {
                    parsed = object as? JSONDict
                }
                let message = parsed?.strOrNil("error", "message") ?? "Ошибка сервера (код \(http.statusCode)). Попробуйте ещё раз."
                throw APIError(status: http.statusCode, message: message)
            }
            if http.statusCode == 204 || data.isEmpty { return nil }
            return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError(status: 0, message: "Нет подключения к интернету. Проверьте сеть и повторите попытку.")
        }
    }

    private func get(_ path: String, query: [(String, String?)] = []) async throws -> JSONDict? {
        let value = try await request(path: path, query: query)
        return value as? JSONDict
    }

    private func post(_ path: String, body: JSONDict? = nil) async throws -> JSONDict? {
        let value = try await request(method: "POST", path: path, jsonBody: body)
        return value as? JSONDict
    }

    func settings() async throws -> SiteSettings {
        let root = try await get("api/settings")
        return root.map(parseSettings) ?? SiteSettings()
    }

    func channels() async throws -> [Channel] {
        let root = try await get("api/channels")
        return root?.objects("items").map(parseChannel) ?? []
    }

    func nowPlaying(channel: String) async throws -> NowPlaying {
        guard let root = try await get("api/now-playing", query: [("channel", channel)]) else {
            throw APIError(status: 0, message: "Сервер не прислал данные о том, что сейчас в эфире.")
        }
        return parseNowPlaying(root, channelId: channel)
    }

    func streamURL(channel: String) async throws -> String? {
        let root = try await get("api/stream-url", query: [("channel", channel)])
        return absoluteURL(root?.strOrNil("url"))
    }

    func history(channel: String, date: String? = nil, hour: Int? = nil, limit: Int? = nil) async throws -> [HistoryItem] {
        let root = try await get(
            "api/history",
            query: [
                ("channel", channel),
                ("date", date),
                ("hour", hour.map(String.init)),
                ("limit", limit.map(String.init)),
            ]
        )
        return root?.objects("items").map(parseHistoryItem) ?? []
    }

    func historyHours(channel: String, date: String) async throws -> [HourCount] {
        let root = try await get("api/history/hours", query: [("channel", channel), ("date", date)])
        return root?.objects("items").map(parseHourCount) ?? []
    }

    func searchTracks(_ query: String) async throws -> [TrackItem] {
        let root = try await get("api/tracks/search", query: [("q", query)])
        return root?.objects("items").map(parseTrack) ?? []
    }

    func chart(channel: String) async throws -> ChartData {
        let root = try await get("api/chart", query: [("channel", channel)])
        return ChartData(
            updatedAt: root?.strOrNil("updated_at", "updatedAt", "chart_updated_at"),
            items: root?.objects("items").map(parseChartItem) ?? []
        )
    }

    func newSlots(channel: String) async throws -> [NewSlotItem] {
        let root = try await get("api/new", query: [("channel", channel)])
        return root?.objects("items").map(parseNewSlot) ?? []
    }

    func podcasts() async throws -> [Podcast] {
        let root = try await get("api/podcasts")
        return root?.objects("items").map(parsePodcast) ?? []
    }

    func trackDetails(id: Int) async throws -> TrackDetails? {
        guard let root = try await get("api/track/\(id)"), let trackObj = root.obj("track") else { return nil }
        return TrackDetails(
            track: parseTrack(trackObj),
            links: root.objects("links").map(parseExternalLink),
            comments: root.objects("comments").map(parseComment)
        )
    }

    func trackById(id: Int) async throws -> TrackItem? {
        guard let root = try await get("api/tracks/\(id)") else { return nil }
        return parseTrack(root)
    }

    func sendAuthCode(email: String, website: String = "") async throws -> SendCodeResult {
        let root = try await post("api/auth/send-code", body: ["email": email, "website": website])
        let cooldown = root?.int("cooldown") ?? 60
        return SendCodeResult(cooldown: cooldown, isNew: root?.bool("isNew") ?? false)
    }

    func verifyAuthCode(email: String, code: String, username: String?, gender: String?) async throws -> AuthResult {
        var body: JSONDict = ["email": email, "code": code]
        if let username = username, !username.isEmpty { body["username"] = username }
        if let gender = gender, !gender.isEmpty { body["gender"] = gender }
        guard let root = try await post("api/auth/verify-code", body: body),
              let userObj = root.obj("user") else {
            throw APIError(status: 0, message: "Не удалось загрузить профиль. Повторите попытку.")
        }
        return AuthResult(user: parseUser(userObj), isNew: root.bool("isNew"))
    }

    func login(email: String, password: String) async throws -> AuthResult {
        guard let root = try await post("api/auth/login", body: ["email": email, "password": password]),
              let userObj = root.obj("user") else {
            throw APIError(status: 0, message: "Не удалось загрузить профиль. Повторите попытку.")
        }
        return AuthResult(user: parseUser(userObj), isNew: false)
    }

    func logout() async throws {
        _ = try? await post("api/auth/logout")
        if let cookies = HTTPCookieStorage.shared.cookies {
            cookies.forEach { HTTPCookieStorage.shared.deleteCookie($0) }
        }
        UserDefaults.standard.removeObject(forKey: cookieStoreKey)
    }

    func me() async throws -> User? {
        do {
            guard let root = try await get("api/auth/me") else { return nil }
            if let userObj = root.obj("user") {
                return parseUser(userObj)
            }
            if root.strOrNil("id") != nil {
                return parseUser(root)
            }
            return nil
        } catch let error as APIError where error.isUnauthorized {
            return nil
        } catch {
            throw error
        }
    }

    func vkConfig() async throws -> VkConfig {
        let root = try await get("api/auth/vk/config")
        return VkConfig(enabled: root?.bool("enabled") ?? false)
    }

    func profile() async throws -> ProfileData? {
        guard let root = try await get("api/me"), let userObj = root.obj("user") else { return nil }
        let statsObj = root.obj("stats")
        let stats = ProfileStats(
            favorites: statsObj?.int("favorites") ?? 0,
            comments: statsObj?.int("comments") ?? 0,
            tests: statsObj?.int("tests") ?? 0
        )
        return ProfileData(
            user: parseUser(userObj),
            stats: stats,
            tests: root.objects("tests").map(parseTestSessionSummary)
        )
    }

    func updateProfile(username: String?, bio: String?) async throws {
        var body: JSONDict = [:]
        if let username = username, !username.trimmingCharacters(in: .whitespaces).isEmpty { body["username"] = username }
        if let bio = bio, !bio.trimmingCharacters(in: .whitespaces).isEmpty { body["bio"] = bio }
        _ = try await request(method: "PATCH", path: "api/me", jsonBody: body)
    }

    func changePassword(current: String, next: String) async throws {
        _ = try await post("api/me/change-password", body: ["current": current, "next": next])
    }

    func sendProfileVerificationCode() async throws -> (cooldown: Int, email: String) {
        let root = try await post("api/me/send-verification-code")
        let cooldown = root?.int("cooldown") ?? 60
        return (cooldown, root?.str("email") ?? "")
    }

    func verifyProfileEmail(code: String) async throws {
        _ = try await post("api/me/verify-email", body: ["code": code])
    }

    func deleteAvatar() async throws {
        _ = try await request(method: "DELETE", path: "api/me/avatar")
    }

    func uploadAvatar(data: Data, filename: String, mimeType: String) async throws -> String? {
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        let value = try await request(
            method: "POST",
            path: "api/me/avatar",
            rawBody: body,
            contentType: "multipart/form-data; boundary=\(boundary)"
        )
        let result = value as? JSONDict
        return absoluteURL(result?.strOrNil("avatar_url"))
    }

    func meState() async throws -> MeState {
        guard let root = try await get("api/me/state") else {
            return MeState(favorites: [], likes: [], volume: nil)
        }
        func intSet(_ key: String) -> Set<Int> {
            Set(root.array(key).compactMap { value -> Int? in
                if let n = value as? NSNumber { return n.intValue }
                if let s = value as? String { return Int(s) }
                return nil
            })
        }
        let volume: Float? = Float(root.str("volume")).map { min(max($0, 0), 1) }
        return MeState(favorites: intSet("favorites"), likes: intSet("likes"), volume: volume)
    }

    func toggleFavorite(trackId: Int) async throws -> Bool {
        let root = try await post("api/me/favorites/\(trackId)")
        return root?.bool("favorited") ?? false
    }

    func saveVolume(_ value: Float) async throws {
        _ = try await request(method: "PUT", path: "api/me/volume", jsonBody: ["value": Double(value)])
    }

    func favorites() async throws -> [TrackItem] {
        let root = try await get("api/me/favorites")
        return root?.objects("items").map(parseTrack) ?? []
    }

    func myComments() async throws -> [MyComment] {
        let root = try await get("api/me/comments")
        return root?.objects("items").map(parseMyComment) ?? []
    }

    func testEligibility() async throws -> TestEligibility {
        let root = try await get("api/test/eligibility")
        return TestEligibility(
            allowed: root == nil ? true : root!.boolDefault(true, "allowed"),
            waitSec: root?.int("waitSec") ?? 0,
            cooldownHours: root?.int("cooldownHours") ?? 0,
            pendingSessionId: root?.strOrNil("pendingSessionId")
        )
    }

    func testStart(limit: Int) async throws -> TestSession {
        guard let root = try await post("api/test/start", body: ["limit": limit]) else {
            throw APIError(status: 0, message: "Сервер не прислал вопросы теста. Попробуйте ещё раз.")
        }
        let tracks = root.objects("tracks").map { item in
            TestTrack(
                id: item.int("id"),
                title: item.str("title"),
                artist: item.str("artist"),
                coverURL: absoluteURL(item.strOrNil("cover", "cover_url")),
                clipURL: absoluteURL(item.strOrNil("clipUrl", "clip_url"))
            )
        }
        let answered = (root.array("answered")).count
        return TestSession(
            sessionId: root.str("sessionId", "session_id"),
            tracks: tracks,
            answered: answered > 0 ? answered : root.int("answered")
        )
    }

    func testAnswer(sessionId: String, trackId: Int, score: Int, verdict: String) async throws {
        _ = try await post(
            "api/test/answer",
            body: ["sessionId": sessionId, "trackId": trackId, "score": score, "verdict": verdict]
        )
    }

    func testFinish(sessionId: String) async throws {
        _ = try await post("api/test/finish", body: ["sessionId": sessionId])
    }

    func testHistory() async throws -> [TestHistoryItem] {
        let root = try await get("api/test/history")
        return root?.objects("items").map(parseTestHistoryItem) ?? []
    }

    func postComment(trackId: Int, body: String) async throws -> (comment: CommentItem?, autoHidden: Bool) {
        let root = try await post("api/track/\(trackId)/comments", body: ["body": body])
        return (root?.obj("comment").map(parseComment), root?.bool("autoHidden") ?? false)
    }

    func likeComment(trackId: Int, commentId: Int) async throws -> (likesCount: Int, liked: Bool) {
        let root = try await post("api/track/\(trackId)/comments/\(commentId)/like")
        return (root?.int("likes_count") ?? 0, root?.bool("liked", "is_liked") ?? false)
    }

    func deleteComment(trackId: Int, commentId: Int) async throws {
        _ = try await request(method: "DELETE", path: "api/track/\(trackId)/comments/\(commentId)")
    }

    func fetchData(_ urlString: String) async -> Data? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.setValue(AppInfo.userAgent, forHTTPHeaderField: "User-Agent")
        let result = try? await session.data(for: request)
        return result?.0
    }

    func importCookies(_ cookies: [HTTPCookie]) {
        for cookie in cookies {
            var properties: [HTTPCookiePropertyKey: Any] = [
                .domain: cookie.domain,
                .path: cookie.path,
                .name: cookie.name,
                .value: cookie.value,
            ]
            if let expires = cookie.expiresDate { properties[.expires] = expires }
            if cookie.isSecure { properties[.secure] = "TRUE" }
            if let newCookie = HTTPCookie(properties: properties) {
                HTTPCookieStorage.shared.setCookie(newCookie)
            }
        }
        persistCookies()
    }
}
