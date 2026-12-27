import Foundation

enum Subprocess {
    struct TimedOut: Error {}

    /// A minimal environment: no API keys or tokens inherited from wherever the app was launched.
    static func environment(for binary: URL) -> [String: String] {
        ["HOME": FileManager.default.homeDirectoryForCurrentUser.path, "USER": NSUserName(), "LANG": "en_US.UTF-8", "TMPDIR": NSTemporaryDirectory(),
         "PATH": "\(binary.deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
    }

    /// An empty folder, so no tool picks up a project's files or settings.
    static func workingDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "InfinityMonitor-cli", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Sends lines to a program that keeps running, returns the first line `accept` wants, then ends the program.
    static func ask(_ executable: URL, _ arguments: [String], send: Data, environment: [String: String], directory: URL, timeout: TimeInterval,
                    accept: @escaping @Sendable (Data) -> Bool) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let p = Process(), input = Pipe(), out = Pipe()
                p.executableURL = executable
                p.arguments = arguments
                p.environment = environment
                p.currentDirectoryURL = directory
                p.standardInput = input
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                // A program that quits early must not take this app with it through SIGPIPE.
                _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
                do { try p.run() } catch { return continuation.resume(throwing: error) }
                let pid = p.processIdentifier
                let killer = DispatchSource.makeTimerSource(queue: .global())
                killer.schedule(deadline: .now() + timeout)
                killer.setEventHandler { kill(pid, SIGKILL) }
                killer.resume()
                try? input.fileHandleForWriting.write(contentsOf: send)
                var buffer = Data(), found: Data?
                while found == nil {
                    let chunk = out.fileHandleForReading.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)
                    while found == nil, let end = buffer.firstIndex(of: 0x0A) {
                        let line = Data(buffer[buffer.startIndex..<end])
                        buffer = Data(buffer[buffer.index(after: end)...])
                        if accept(line) { found = line }
                    }
                }
                try? input.fileHandleForWriting.close()
                if found != nil { p.terminate() }
                p.waitUntilExit()
                killer.cancel()
                if found == nil, p.terminationReason == .uncaughtSignal { continuation.resume(throwing: TimedOut()) } else { continuation.resume(returning: found) }
            }
        }
    }

    /// Runs a program without a shell and returns its standard output.
    static func run(_ executable: URL, _ arguments: [String], environment: [String: String], directory: URL, timeout: TimeInterval) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let p = Process(), out = Pipe()
                p.executableURL = executable
                p.arguments = arguments
                p.environment = environment
                p.currentDirectoryURL = directory
                p.standardInput = FileHandle.nullDevice
                p.standardOutput = out
                p.standardError = FileHandle.nullDevice
                do { try p.run() } catch { return continuation.resume(throwing: error) }
                let pid = p.processIdentifier
                let killer = DispatchSource.makeTimerSource(queue: .global())
                killer.schedule(deadline: .now() + timeout)
                killer.setEventHandler { kill(pid, SIGKILL) }
                killer.resume()
                let data = (try? out.fileHandleForReading.readToEnd()) ?? Data()
                p.waitUntilExit()
                killer.cancel()
                if p.terminationReason == .uncaughtSignal { continuation.resume(throwing: TimedOut()) } else { continuation.resume(returning: data) }
            }
        }
    }
}
