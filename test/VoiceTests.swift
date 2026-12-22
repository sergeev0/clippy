import Foundation

@main
struct VoiceTests {
    static func main() throws {
        var count = 0
        func check(_ passed: Bool, _ why: String) {
            precondition(passed, why)
            count += 1
            print("ok \(count) - \(why)")
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("voice-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }

        func fixture(_ script: String, login: String = "Logged in using ChatGPT", timeout: TimeInterval = 5) throws -> CodexTurn {
            let url = dir.appendingPathComponent("codex-test-\(UUID().uuidString)")
            let body = """
            #!/bin/sh
            if [ "$1" = login ] && [ "$2" = status ]; then
              echo "\(login)" >&2
              exit 0
            fi
            \(script)
            """
            try body.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            return CodexTurn(executable: url, timeout: timeout)
        }

        func expect(_ error: ChatError, _ turn: CodexTurn, _ message: String) throws {
            do {
                _ = try turn.answer("hi", conversation: Conversation())
                fatalError(message)
            } catch let e as ChatError { check(e == error, message) }
        }

        let plan = DictationPlan(draft: "Translate", review: false)
        check(plan.review && plan.question("привет") == "Translate привет", "existing draft preserved for review")
        let voice = DictationPlan(draft: "", review: false)
        check(!voice.review && voice.question("Hola") == "Hola", "hands-free send after recognition")
        check(DictationPlan(draft: "", review: true).review, "review requested by the user")

        var chat = Conversation()
        for i in 1...10 { chat.remember("Question \(i)", "Answer \(i)") }
        check(chat.exchanges.count == 8 && chat.exchanges.first?.question == "Question 3", "history window")
        let special = "What's 'this'? \n $(echo test) $PATH — Привет!"
        let echo = try fixture(#"""
        test "$1" = exec || exit 3
        test -z "$OPENAI_API_KEY$CODEX_API_KEY" || exit 4
        for arg in "$@"; do case "$arg" in *PATH*|*Привет*) exit 7 ;; esac; done
        echo "not a response" >&2
        cat
        """#)
        let reply = try echo.answer(special, conversation: chat)
        let json = Data(reply.split(separator: "\n").last!.utf8)
        let payload = try JSONSerialization.jsonObject(with: json) as! [String: Any]
        check(payload["question"] as? String == special && !reply.contains("not a response"), "UTF-8 stdin, separate stderr and key-free environment")
        check((payload["recentConversation"] as? [[String:String]])?.last?["answer"] == "Answer 10", "multi-turn continuity")
        let flags = CodexTurn.arguments
        check(flags.contains("read-only") && flags.contains("--ephemeral") && flags.contains("--ignore-user-config") &&
              flags.contains("forced_login_method=\"chatgpt\"") && flags.contains("shell_tool") && flags.last == "-", "constrained Codex flags")
        try expect(.login, fixture("echo wrong", login: "Logged in using an API key"), "API-key login refused")
        try expect(.login, fixture("echo wrong", login: "Not logged in"), "signed-out refusal")
        try expect(.session, fixture("echo 'ERROR 401 Unauthorized' >&2; exit 1"), "session error")
        try expect(.limit, fixture("echo 'ERROR usage limit' >&2; exit 1"), "usage limit")
        try expect(.empty, fixture("exit 0"), "empty response")
        try expect(.update, fixture("echo 'error: unexpected argument' >&2; exit 1"), "old Codex")
        try expect(.network, fixture("echo 'ERROR network unavailable' >&2; exit 1"), "network error")
        try expect(.missing, CodexTurn(executable: dir.appendingPathComponent("absent")), "missing executable")
        let cancelled = try fixture("echo should-never-run")
        cancelled.cancel()
        try expect(.cancelled, cancelled, "cancel before launch")
        let waiting = try fixture("exec sleep 8")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { waiting.cancel() }
        try expect(.cancelled, waiting, "cancel during execution")
        try expect(.timeout, fixture("exec sleep 8", timeout: 0.2), "timeout")
        let loud = try fixture("head -c 200000 /dev/zero >&2; echo done")
        check(try loud.answer("test", conversation: chat) == "done", "both pipes drained concurrently")
        print("\(count) checks passed")
    }
}
