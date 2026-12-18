import Foundation

struct DownloadResult: Identifiable {
    let url: URL
    let source: SourceAudio?
    let format: String?
    var id: URL { url }

    var output: String {
        switch format {
        case "WAV 16": return "WAV de 16 bits"
        case "WAV 24": return "WAV de 24 bits"
        default: return format ?? "Original"
        }
    }

    var warning: String? {
        guard let source, source.lossy, let format,
              ["WAV 16", "WAV 24", "AIFF", "FLAC"].contains(format) else { return nil }
        return "Guardar en \(output) no recupera el detalle perdido al comprimir en \(source.name)."
    }
}

enum Download {
    private static func address(_ text: String) throws -> URL {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: cleaned), let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil,
              url.scheme?.lowercased() == "https" ||
              (url.scheme == "http" && host == "127.0.0.1") else {
            throw Problem("Pega un enlace HTTPS de YouTube, otra página o un archivo multimedia.")
        }
        return url
    }

    // A nil recipe saves the downloaded media without transcoding.
    static func save(_ link: String, into folder: URL, recipe: Recipe?,
                     status: @escaping @MainActor (String) -> Void) async throws -> DownloadResult {
        let url = try address(link)
        let fm = FileManager.default
        let stage = folder.appendingPathComponent(".prisma-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stage) }
        try Task.checkCancellation()
        let audio = recipe?.mode == .audio || recipe?.mode == .extract
        let file = try await fetch(url, in: stage, audio: audio, status: status)
        try Task.checkCancellation()
        var source: SourceAudio?
        let images = ["avif", "bmp", "gif", "heic", "heif", "jpeg", "jpg", "png", "tif", "tiff", "webp"]
        if recipe?.mode != .image && !images.contains(file.pathExtension.lowercased()) {
            await status("Analizando el audio de origen…")
            source = try await SourceAudio.inspect(file)
            try Task.checkCancellation()
        }
        if let recipe {
            await status("Convirtiendo a \(recipe.format)…")
            let result = try await Engine.convert(file, into: folder, recipe: recipe)
            return DownloadResult(url: result, source: source, format: recipe.format)
        }
        // Restrict unconverted downloads to known media extensions.
        let media = Set("aac ac3 aif aiff alac avi avif bmp caf eac3 flac flv gif heic heif jpeg jpg m4a m4v mka mkv mov mp3 mp4 mpeg mpg mts oga ogg ogv opus png tif tiff ts wav webm webp wma wmv 3gp".split(separator: " ").map(String.init))
        guard media.contains(file.pathExtension.lowercased()) else {
            throw Problem("No se reconoció el archivo como audio, vídeo o imagen. Elige un formato de salida.")
        }
        let title = file.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.controlCharacters))
        let result = try Engine.save(file, into: folder, base: title.isEmpty ? "Prisma" : title)
        return DownloadResult(url: result, source: source, format: nil)
    }

    private static func fetch(_ url: URL, in stage: URL, audio: Bool,
                              status: @escaping @MainActor (String) -> Void) async throws -> URL {
        let helpers = Bundle.main.executableURL!.deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Helpers")
        let process = Process()
        process.executableURL = helpers.appendingPathComponent("yt-dlp")
        process.currentDirectoryURL = stage
        // The standalone executable unpacks a runtime. Clean it even after a forced stop.
        let runtime = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: runtime, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: runtime) }
        var environment = ProcessInfo.processInfo.environment
        environment["TMPDIR"] = runtime.path
        environment["DENO_DIR"] = runtime.appendingPathComponent("deno").path
        process.environment = environment
        var args = [
            "--ignore-config", "--no-plugin-dirs", "--no-remote-components", "--no-cache-dir",
            "--no-js-runtimes", "--js-runtimes", "deno:" + helpers.appendingPathComponent("deno").path,
            "--ffmpeg-location", helpers.appendingPathComponent("ffmpeg").path,
            "--no-playlist", "--playlist-items", "1", "--match-filters", "!is_live",
            "--socket-timeout", "20", "--retries", "2", "--no-overwrites",
            "--format", audio ? "ba/b/b*" : "bv*+ba/b/b*",
            "--output", "%(title).120B.%(ext)s", "--print", "after_move:%(filepath)j",
            "--progress", "--newline", "--progress-delta", "0.5",
            "--progress-template", "download:PRISMA %(progress._percent_str)s"
        ]
        #if os(Linux)
        // Use the system trust store, including the cloud proxy's CA.
        args += ["--compat-options", "no-certifi"]
        #endif
        process.arguments = args + ["--", url.absoluteString]
        process.standardInput = FileHandle.nullDevice
        let report = stage.appendingPathComponent(".progress")
        let errors = stage.appendingPathComponent(".errors")
        for log in [report, errors] { try Data().write(to: log) }
        let output = try FileHandle(forWritingTo: report)
        let errorLog = try FileHandle(forWritingTo: errors)
        defer { try? output.close(); try? errorLog.close() }
        process.standardOutput = output
        process.standardError = errorLog
        try process.run()
        var previous = ""
        while process.isRunning {
            if Task.isCancelled {
                await Engine.stop(process)
                throw CancellationError()
            }
            if let line = try? String(contentsOf: report, encoding: .utf8).split(separator: "\n").last,
               line.hasPrefix("PRISMA "), let percent = line.split(separator: " ").last,
               percent != previous {
                previous = String(percent)
                await status("Descargando… \(percent)")
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        try Task.checkCancellation()
        guard process.terminationStatus == 0 else {
            let log = (try? String(contentsOf: errors, encoding: .utf8))?.lowercased() ?? ""
            if log.contains("drm") { throw Problem("El contenido está protegido con DRM.") }
            if log.contains("sign in") || log.contains("login") || log.contains("private video") {
                throw Problem("La página requiere iniciar sesión. Usa un enlace público.")
            }
            if log.contains("unsupported url") { throw Problem("Página no compatible. Prueba un enlace directo al archivo.") }
            if log.contains("403") { throw Problem("Acceso denegado por el sitio o la red (403).") }
            if log.contains("no space left") { throw Problem("No hay espacio suficiente en el disco.") }
            throw Problem("No se pudo descargar el contenido. Comprueba el enlace, la conexión y la disponibilidad.")
        }
        // Trust only the actual post-merge file within this job's private directory.
        let text = try String(contentsOf: report, encoding: .utf8)
        guard let last = text.split(separator: "\n").last,
              let path = try? JSONDecoder().decode(String.self, from: Data(last.utf8)) else {
            throw Problem("No se encontró un archivo descargable. No se admiten emisiones en vivo.")
        }
        let file = URL(fileURLWithPath: path)
        let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard file.deletingLastPathComponent().resolvingSymlinksInPath().path == stage.resolvingSymlinksInPath().path,
              info.isRegularFile == true, info.isSymbolicLink != true, (info.fileSize ?? 0) > 0 else {
            throw Problem("La descarga está vacía o no es un archivo válido.")
        }
        return file
    }
}
