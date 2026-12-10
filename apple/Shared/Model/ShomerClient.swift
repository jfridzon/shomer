import CryptoKit
import Foundation

// MARK: - App Group / Shared Coordinated Storage

public enum ShomerAppGroup {
    public static var groupIdentifier: String? {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "ShomerAppGroup") as? String,
           !raw.isEmpty, !raw.contains("$(") {
            return raw
        }
        return nil
    }

    public static var containerURL: URL {
        if let id = groupIdentifier,
           let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
            return url
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("ShomerNative", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func read<T: Decodable>(_ type: T.Type, filename: String) -> T? {
        let url = containerURL.appendingPathComponent(filename)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        var out: T?
        let coord = NSFileCoordinator()
        coord.coordinate(readingItemAt: url, options: [], error: nil) { readURL in
            if let data = try? Data(contentsOf: readURL) {
                out = try? JSONDecoder().decode(T.self, from: data)
            }
        }
        return out
    }

    public static func write<T: Encodable>(_ value: T, filename: String) {
        let url = containerURL.appendingPathComponent(filename)
        guard let data = try? JSONEncoder().encode(value) else { return }
        let coord = NSFileCoordinator()
        coord.coordinate(writingItemAt: url, options: .forReplacing, error: nil) { writeURL in
            try? data.write(to: writeURL, options: .atomic)
        }
    }

    public static func remove(filename: String) {
        let url = containerURL.appendingPathComponent(filename)
        try? FileManager.default.removeItem(at: url)
    }
}

// MARK: - macOS Local Service Client (127.0.0.1:47321)

public final class LocalMacClient: @unchecked Sendable {
    public let port: Int
    public let dataDir: String
    private let session: URLSession

    public init(
        port: Int = Int(ProcessInfo.processInfo.environment["SHOMER_PORT"] ?? "") ?? 47321,
        dataDir: String = ProcessInfo.processInfo.environment["SHOMER_DATA"] ?? "/Library/Application Support/Shomer"
    ) {
        self.port = port
        self.dataDir = dataDir
        let conf = URLSessionConfiguration.ephemeral
        conf.timeoutIntervalForRequest = 10
        self.session = URLSession(configuration: conf)
    }

    public var baseURL: URL { URL(string: "http://127.0.0.1:\(port)")! }

    public func readToken() -> String? {
        guard let raw = try? String(contentsOfFile: "\(dataDir)/token", encoding: .utf8) else { return nil }
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    public func fetchState() async throws -> ShomerSnapshot {
        guard let token = readToken() else { throw ClientError.noToken }
        var req = URLRequest(url: baseURL.appendingPathComponent("api/state"))
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await session.data(for: req)
        try checkHTTP(resp, data: data)
        return try JSONDecoder().decode(ShomerSnapshot.self, from: data)
    }

    public func sendCommand(_ cmd: ShomerCommand, password: String? = nil) async throws -> CommandResult {
        guard let token = readToken() else { throw ClientError.noToken }
        struct Body: Encodable { let cmd: ShomerCommand; let password: String?; let from: String }
        var req = URLRequest(url: baseURL.appendingPathComponent("api/command"))
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(Body(cmd: cmd, password: password, from: "This computer"))
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode == 401 { throw ClientError.unauthorized }
        return try JSONDecoder().decode(CommandResult.self, from: data)
    }

    public func createPairingLink() async throws -> PairingLinkResponse {
        guard let token = readToken() else { throw ClientError.noToken }
        var req = URLRequest(url: baseURL.appendingPathComponent("api/pair"))
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await session.data(for: req)
        try checkHTTP(resp, data: data)
        return try JSONDecoder().decode(PairingLinkResponse.self, from: data)
    }

    public func iconURL(for domain: String) -> URL? {
        guard let token = readToken(),
              let encodedD = domain.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let encodedK = token.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        return URL(string: "http://127.0.0.1:\(port)/api/icon?d=\(encodedD)&k=\(encodedK)")
    }

    private func checkHTTP(_ resp: URLResponse, data: Data) throws {
        guard let http = resp as? HTTPURLResponse else { throw ClientError.badResponse }
        if http.statusCode == 401 { throw ClientError.unauthorized }
        if !(200...299).contains(http.statusCode) {
            if let r = try? JSONDecoder().decode(CommandResult.self, from: data), let err = r.error {
                throw ClientError.server(err)
            }
            throw ClientError.http(http.statusCode)
        }
    }
}

// MARK: - iPhone Remote Client (Same Wi-Fi :47322 + GitHub Private Relay)

public final class PhoneRemoteClient: @unchecked Sendable {
    public enum Transport: String, Sendable {
        case wifi = "Wi-Fi"
        case github = "GitHub"
    }

    public let pairing: PairingPayload
    public private(set) var lastTransport: Transport?
    private var activeLanBase: String?
    private var githubEtag: String?
    private var cachedSnapshot: ShomerSnapshot?
    private let session: URLSession

    public init(pairing: PairingPayload) {
        self.pairing = pairing
        let conf = URLSessionConfiguration.ephemeral
        conf.timeoutIntervalForRequest = 8
        conf.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: conf)
    }

    private var wifiCandidates: [String] {
        var out: [String] = []
        for c in [activeLanBase, pairing.l, pairing.lh] {
            if let c, !c.isEmpty, !out.contains(c) { out.append(c) }
        }
        return out
    }

    public func fetchState() async throws -> (snapshot: ShomerSnapshot, via: Transport) {
        if !wifiCandidates.isEmpty {
            var lastWifiError: Error?
            for base in wifiCandidates {
                guard let lanURL = URL(string: base) else { continue }
                do {
                    let (ts, sig) = try ShomerCrypto.signRead(pairKeyB64: pairing.k, path: "/api/remote/state")
                    var comps = URLComponents(url: lanURL.appendingPathComponent("api/remote/state"), resolvingAgainstBaseURL: false)!
                    comps.queryItems = [
                        URLQueryItem(name: "ts", value: String(ts)),
                        URLQueryItem(name: "sig", value: sig),
                    ]
                    var req = URLRequest(url: comps.url!)
                    req.timeoutInterval = 3.0
                    let (data, resp) = try await session.data(for: req)
                    if let http = resp as? HTTPURLResponse {
                        if http.statusCode == 401 { throw ClientError.unpaired }
                        if http.statusCode == 200 {
                            let snap = try JSONDecoder().decode(ShomerSnapshot.self, from: data)
                            activeLanBase = base
                            lastTransport = .wifi
                            cachedSnapshot = snap
                            return (snap, .wifi)
                        }
                        if http.statusCode == 403 && pairing.g == nil {
                            lastWifiError = ClientError.server("Wi-Fi access is off on \(pairing.n).")
                        }
                    }
                } catch let e as ClientError {
                    if case .unpaired = e { throw e }
                    lastWifiError = e
                } catch {
                    lastWifiError = error
                }
            }
            if pairing.g == nil {
                if let e = lastWifiError as? ClientError { throw e }
                throw ClientError.server("Can't reach \(pairing.n). Make sure your iPhone is on the same Wi-Fi.")
            }
        }

        if let gh = pairing.g {
            let key = try ShomerCrypto.relayKey(pairKeyB64: pairing.k)
            let read = try await githubRead(repo: gh.r, token: gh.t, path: "state.json", ref: "state", etag: githubEtag)
            guard let read else {
                throw ClientError.server("Waiting for \(pairing.n) to publish its first update.")
            }
            if !read.unchanged {
                githubEtag = read.etag
                cachedSnapshot = try ShomerCrypto.openRelayJSON(ShomerSnapshot.self, text: read.text, key: key)
            }
            guard let snap = cachedSnapshot else {
                throw ClientError.server("Waiting for \(pairing.n) to publish state.")
            }
            lastTransport = .github
            return (snap, .github)
        }

        throw ClientError.server("No sync route configured.")
    }

    public func sendCommand(
        _ cmd: ShomerCommand,
        from phoneName: String,
        password: String? = nil,
        salt: String? = nil,
        iterations: Int? = nil
    ) async throws -> CommandResult {
        let env = try ShomerCrypto.sealRemoteCommand(
            pairKeyB64: pairing.k,
            cmd: cmd,
            from: phoneName,
            password: password,
            salt: salt,
            iterations: iterations
        )

        if !wifiCandidates.isEmpty, lastTransport != .github {
            for base in wifiCandidates {
                guard let lanURL = URL(string: base) else { continue }
                do {
                    var req = URLRequest(url: lanURL.appendingPathComponent("api/remote/command"))
                    req.httpMethod = "POST"
                    req.timeoutInterval = 10
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.httpBody = try JSONEncoder().encode(env)
                    let (data, resp) = try await session.data(for: req)
                    if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) {
                        activeLanBase = base
                        lastTransport = .wifi
                        return try JSONDecoder().decode(CommandResult.self, from: data)
                    }
                } catch {
                    continue
                }
            }
            if pairing.g == nil {
                return CommandResult(id: nil, status: "error", summary: nil, error: "Can't reach \(pairing.n).", auth: nil, delayMs: nil, applyAt: nil, until: nil)
            }
        }

        if let gh = pairing.g {
            let key = try ShomerCrypto.relayKey(pairKeyB64: pairing.k)
            let cipher = try ShomerCrypto.sealRelayJSON(env, key: key)
            try await githubWrite(repo: gh.r, token: gh.t, path: "inbox/\(env.id).json", content: cipher)
            githubEtag = nil
            return CommandResult(id: env.id, status: "sent", summary: nil, error: nil, auth: nil, delayMs: nil, applyAt: nil, until: nil)
        }

        return CommandResult(id: nil, status: "error", summary: nil, error: "No way to reach \(pairing.n).", auth: nil, delayMs: nil, applyAt: nil, until: nil)
    }

    public func iconURL(for domain: String, snapshot: ShomerSnapshot?) -> URL? {
        if lastTransport == .wifi,
           let lan = activeLanBase ?? pairing.l,
           let sig = snapshot?.iconSigs?[domain],
           let dEsc = domain.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
           let sEsc = sig.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            return URL(string: "\(lan)/api/icon?d=\(dEsc)&s=\(sEsc)")
        }
        if let dataURI = snapshot?.icons?[domain] {
            return URL(string: dataURI)
        }
        return URL(string: "https://\(domain)/favicon.ico")
    }

    // MARK: - GitHub REST API

    private struct GitHubContent: Decodable {
        let content: String?
        let sha: String?
    }

    private func githubRead(repo: String, token: String, path: String, ref: String, etag: String?) async throws -> (text: String, etag: String?, unchanged: Bool)? {
        var comps = URLComponents(string: "https://api.github.com/repos/\(repo)/contents/\(path)")!
        comps.queryItems = [URLQueryItem(name: "ref", value: ref)]
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        if let etag { req.setValue(etag, forHTTPHeaderField: "If-None-Match") }

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw ClientError.badResponse }
        if http.statusCode == 304 { return ("", etag, true) }
        if http.statusCode == 404 { return nil }
        guard (200...299).contains(http.statusCode) else { throw ClientError.http(http.statusCode) }
        let decoded = try JSONDecoder().decode(GitHubContent.self, from: data)
        let clean = (decoded.content ?? "").replacingOccurrences(of: "\\s", with: "", options: .regularExpression)
        guard let raw = Data(base64Encoded: clean), let text = String(data: raw, encoding: .utf8) else {
            throw ClientError.badResponse
        }
        return (text, http.value(forHTTPHeaderField: "ETag"), false)
    }

    private func githubWrite(repo: String, token: String, path: String, content: String) async throws {
        let url = URL(string: "https://api.github.com/repos/\(repo)/contents/\(path)")!
        struct PutBody: Encodable { let message: String; let content: String }
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let b64 = Data(content.utf8).base64EncodedString()
        req.httpBody = try JSONEncoder().encode(PutBody(message: "shomer: phone", content: b64))
        let (_, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            throw ClientError.http(code)
        }
    }
}

public enum ClientError: Error, LocalizedError {
    case noToken, unauthorized, unpaired, badResponse, http(Int), server(String)

    public var errorDescription: String? {
        switch self {
        case .noToken: return "Shomer’s service is not running yet."
        case .unauthorized: return "Invalid service token."
        case .unpaired: return "This phone is no longer paired. Scan the QR code on your computer again."
        case .badResponse: return "Unexpected response from service."
        case .http(let code): return "Network error (\(code))."
        case .server(let msg): return msg
        }
    }
}
