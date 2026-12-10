import AVFoundation
import Foundation

/// Synthesizes crisp mechanical padlock click WAV buffers in memory for the 4 presets.
public final class ShomerSoundPlayer: @unchecked Sendable {
    public static let shared = ShomerSoundPlayer()
    private var players: [String: AVAudioPlayer] = [:]
    private let queue = DispatchQueue(label: "shomer.sound")

    private init() {}

    public func play(_ preset: LockSoundPreset, unlock: Bool = false) {
        guard preset != .off else { return }
        let key = "\(preset.rawValue)-\(unlock ? "u" : "l")"
        queue.async { [weak self] in
            guard let self else { return }
            let player: AVAudioPlayer?
            if let existing = self.players[key] {
                player = existing
            } else {
                let data = self.renderWAV(preset: preset, unlock: unlock)
                player = try? AVAudioPlayer(data: data)
                player?.prepareToPlay()
                if let player { self.players[key] = player }
            }
            player?.currentTime = 0
            player?.volume = 0.72
            player?.play()
        }
    }

    private func renderWAV(preset: LockSoundPreset, unlock: Bool) -> Data {
        let sr = 44100.0
        let duration = 0.14
        let n = Int(sr * duration)
        var samples = [Double](repeating: 0, count: n)

        func addTone(at t0: Double, f0: Double, f1: Double, dur: Double, gain: Double) {
            let start = Int(t0 * sr)
            let count = Int(dur * sr)
            var phase = 0.0
            for i in 0..<count where start + i < n {
                let u = Double(i) / Double(max(1, count))
                let f = f0 * pow(max(0.05, f1 / f0), u)
                phase += 2.0 * .pi * f / sr
                let env = pow(1.0 - u, 3.2)
                samples[start + i] += sin(phase) * gain * env
            }
        }

        func addMetallicClick(at t0: Double, freq: Double, dur: Double, gain: Double, decay: Double = 6.0) {
            let start = Int(t0 * sr)
            let count = Int(dur * sr)
            var seed: UInt64 = 0x5EED1234
            var prev = 0.0
            for i in 0..<count where start + i < n {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let white = Double(Int64(bitPattern: seed) >> 33) / Double(1 << 30)
                let u = Double(i) / Double(max(1, count))
                let ring = sin(2.0 * .pi * freq * (Double(i) / sr)) * 0.65 + (white - prev) * 0.35
                prev = white * 0.5
                samples[start + i] += ring * gain * pow(1.0 - u, decay)
            }
        }

        switch preset {
        case .brass:
            if unlock {
                addMetallicClick(at: 0.0, freq: 3400, dur: 0.018, gain: 0.36)
                addMetallicClick(at: 0.022, freq: 2600, dur: 0.022, gain: 0.28)
                addTone(at: 0.018, f0: 145, f1: 72, dur: 0.055, gain: 0.24)
            } else {
                addMetallicClick(at: 0.0, freq: 2850, dur: 0.026, gain: 0.42)
                addTone(at: 0.0, f0: 1480, f1: 1420, dur: 0.042, gain: 0.14)
                addTone(at: 0.0, f0: 190, f1: 68, dur: 0.072, gain: 0.44)
            }
        case .precision:
            if unlock {
                addMetallicClick(at: 0.0, freq: 5200, dur: 0.010, gain: 0.28)
                addMetallicClick(at: 0.018, freq: 4100, dur: 0.016, gain: 0.40)
                addTone(at: 0.018, f0: 220, f1: 110, dur: 0.032, gain: 0.18)
            } else {
                addMetallicClick(at: 0.0, freq: 4600, dur: 0.016, gain: 0.46)
                addTone(at: 0.0, f0: 2950, f1: 2840, dur: 0.026, gain: 0.15)
                addTone(at: 0.0, f0: 240, f1: 92, dur: 0.042, gain: 0.32)
            }
        case .vault:
            if unlock {
                addMetallicClick(at: 0.0, freq: 1150, dur: 0.034, gain: 0.38, decay: 4)
                addMetallicClick(at: 0.028, freq: 1900, dur: 0.026, gain: 0.28)
                addTone(at: 0.0, f0: 148, f1: 54, dur: 0.088, gain: 0.44)
            } else {
                addMetallicClick(at: 0.0, freq: 1450, dur: 0.044, gain: 0.46, decay: 4)
                addTone(at: 0.0, f0: 125, f1: 42, dur: 0.115, gain: 0.56)
                addTone(at: 0.0, f0: 520, f1: 490, dur: 0.065, gain: 0.12)
            }
        case .crisp:
            if unlock {
                addMetallicClick(at: 0.0, freq: 6000, dur: 0.012, gain: 0.36)
                addTone(at: 0.004, f0: 950, f1: 1520, dur: 0.022, gain: 0.14)
                addTone(at: 0.0, f0: 210, f1: 120, dur: 0.025, gain: 0.18)
            } else {
                addMetallicClick(at: 0.0, freq: 5400, dur: 0.014, gain: 0.45)
                addTone(at: 0.0, f0: 320, f1: 108, dur: 0.034, gain: 0.34)
            }
        case .off:
            break
        }

        var pcm = Data(capacity: 44 + n * 2)
        func put32(_ v: UInt32) { var le = v.littleEndian; pcm.append(Data(bytes: &le, count: 4)) }
        func put16(_ v: UInt16) { var le = v.littleEndian; pcm.append(Data(bytes: &le, count: 2)) }

        pcm.append(Data("RIFF".utf8))
        put32(UInt32(36 + n * 2))
        pcm.append(Data("WAVE".utf8))
        pcm.append(Data("fmt ".utf8))
        put32(16)
        put16(1) // PCM
        put16(1) // mono
        put32(UInt32(sr))
        put32(UInt32(sr) * 2)
        put16(2)
        put16(16)
        pcm.append(Data("data".utf8))
        put32(UInt32(n * 2))

        for s in samples {
            let clamped = max(-0.98, min(0.98, s))
            put16(UInt16(bitPattern: Int16(clamped * 32767.0)))
        }
        return pcm
    }
}
