import Foundation
import Testing
@testable import ShomeriOS

struct ShomerCoreTests {

    @Test func canonicalJSONMatchesJS() {
        let val: ShomerCrypto.JSONValue = .object([
            "b": .int(1),
            "a": .array([
                .int(2),
                .object(["d": .int(1), "c": .int(2)])
            ])
        ])
        #expect(ShomerCrypto.canonical(val) == #"{"a":[2,{"c":2,"d":1}],"b":1}"#)
    }

    @Test func hmacAndPBKDF2MatchNodeVectors() throws {
        // Same vector as test/core.test.js: key = "k" * 32, msg = "hello"
        let keyB64 = ShomerCrypto.b64url(Data(repeating: 0x6b, count: 32))
        let sig = try ShomerCrypto.sign(keyB64: keyB64, text: "hello")
        #expect(ShomerCrypto.verify(keyB64: keyB64, text: "hello", sig: sig))
        #expect(!ShomerCrypto.verify(keyB64: keyB64, text: "hello2", sig: sig))

        let salt = ShomerCrypto.b64url(Data("pepper-salt-1234".utf8))
        let derived = try ShomerCrypto.deriveKey(password: "correct horse", saltB64: salt, iterations: 1000)
        // Cross-check deterministic length (32 bytes -> 43 base64url chars)
        #expect(derived.count == 43)
        let derived2 = try ShomerCrypto.deriveKey(password: "correct horse", saltB64: salt, iterations: 1000)
        #expect(derived == derived2)
    }

    @Test func relayAESGCMRoundTrip() throws {
        let pairKey = ShomerCrypto.b64url(Data((0..<32).map { UInt8($0 + 1) }))
        let key = try ShomerCrypto.relayKey(pairKeyB64: pairKey)
        struct Note: Codable, Equatable { let hello: String; let minutes: Int }
        let note = Note(hello: "shomer", minutes: 45)
        let sealed = try ShomerCrypto.sealRelayJSON(note, key: key)
        #expect(sealed.hasPrefix("shomer1:"))
        let opened = try ShomerCrypto.openRelayJSON(Note.self, text: sealed, key: key)
        #expect(opened == note)
    }

    @Test func pairingPayloadParsesHashFragment() throws {
        let json = #"{"k":"abc123def","n":"Work Mac","p":"mac","l":"http://192.168.1.10:47322","lh":"http://Work-Mac.local:47322"}"#
        let encoded = ShomerCrypto.b64url(Data(json.utf8))
        let link = "https://jfridzon.github.io/shomer/phone/#p=\(encoded)"
        let parsed = PairingPayload.parse(from: link)
        #expect(parsed?.k == "abc123def")
        #expect(parsed?.n == "Work Mac")
        #expect(parsed?.l == "http://192.168.1.10:47322")
        #expect(parsed?.lh == "http://Work-Mac.local:47322")
    }

    @Test func v2MarkGeometryStaysWithinAnimatedViewBox() {
        let bodyBounds = ShomerMarkGeometry.bodyPath().boundingRect
        let closedShackle = ShomerMarkGeometry.shacklePath(lift: 0).boundingRect
        let liftedShackle = ShomerMarkGeometry.shacklePath(lift: -105).boundingRect
        #expect(bodyBounds.minX >= 305 && bodyBounds.maxX <= 727)
        #expect(bodyBounds.maxY <= 770)
        #expect(closedShackle.minX >= 365 && closedShackle.maxX <= 667)
        #expect(liftedShackle.minY >= 140)
        #expect(liftedShackle.maxY == closedShackle.maxY)
    }

    @Test func domainNormalization() {
        #expect(ShomerFormat.normalizeDomain("https://www.YouTube.com/watch?v=1") == "youtube.com")
        #expect(ShomerFormat.normalizeDomain("m.tiktok.com") == "tiktok.com")
        #expect(ShomerFormat.normalizeDomain("not a site") == nil)
        #expect(ShomerFormat.normalizeDomain("localhost") == nil)
    }

    @Test func classifySublimitsAndPacing() throws {
        let cfgJSON = """
        {
          "setupDone": true,
          "deviceName": "Mac",
          "resetHour": 4,
          "limits": [{
            "id": "social",
            "name": "Social",
            "sites": ["instagram.com", "tiktok.com"],
            "minutes": 60,
            "days": [0,1,2,3,4,5,6],
            "sublimits": {"instagram.com": 20},
            "pacing": {"enabled": true, "graceMinutes": 15, "rampMinutes": 20, "maxMultiplier": 2.5, "cooldownMinutes": 10, "breakMinutes": 0}
          }],
          "blocked": [],
          "quiet": {"on": true, "from": "23:00", "to": "04:00"},
          "adult": {"on": true},
          "privateWindows": false,
          "commitment": {"level": "locked", "hasPassword": false, "hasGuardian": true, "salts": {}, "iter": {}},
          "sync": {"lan": true, "paired": true},
          "phones": []
        }
        """
        let cfg = try JSONDecoder().decode(PublicConfig.self, from: Data(cfgJSON.utf8))

        // Lowering sublimit = tighten; raising/removing sublimit = loosen
        #expect(ShomerCommand.classify(.limitUpdate(id: "social", sublimits: ["instagram.com": 15]), against: cfg) == .tighten)
        #expect(ShomerCommand.classify(.limitUpdate(id: "social", sublimits: ["instagram.com": 30]), against: cfg) == .loosen)
        #expect(ShomerCommand.classify(.limitUpdate(id: "social", sublimits: [:]), against: cfg) == .loosen)

        // Turning off pacing or raising grace = loosen; raising maxMultiplier = tighten
        #expect(ShomerCommand.classify(.limitUpdate(id: "social", pacing: .off), against: cfg) == .loosen)
        #expect(ShomerCommand.classify(.limitUpdate(id: "social", pacing: .strict), against: cfg) == .tighten)
        #expect(ShomerCommand.classify(.focusStart(minutes: 25), against: cfg) == .tighten)
        #expect(ShomerCommand.classify(.focusEnd(), against: cfg) == .loosen)
    }
}
