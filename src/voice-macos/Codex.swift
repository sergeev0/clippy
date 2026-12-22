import Foundation
import Darwin

struct Exchange: Codable, Equatable {
    let question: String
    let answer: String
}

struct Conversation {
    private(set) var exchanges = [Exchange]()

    mutating func remember(_ question: String, _ answer: String) {
        exchanges.append(Exchange(question: question, answer: answer))
        exchanges = Array(exchanges.suffix(8))
    }

    func prompt(for question: String) throws -> Data {
        struct Input: Encodable {
            let recentConversation: [Exchange]
            let question: String
        }
        let payload = try JSONEncoder().encode(Input(recentConversation: exchanges, question: question))
        var bytes = Data("""
        You are Clippy, a friendly, witty desktop assistant. Answer the last question in the same
        language as the user, using the recent conversation as context. You are in chat-only mode.
        Never inspect files, run commands, call tools or perform actions. Do not claim to have done so.
        Give a natural spoken answer in plain text without markdown. Prefer one to four sentences,
        unless the user asks for detail. Do not preface answers with a greeting or speaker label.
        \n
        """.utf8)
        bytes.append(payload)
        return bytes
    }
}

enum ChatError: LocalizedError {
    case missing, login, session, update, limit, network, cancelled, timeout, empty, failed

    var errorDescription: String? {
        switch self {
        case .missing: return "I can’t find Codex. Install the Codex CLI, then run “codex login” in Terminal."
        case .login: return "Sign in with ChatGPT using “codex login” in Terminal. I won’t use an API key."
        case .session: return "Codex is signed in, but OpenAI rejected the session. Run “codex login” again in Terminal and choose ChatGPT."
        case .update: return "Please update your Codex CLI. This version doesn’t support the chat settings I need."
        case .limit: return "You’ve reached a Codex usage limit. Try again when it resets."
        case .network: return "I couldn’t reach Codex. Check your connection and try again."
        case .cancelled: return "Cancelled."
        case .timeout: return "That took too long. Please try again."
        case .empty: return "I didn’t get an answer. Try asking again."
        case .failed: return "Codex couldn’t answer. Check “codex login status” and try “codex exec” in Terminal."
        }
    }

    // Never show raw CLI diagnostics, which can include the entire prompt.
    static func classify(_ text: String) -> Self {
        let message = text.lowercased().components(separatedBy: "\n").filter {
            $0.contains("error") || $0.contains("failed") || $0.contains("limit") || $0.contains("401 ")
        }.joined(separator: "\n")
        if ["unexpected argument", "unknown feature", "unrecognized option"].contains(where: message.contains) { return .update }
        if ["usage limit", "rate limit", "quota", "429 too many"].contains(where: message.contains) { return .limit }
        if ["unauthorized", "401 ", "login required", "sign in", "auth token", "not logged in"].contains(where: message.contains) { return .session }
        if ["connection", "dns error", "network", "error sending request"].contains(where: message.contains) { return .network }
        return .failed
    }
}

// One instance per turn. Both the login check and exec run off the main queue.
final class CodexTurn {
    static let arguments = [
        "exec", "--ephemeral", "--ignore-user-config", "--skip-git-repo-check",
        "--sandbox", "read-only", "--color", "never",
        "-c", "forced_login_method=\"chatgpt\"", "-c", "approval_policy=\"never\"",
        "-c", "project_doc_max_bytes=0", "-c", "web_search=\"disabled\"",
        "--disable", "shell_tool", "--disable", "shell_snapshot", "--disable", "apps",
        "--disable", "multi_agent", "--disable", "hooks", "--disable", "plugin_hooks", "-"
    ]
    private let lock = NSLock()
    private var running: Process?
    private var stopped: ChatError?
    private let executable: URL?
    private let environment: [String: String]
    private let timeout: TimeInterval

    init(executable: URL? = nil, timeout: TimeInterval = 120) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = ["/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin", "/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin",
                     home + "/.volta/bin", home + "/.npm-global/bin", "/usr/bin", "/bin"]
        let system = ProcessInfo.processInfo.environment
        var env = system.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL",
                                  "CODEX_HOME", "HTTPS_PROXY", "HTTP_PROXY", "NO_PROXY",
                                  "SSL_CERT_FILE", "NODE_EXTRA_CA_CERTS"].contains($0.key) }
        env["PATH"] = paths.joined(separator: ":")
        env["NO_COLOR"] = "1"
        self.environment = env
        self.executable = executable ?? paths.map { URL(fileURLWithPath: $0 + "/codex") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
        self.timeout = timeout
    }

    func cancel() { stop(.cancelled) }

    private func stop(_ reason: ChatError, only process: Process? = nil) {
        lock.withLock {
            if let process, running !== process { return }
            if stopped == nil { stopped = reason }
            if let running, running.isRunning {
                running.terminate()
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                    if running.isRunning { kill(running.processIdentifier, SIGKILL) }
                }
            }
        }
    }

    // Blocking, on a worker queue only. Use stdin, never a shell or argv, for user content.
    func answer(_ question: String, conversation: Conversation) throws -> String {
        guard let executable else { throw ChatError.missing }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clippy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: dir) }

        let status = try run(executable, ["login", "status"], dir, Data(), 12)
        let lines = (status.output + "\n" + status.error).lowercased().split(separator: "\n")
        guard status.code == 0, lines.contains(where: {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("logged in using chatgpt")
        }) else { throw ChatError.login }

        let reply = try run(executable, Self.arguments, dir, conversation.prompt(for: question), timeout)
        guard reply.code == 0 else { throw ChatError.classify(reply.error) }
        let text = reply.output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw ChatError.empty }
        return text
    }

    private final class Capture {
        var data = Data()
        func drain(_ pipe: Pipe, group: DispatchGroup) {
            group.enter()
            DispatchQueue.global().async {
                defer { group.leave() }
                let reader = pipe.fileHandleForReading
                while true {
                    let chunk = reader.availableData
                    if chunk.isEmpty { break }
                    self.data.append(chunk)
                    if self.data.count > 1_048_576 { self.data = self.data.suffix(1_048_576) }
                }
            }
        }
        var text: String { String(decoding: data, as: UTF8.self) }
    }

    private func run(_ exe: URL, _ args: [String], _ dir: URL, _ input: Data, _ seconds: TimeInterval)
        throws -> (code: Int32, output: String, error: String) {
        let task = Process(), stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        task.executableURL = exe
        task.arguments = args
        task.environment = environment
        task.currentDirectoryURL = dir
        task.standardInput = stdin
        task.standardOutput = stdout
        task.standardError = stderr
        try lock.withLock {
            if let stopped { throw stopped }
            do { try task.run() } catch { throw ChatError.missing }
            running = task
        }
        let deadline = DispatchWorkItem { [weak self, weak task] in
            if let task { self?.stop(.timeout, only: task) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: deadline)
        let group = DispatchGroup(), out = Capture(), err = Capture()
        out.drain(stdout, group: group)
        err.drain(stderr, group: group)
        let writer = stdin.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        try? writer.write(contentsOf: input)
        try? writer.close()
        task.waitUntilExit()
        deadline.cancel()
        try lock.withLock {
            running = nil
            if let stopped { throw stopped }
        }
        guard group.wait(timeout: .now() + 3) == .success else { throw ChatError.failed }
        return (task.terminationStatus, out.text, err.text)
    }
}
