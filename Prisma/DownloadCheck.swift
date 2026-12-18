import Foundation

// Small driver for integration tests and headless checks of the same app pipeline.
@main struct DownloadCheck {
    static func main() async {
        do {
            let args = CommandLine.arguments
            guard args.count == 4 else { throw Problem("Uso: DownloadCheck URL FORMATO CARPETA") }
            let format = args[2]
            var plan: Recipe?
            if format != "Original" {
                guard let mode = Mode.allCases.first(where: { $0.formats.contains(format) }) else {
                    throw Problem("Formato desconocido.")
                }
                plan = Recipe(mode: mode, format: format)
            }
            let folder = URL(fileURLWithPath: args[3], isDirectory: true)
            let job = Task {
                try await Download.save(args[1], into: folder, recipe: plan) { text in
                    print(text)
                }
            }
            signal(SIGINT, SIG_IGN)
            let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
            interrupt.setEventHandler { job.cancel() }
            interrupt.resume()
            defer { interrupt.cancel() }
            let result = try await job.value
            if let source = result.source {
                print(source.summary)
                print(source.details)
            }
            print("Salida · \(result.output)")
            if let warning = result.warning { print(warning) }
            print(result.url.path)
        } catch is CancellationError {
            exit(130)
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
}
