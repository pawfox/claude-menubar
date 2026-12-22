import Foundation

enum UsageError: LocalizedError {
    case claudeNotFound
    case timedOut
    case unexpectedOutput(String)

    var errorDescription: String? {
        switch self {
        case .claudeNotFound:
            return "Claude Code CLI not found"
        case .timedOut:
            return "Claude Code took too long to answer"
        case .unexpectedOutput(let line):
            return line.isEmpty ? "Claude Code returned no usage" : String(line.prefix(80))
        }
    }
}

final class UsageFetcher {
    private let queue = DispatchQueue(label: "ClaudeUsage.fetch", qos: .utility)
    private let parser = UsageParser()
    private let timeout: TimeInterval = 45

    func fetch(completion: @escaping (Result<[UsageWindow], Error>) -> Void) {
        queue.async {
            let result = Result { try self.load() }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func load() throws -> [UsageWindow] {
        let output = try runClaude()
        let windows = parser.parse(output, now: Date())
        guard !windows.isEmpty else {
            let firstLine = output.components(separatedBy: .newlines).first { !$0.isEmpty }
            throw UsageError.unexpectedOutput(firstLine ?? "")
        }
        return windows
    }

    private func runClaude() throws -> String {
        let home = NSHomeDirectory()
        let candidates = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        guard let path = candidates.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            throw UsageError.claudeNotFound
        }

        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = [
            "-p", "/usage",
            "--no-session-persistence",
            "--strict-mcp-config",
            "--setting-sources", ""
        ]
        process.environment = [
            "HOME": home,
            "USER": NSUserName(),
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        ]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.qualityOfService = .utility
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try process.run()

        let watchdog = DispatchWorkItem { process.terminate() }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()

        if process.terminationReason == .uncaughtSignal {
            throw UsageError.timedOut
        }
        return String(decoding: data, as: UTF8.self)
    }
}
