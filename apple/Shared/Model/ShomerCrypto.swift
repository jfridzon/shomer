import CommonCrypto
import CryptoKit
import Foundation

/// Byte-compatible cryptographic primitives matching src/core/crypto.js, remote.js and relay.js.
public enum ShomerCrypto {

    // MARK: - Base64 / Base64URL

    public static func b64url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func unb64url(_ str: String) -> Data? {
        var s = str
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: s)
    }

    public static func randomB64(_ count: Int = 12) -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return b64url(Data(bytes))
    }

    // MARK: - Canonical JSON (sorted keys, no whitespace)

    public enum JSONValue: Equatable, Sendable {
        case null
        case bool(Bool)
        case int(Int)
        case double(Double)
        case string(String)
        case array([JSONValue])
        case object([String: JSONValue])

        public var serialized: String {
            switch self {
            case .null: return "null"
            case .bool(let b): return b ? "true" : "false"
            case .int(let i): return String(i)
            case .double(let d):
                if d.rounded(.towardZero) == d && abs(d) < 1e15 {
                    return String(Int64(d))
                }
                return String(d)
            case .string(let s): return encodeString(s)
            case .array(let arr): return "[" + arr.map(\.serialized).joined(separator: ",") + "]"
            case .object(let dict):
                let keys = dict.keys.sorted()
                return "{" + keys.map { encodeString($0) + ":" + (dict[$0]?.serialized ?? "null") }.joined(separator: ",") + "}"
            }
        }

        private func encodeString(_ s: String) -> String {
            let data = try! JSONEncoder().encode(s)
            return String(data: data, encoding: .utf8)!
        }
    }

    public static func canonical(_ value: JSONValue) -> String {
        value.serialized
    }

    // MARK: - HMAC-SHA256 & PBKDF2-SHA256

    public static func sign(keyB64: String, text: String) throws -> String {
        guard let keyData = unb64url(keyB64) else {
            throw CryptoError.invalidKey
        }
        let key = SymmetricKey(data: keyData)
        let mac = HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: key)
        return b64url(Data(mac))
    }

    public static func verify(keyB64: String, text: String, sig: String) -> Bool {
        guard let computed = try? sign(keyB64: keyB64, text: text) else { return false }
        return safeEqual(computed, sig)
    }

    public static func deriveKey(password: String, saltB64: String, iterations: Int = 210_000) throws -> String {
        guard let saltData = unb64url(saltB64) else {
            throw CryptoError.invalidSalt
        }
        let pwNorm = password.precomposedStringWithCompatibilityMapping
        let pwData = Data(pwNorm.utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        let status = derived.withUnsafeMutableBytes { outBuf in
            saltData.withUnsafeBytes { saltBuf in
                pwData.withUnsafeBytes { pwBuf in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        pwBuf.bindMemory(to: Int8.self).baseAddress,
                        pwData.count,
                        saltBuf.bindMemory(to: UInt8.self).baseAddress,
                        saltData.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(iterations),
                        outBuf.bindMemory(to: UInt8.self).baseAddress,
                        32
                    )
                }
            }
        }
        guard status == kCCSuccess else { throw CryptoError.keyDerivationFailed }
        return b64url(Data(derived))
    }

    public static func safeEqual(_ a: String, _ b: String) -> Bool {
        let ab = Array(a.utf8), bb = Array(b.utf8)
        guard ab.count == bb.count else { return false }
        var diff: UInt8 = 0
        for i in ab.indices { diff |= ab[i] ^ bb[i] }
        return diff == 0
    }

    // MARK: - AES-256-GCM GitHub Relay Envelope ("shomer1:...")

    public static func relayKey(pairKeyB64: String) throws -> SymmetricKey {
        guard let pairBytes = unb64url(pairKeyB64) else {
            throw CryptoError.invalidKey
        }
        var input = Data("shomer-relay-v1:".utf8)
        input.append(pairBytes)
        let digest = SHA256.hash(data: input)
        return SymmetricKey(data: Data(digest))
    }

    public static func sealRelayJSON<T: Encodable>(_ value: T, key: SymmetricKey) throws -> String {
        let pt = try JSONEncoder().encode(value)
        let sealed = try AES.GCM.seal(pt, using: key)
        guard let combined = sealed.combined else { throw CryptoError.encryptionFailed }
        return "shomer1:" + combined.base64EncodedString()
    }

    public static func openRelayJSON<T: Decodable>(_ type: T.Type, text: String, key: SymmetricKey) throws -> T {
        guard text.hasPrefix("shomer1:") else { throw CryptoError.badEnvelope }
        let rawB64 = String(text.dropFirst(8)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let combined = Data(base64Encoded: rawB64) else { throw CryptoError.badEnvelope }
        let box = try AES.GCM.SealedBox(combined: combined)
        let pt = try AES.GCM.open(box, using: key)
        return try JSONDecoder().decode(T.self, from: pt)
    }

    // MARK: - Signed Remote Command Envelope

    public struct SealedEnvelope: Encodable, Sendable {
        public let v: Int
        public let id: String
        public let ts: Int64
        public let from: String
        public let cmd: ShomerCommand
        public let sig: String
        public let proof: String?
    }

    public static func sealRemoteCommand(
        pairKeyB64: String,
        cmd: ShomerCommand,
        from: String,
        password: String? = nil,
        salt: String? = nil,
        iterations: Int? = nil,
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) throws -> SealedEnvelope {
        let id = randomB64(12)
        let safeFrom = String(from.prefix(40))
        let bodyJSON: JSONValue = .object([
            "cmd": cmd.jsonValue,
            "from": .string(safeFrom),
            "id": .string(id),
            "ts": .int(Int(nowMs)),
            "v": .int(1)
        ])
        let sig = try sign(keyB64: pairKeyB64, text: canonical(bodyJSON))

        var proof: String? = nil
        if let password, !password.isEmpty, let salt, let iterations {
            let derived = try deriveKey(password: password, saltB64: salt, iterations: iterations)
            let proofJSON: JSONValue = .object([
                "cmd": cmd.jsonValue,
                "id": .string(id),
                "ts": .int(Int(nowMs))
            ])
            proof = try sign(keyB64: derived, text: canonical(proofJSON))
        }

        return SealedEnvelope(v: 1, id: id, ts: nowMs, from: safeFrom, cmd: cmd, sig: sig, proof: proof)
    }

    public static func signRead(pairKeyB64: String, path: String, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) throws -> (ts: Int64, sig: String) {
        let sig = try sign(keyB64: pairKeyB64, text: "GET \(path) \(nowMs)")
        return (nowMs, sig)
    }

    public enum CryptoError: Error, LocalizedError {
        case invalidKey, invalidSalt, keyDerivationFailed, encryptionFailed, badEnvelope

        public var errorDescription: String? {
            switch self {
            case .invalidKey: return "Invalid pairing key."
            case .invalidSalt: return "Invalid password salt."
            case .keyDerivationFailed: return "Could not verify password."
            case .encryptionFailed: return "Could not encrypt message."
            case .badEnvelope: return "Unreadable Shomer message."
            }
        }
    }
}
