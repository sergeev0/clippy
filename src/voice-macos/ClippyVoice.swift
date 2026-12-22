import AppKit
import Carbon.HIToolbox

enum ReplyMode: String, CaseIterable {
    case balloon = "Balloon", voice = "Voice", both = "Both"
}

@main
final class ClippyVoice: NSObject, NSApplicationDelegate {
    enum Phase { case ready, permission, listening, finalizing, waiting, speaking }
    static let welcome = "What would you like to know?\nClick Talk or type a question."
    let defaults = UserDefaults.standard
    let clip = Paperclip(frame: NSRect(x: 0, y: 0, width: 124, height: 93))
    let bubble = Balloon(frame: NSRect(x: 0, y: 0, width: Balloon.width, height: 160))
    lazy var avatar = FloatingWindow(clip)
    lazy var panel = FloatingWindow(bubble)
    var hotKey: EventHotKeyRef?
    var phase = Phase.ready
    var conversation = Conversation()
    var turn: CodexTurn?
    var recording: Dictation?
    let speaker = Speaker()
    var replyMode: ReplyMode { ReplyMode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .balloon }
    var locale: String { defaults.string(forKey: "locale") ?? "en-US" }
    var autoSend: Bool { !defaults.bool(forKey: "review") }
    private var question = ""
    private var plan = DictationPlan(draft: "", review: false)

    static func main() {
        let app = NSApplication.shared
        let controller = ClippyVoice()
        app.delegate = controller
        app.setActivationPolicy(.regular)
        withExtendedLifetime(controller) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpMenu()
        configureHotKey()
        avatar.title = "Clippy Voice"
        panel.title = "Talk to Clippy"
        clip.image = NSImage(named: "RestPose")
        clip.toolTip = "Click to show or hide the balloon. Drag to move. Right-click for options."
        clip.setAccessibilityLabel("Clippy")
        clip.onMove = { [weak self] in self?.move(to: $0) }
        clip.onClick = { [weak self] in self?.toggle() }
        clip.onOptions = { [weak self] in self?.options() }
        for (control, action) in [
            (bubble.talk, #selector(talk)), (bubble.mode, #selector(modes)),
            (bubble.options, #selector(options)), (bubble.send, #selector(send)),
            (bubble.dismiss, #selector(hide))
        ] {
            control.target = self
            control.action = action
        }
        bubble.input.target = self
        bubble.input.action = #selector(send)
        let visible = NSScreen.main!.visibleFrame
        let point = defaults.string(forKey: "position").map(NSPointFromString)
            ?? NSPoint(x: visible.maxX - 160, y: visible.minY + 36)
        move(to: point)
        avatar.orderFrontRegardless()
        update(.ready, Self.welcome)
        show()
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == kVK_Escape {
                self?.escape()
                return nil
            }
            return event
        }
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) { move(to: avatar.frame.origin) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) {
        cancel()
        if let hotKey { UnregisterEventHotKey(hotKey) }
    }

    private func move(to point: NSPoint) {
        let center = NSPoint(x: point.x + 62, y: point.y + 46)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? NSScreen.main else { return }
        let v = screen.visibleFrame
        avatar.setFrameOrigin(.init(x: max(v.minX, min(point.x, v.maxX - 124)),
                                    y: max(v.minY, min(point.y, v.maxY - 93))))
        bubble.position(near: avatar.frame, inside: v)
    }

    func update(_ next: Phase, _ text: String) {
        phase = next
        let idle = next == .ready
        bubble.input.isEnabled = idle
        bubble.mode.isEnabled = idle
        bubble.mode.title = replyMode.rawValue + " ▾"
        bubble.options.isEnabled = idle
        bubble.talk.isEnabled = idle || next == .listening || next == .speaking
        bubble.talk.title = next == .listening ? (plan.review ? "Done" : "Send") : (next == .speaking ? "Stop" : "Talk")
        bubble.talk.toolTip = next == .listening ? "Finish dictation" : (next == .speaking ? "Stop speaking" : "Start dictation")
        bubble.send.title = idle ? "Send" : "Cancel"
        bubble.send.toolTip = idle ? "Send your question" : "Cancel"
        bubble.send.isEnabled = next != .speaking
        bubble.display(text)
        if let screen = avatar.screen ?? NSScreen.main { bubble.position(near: avatar.frame, inside: screen.visibleFrame) }
    }

    @objc func show() {
        NSApp.activate(ignoringOtherApps: true)
        avatar.orderFront(nil)
        panel.makeKeyAndOrderFront(nil)
        if phase == .ready { panel.makeFirstResponder(bubble.input) }
    }

    private func toggle() {
        if phase == .speaking { cancel(); show() }
        else if panel.isVisible { hide() }
        else { show() }
    }

    @objc func hide() {
        if phase != .ready { cancel() }
        panel.orderOut(nil)
    }

    private func escape() {
        if phase == .ready { hide() } else { cancel(); show() }
    }

    func cancel() {
        turn?.cancel()
        turn = nil
        recording?.cancel()
        recording = nil
        speaker.stop()
        if phase == .waiting { bubble.input.stringValue = question }
        if [.listening, .permission, .finalizing].contains(phase) { bubble.input.stringValue = plan.draft }
        update(.ready, conversation.exchanges.last?.answer ?? Self.welcome)
    }

    @objc func reset() {
        cancel()
        conversation = Conversation()
        question = ""
        plan = DictationPlan(draft: "", review: false)
        bubble.input.stringValue = ""
        update(.ready, Self.welcome)
        show()
    }

    @objc func talk() {
        switch phase {
        case .listening:
            update(.finalizing, "Finishing dictation…")
            recording?.finish()
        case .permission, .finalizing, .waiting, .speaking:
            cancel()
            show()
        case .ready:
            show()
            plan = DictationPlan(draft: bubble.input.stringValue, review: !autoSend)
            update(.permission, "Waiting for microphone and speech access…")
            let session = Dictation { [weak self] event in self?.receive(event) }
            recording = session
            session.start(locale: locale, localOnly: !defaults.bool(forKey: "networkSpeech"), autoSend: !plan.review)
        }
    }

    func receive(_ event: Dictation.Event) {
        switch event {
        case .listening: update(.listening, plan.review ? "Listening… Click Done to review." : "Listening… Pause to send.")
        case .partial(let text):
            guard phase == .listening else { return }
            update(.listening, "Listening…\n" + text)
        case .error(let error):
            recording = nil
            update(.ready, error)
            show()
        case .final(let words):
            recording = nil
            bubble.input.stringValue = plan.question(words)
            update(.ready, "Does that look right? Press Return to send.")
            if plan.review { show() } else { send() }
        }
    }

    @objc func send() {
        guard phase == .ready else { cancel(); show(); return }
        let text = bubble.input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { panel.makeFirstResponder(bubble.input); return }
        question = text
        bubble.input.stringValue = ""
        update(.waiting, "Let me think…")
        let current = CodexTurn()
        let context = conversation
        turn = current
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try current.answer(text, conversation: context) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.turn === current else { return }
                self.turn = nil
                switch result {
                case .success(let answer):
                    self.conversation.remember(text, answer)
                    self.reply(answer)
                case .failure(let error):
                    self.bubble.input.stringValue = text
                    self.update(.ready, error.localizedDescription)
                    self.panel.makeFirstResponder(self.bubble.input)
                }
            }
        }
    }

    func reply(_ text: String, replay: Bool = false) {
        if replyMode == .balloon && !replay {
            update(.ready, text)
            panel.makeFirstResponder(bubble.input)
            return
        }
        let voiceOnly = replyMode == .voice && !replay
        if voiceOnly { panel.orderOut(nil) }
        update(.speaking, voiceOnly ? "Speaking… Click Clippy to stop." : text)
        speaker.speak(text, locale: locale) { [weak self] success in
            guard let self else { return }
            self.update(.ready, success ? text : "I can’t play this voice. Here’s the answer.\n\n" + text)
            if !success { self.show() }
            else if self.panel.isVisible { self.panel.makeFirstResponder(self.bubble.input) }
        }
    }
}
