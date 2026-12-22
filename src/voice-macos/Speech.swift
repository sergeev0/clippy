import Foundation
import AVFoundation
import NaturalLanguage
import Speech

struct DictationPlan {
    let draft: String
    let review: Bool

    init(draft: String, review: Bool) {
        self.draft = draft
        // Never send previously typed text just because dictation was started.
        self.review = review || !draft.isEmpty
    }

    func question(_ words: String) -> String {
        [draft, words].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

// A session is single-use. Every callback except the audio tap is delivered on the main queue.
final class Dictation {
    enum Event {
        case listening, partial(String), final(String), error(String)
    }

    private let emit: (Event) -> Void
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?
    private var pause: Timer?
    private var limit: Timer?
    private var latest = ""
    private var finished = false
    private var closing = false

    init(_ emit: @escaping (Event) -> Void) { self.emit = emit }

    func start(locale: String, localOnly: Bool, autoSend: Bool) {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self, !self.finished else { return }
                guard status == .authorized else {
                    return self.fail("Allow Speech Recognition in System Settings → Privacy & Security, or type your question.")
                }
                AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                    DispatchQueue.main.async {
                        guard let self, !self.finished else { return }
                        guard granted else {
                            return self.fail("Allow Microphone access in System Settings → Privacy & Security, or type your question.")
                        }
                        self.listen(locale, localOnly: localOnly, autoSend: autoSend)
                    }
                }
            }
        }
    }

    private func listen(_ locale: String, localOnly: Bool, autoSend: Bool) {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale)) else {
            return fail("Choose another dictation language in Options.")
        }
        guard !localOnly || recognizer.supportsOnDeviceRecognition else {
            return fail("On-device dictation is unavailable for this language. Add it under Keyboard → Dictation or allow Apple online recognition in Options.")
        }
        guard recognizer.isAvailable else { return fail("Speech recognition is unavailable. Try another language or type your question.") }
        self.recognizer = recognizer
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            return fail("I can’t find a microphone. Check Sound → Input in System Settings.")
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = localOnly
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        self.request = request
        self.engine = engine
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, !self.finished else { return }
                if let result {
                    let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty {
                        self.latest = text
                        self.emit(.partial(text))
                        if autoSend && !self.closing {
                            self.pause?.invalidate()
                            self.pause = Timer.scheduledTimer(withTimeInterval: 1.65, repeats: false) { [weak self] _ in self?.finish() }
                        }
                    }
                    if result.isFinal { return self.complete() }
                }
                if error != nil {
                    if self.closing && !self.latest.isEmpty { return self.complete() }
                    self.fail("I couldn’t hear that. Check your mic and dictation language in Options, then try again.")
                }
            }
        }
        do {
            engine.prepare()
            try engine.start()
            emit(.listening)
            limit = Timer.scheduledTimer(withTimeInterval: 55, repeats: false) { [weak self] _ in self?.finish() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
                guard let self, !self.finished, self.latest.isEmpty else { return }
                self.finish()
            }
        } catch { fail("I couldn’t start the microphone. Check Sound → Input and try again.") }
    }

    func finish() {
        guard !finished, !closing, engine != nil else { return }
        closing = true
        stopAudio()
        // Give the recognizer time to commit the last word, even on a manual stop.
        limit = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in self?.complete() }
    }

    private func stopAudio() {
        limit?.invalidate()
        pause?.invalidate()
        if let engine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            self.engine = nil
            request?.endAudio()
        }
    }

    func cancel() {
        finished = true
        stopAudio()
        task?.cancel()
        task = nil
        request = nil
        recognizer = nil
    }

    private func complete() {
        guard !finished else { return }
        if latest.isEmpty { return fail("I didn’t catch anything. Try again when you’re ready.") }
        cancel()
        emit(.final(latest))
    }

    private func fail(_ text: String) {
        cancel()
        emit(.error(text))
    }
}

final class Speaker: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let synth = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?
    private var done: ((Bool) -> Void)?

    override init() {
        super.init()
        synth.delegate = self
    }

    func stop() {
        current = nil
        done = nil
        synth.stopSpeaking(at: .immediate)
    }

    func speak(_ text: String, locale: String, done: @escaping (Bool) -> Void) {
        stop()
        let language = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue ?? String(locale.prefix(2))
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(language + "-") }
        guard let voice = voices.first(where: { $0.language == locale }) ?? voices.first else { return done(false) }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        self.done = done
        current = utterance
        synth.speak(utterance)
    }

    private func end(_ utterance: AVSpeechUtterance, success: Bool) {
        DispatchQueue.main.async {
            guard self.current === utterance else { return }
            let callback = self.done
            self.done = nil
            self.current = nil
            callback?(success)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        end(utterance, success: true)
    }
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        end(utterance, success: false)
    }
}
