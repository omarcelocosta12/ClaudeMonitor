import Foundation

enum Subprocess {
    struct TimedOut: Error {}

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
