import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

struct SourceAudio {
    let codec: String
    let kbps: Int?
    let sampleRate: Int?
    let layout: String?

    var name: String {
        switch codec {
        case "pcm_s16le", "pcm_s16be": return "PCM 16 bits"
        case "pcm_s24le", "pcm_s24be": return "PCM 24 bits"
        case "pcm_s32le", "pcm_s32be": return "PCM 32 bits"
        case "pcm_f32le", "pcm_f32be": return "PCM 32 bits flotante"
        case "opus": return "Opus"
        case "vorbis": return "Vorbis"
        default: return codec.uppercased()
        }
    }

    var lossy: Bool {
        ["mp3", "mp2", "aac", "opus", "vorbis", "ac3", "eac3", "wmav1", "wmav2"].contains(codec)
    }

    var summary: String {
        let rate = kbps.map { "\($0) kb/s de media" } ?? "Tasa no disponible"
        return "Origen · \(name) · \(rate)"
    }

    var details: String {
        var parts: [String] = []
        if let sampleRate {
            let khz = (Double(sampleRate) / 1000).formatted(.number.locale(Locale(identifier: "es_ES")))
            parts.append("\(khz) kHz")
        }
        if let layout {
            parts.append(["mono": "Mono", "stereo": "Estéreo"][layout] ?? layout)
        }
        if lossy { parts.append("Con pérdida") }
        return parts.joined(separator: " · ")
    }

    // Stream copy preserves compressed packet sizes. Select the same track as Recipe.
    static func inspect(_ file: URL) async throws -> SourceAudio? {
        let report = file.deletingLastPathComponent().appendingPathComponent(".audio-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: report) }
        let process = Process()
        process.executableURL = Engine.ffmpeg
        process.arguments = ["-nostdin", "-v", "error", "-n", "-protocol_whitelist", "file,pipe",
                             "-i", file.path, "-map", "0:a:0", "-c:a", "copy", "-f", "framecrc", report.path]
        process.standardError = FileHandle.nullDevice
        // Missing audio or an unsupported stream must not prevent saving the file.
        do { try process.run() } catch { return nil }
        while process.isRunning {
            if Task.isCancelled {
                await Engine.stop(process)
                throw CancellationError()
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else { return nil }
        return try readReport(report)
    }

    // framecrc rows: stream, DTS, PTS, duration in time-base units, bytes, checksum.
    // Read one packet at a time to keep memory bounded for long recordings.
    private static func readReport(_ report: URL) throws -> SourceAudio? {
        guard let input = fopen(report.path, "r") else { return nil }
        var buffer: UnsafeMutablePointer<CChar>?
        var capacity = 0
        defer { free(buffer); fclose(input) }
        var codec: String?, layout: String?, sampleRate: Int?
        var timeBase: Double?
        var ticks = 0.0, bytes = 0.0
        var complete = true
        while getline(&buffer, &capacity, input) > 0 {
            try Task.checkCancellation()
            let line = String(cString: buffer!)
            if line.hasPrefix("#") {
                let header = line.split(separator: ":", maxSplits: 1)
                guard header.count == 2 else { continue }
                let value = header[1].trimmingCharacters(in: .whitespacesAndNewlines)
                switch header[0] {
                case "#codec_id 0": codec = value
                case "#sample_rate 0": sampleRate = Int(value)
                case "#channel_layout_name 0": layout = value
                case "#tb 0":
                    let ratio = value.split(separator: "/")
                    if ratio.count == 2, let n = Double(ratio[0]), let d = Double(ratio[1]), n > 0, d > 0 {
                        timeBase = n / d
                    }
                default: break
                }
                continue
            }
            let fields = line.split(separator: ",", maxSplits: 5)
            guard fields.count >= 5,
                  let duration = Double(fields[3].trimmingCharacters(in: .whitespaces)), duration > 0,
                  let size = Double(fields[4].trimmingCharacters(in: .whitespaces)), size > 0 else {
                complete = false
                continue
            }
            ticks += duration
            bytes += size
        }
        guard let codec, !codec.isEmpty, feof(input) != 0 else { return nil }
        var kbps: Int?
        if complete, let timeBase, ticks > 0 {
            kbps = Int(exactly: (bytes * 8 / (ticks * timeBase) / 1000).rounded())
        }
        return SourceAudio(codec: codec, kbps: kbps, sampleRate: sampleRate, layout: layout)
    }
}
